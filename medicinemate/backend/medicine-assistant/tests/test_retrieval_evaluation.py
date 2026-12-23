import json
from collections import Counter
from pathlib import Path

import pytest

from app.models import EvidenceStatus
from app.retrieval import CorpusError, MedicineDocument, MedicineRetriever


BACKEND_ROOT = Path(__file__).resolve().parents[1]
CATALOG_PATH = BACKEND_ROOT / "knowledge" / "catalog.json"
CASES_PATH = Path(__file__).with_name("retrieval_cases.json")
CASES = json.loads(CASES_PATH.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def retriever():
    return MedicineRetriever.from_file(CATALOG_PATH)


@pytest.mark.parametrize("case", CASES, ids=lambda case: case["id"])
def test_retrieval_evaluation_case(retriever, case):
    result = retriever.retrieve(case["medicine_name"], case["query"])
    assert result.status == EvidenceStatus(case["expected_status"])

    if "expected_document_id" in case:
        assert result.passages
        top_passage = result.passages[0]
        assert top_passage.source.document_id == case["expected_document_id"]
        assert top_passage.section == case["expected_section"]

    if "expected_candidate_ids" in case:
        assert {item.document_id for item in result.candidates} == set(
            case["expected_candidate_ids"]
        )
        assert result.passages == ()

    if result.status in {
        EvidenceStatus.INSUFFICIENT,
        EvidenceStatus.REJECTED,
        EvidenceStatus.AMBIGUOUS,
    }:
        assert result.passages == ()


def test_evaluation_metrics_and_corpus_passage_integrity(retriever):
    catalog = json.loads(CATALOG_PATH.read_text(encoding="utf-8"))
    documents = {item["document_id"]: item for item in catalog["documents"]}
    status_counts = Counter()
    relevance_hits = 0
    expected_relevant = 0
    exact_passages = 0

    for case in CASES:
        result = retriever.retrieve(case["medicine_name"], case["query"])
        status_counts[result.status.value] += 1
        expected_document_id = case.get("expected_document_id")
        if expected_document_id is None:
            continue
        expected_relevant += 1
        top_passage = result.passages[0]
        relevant = (
            top_passage.source.document_id == expected_document_id
            and top_passage.section == case["expected_section"]
        )
        relevance_hits += int(relevant)
        document = documents[top_passage.source.document_id]
        assert top_passage.text == document["sections"][top_passage.section]
        assert (
            top_passage.source.source_url
            == document["source_url"]
        )
        assert (
            top_passage.source.document_id
            in top_passage.source.source_url
        )
        assert top_passage.source.clinically_reviewed is False
        exact_passages += 1

    metrics = {
        "cases": len(CASES),
        "status_counts": dict(sorted(status_counts.items())),
        "relevant_top1": relevance_hits,
        "matched_cases": expected_relevant,
        "top1_relevance": round(relevance_hits / expected_relevant, 3),
        "corpus_exact_passage_checks": exact_passages,
    }
    print(json.dumps(metrics, sort_keys=True))
    assert relevance_hits == expected_relevant
    assert status_counts["ambiguous"] == 3
    assert status_counts["rejected"] >= 7
    assert status_counts["insufficient_evidence"] >= 9


def test_source_url_must_query_the_exact_record_id(retriever):
    catalog = json.loads(CATALOG_PATH.read_text(encoding="utf-8"))
    record = dict(catalog["documents"][0])
    record["source_url"] = (
        "https://api.fda.gov/drug/label.json?"
        f'search=brand_name%3A%22Low%20Dose%20Aspirin%22&note={record["document_id"]}'
    )
    with pytest.raises(CorpusError):
        MedicineDocument.from_mapping(
            record,
            corpus_version=catalog["corpus_version"],
        )
