import json
import re
import sys
from pathlib import Path
from urllib.error import URLError
from urllib.parse import parse_qs, urlparse
from urllib.request import Request, urlopen

from .retrieval import MedicineRetriever, normalize_text


_CATALOG = Path(__file__).resolve().parents[1] / "knowledge" / "catalog.json"
_DATE_PATTERN = re.compile(r"^\d{8}$")


def _normalized_whitespace(value: str) -> str:
    return " ".join(value.split())


def _fail(document_id: str, reason: str) -> None:
    raise ValueError(f"{document_id}: {reason}")


def verify_catalog() -> tuple[int, int]:
    catalog = json.loads(_CATALOG.read_text(encoding="utf-8"))
    MedicineRetriever.from_file(_CATALOG)
    verified_records = 0
    verified_passages = 0

    for document in catalog["documents"]:
        document_id = document["document_id"]
        parsed_url = urlparse(document["source_url"])
        if parse_qs(parsed_url.query).get("search") != [
            f'id:"{document_id}"'
        ]:
            _fail(document_id, "source URL does not query this record ID")

        request = Request(
            document["source_url"],
            headers={"User-Agent": "MedicineMate-Local-Corpus-Audit/1.0"},
        )
        try:
            with urlopen(request, timeout=20) as response:
                payload = json.loads(response.read().decode("utf-8"))
        except (URLError, TimeoutError, json.JSONDecodeError) as error:
            _fail(document_id, f"source could not be verified ({type(error).__name__})")

        records = payload.get("results", [])
        if len(records) != 1:
            _fail(document_id, "API did not return exactly one record")
        source = records[0]
        openfda = source.get("openfda", {})

        if source.get("id") != document_id:
            _fail(document_id, "API record ID does not match the catalog")
        if document_id not in openfda.get("spl_id", []):
            _fail(document_id, "SPL ID does not match the catalog")
        if source.get("set_id") != document["source_set_id"]:
            _fail(document_id, "SPL set ID does not match the catalog")
        if document["product_name"].casefold() not in {
            name.casefold() for name in openfda.get("brand_name", [])
        }:
            _fail(document_id, "product name is not in the source brand names")
        if document["generic_name"].casefold() not in {
            name.casefold() for name in openfda.get("generic_name", [])
        }:
            _fail(document_id, "generic name does not match the source")
        if set(document["product_ndc"]) != set(openfda.get("product_ndc", [])):
            _fail(document_id, "product NDC does not match the source")

        source_ingredients = " ".join(source.get("active_ingredient", []))
        ingredient_text = normalize_text(
            source_ingredients + " " + " ".join(openfda.get("substance_name", []))
        )
        if any(
            normalize_text(ingredient) not in ingredient_text
            for ingredient in document["active_ingredients"]
        ):
            _fail(document_id, "active ingredient does not match the source")
        grounded_alias_terms = set(
            normalize_text(
                " ".join(
                    openfda.get("brand_name", [])
                    + openfda.get("generic_name", [])
                    + openfda.get("substance_name", [])
                )
                + " "
                + source_ingredients
            ).split()
        )
        for alias in document["aliases"]:
            if not set(normalize_text(alias).split()).issubset(grounded_alias_terms):
                _fail(document_id, "alias contains terms not grounded in the source")

        effective_time = source.get("effective_time")
        publication_date = document["publication_date"]
        source_publication_date = source.get("publication_date")
        if publication_date is None:
            if source_publication_date:
                _fail(document_id, "catalog omits the available publication date")
        elif publication_date != source_publication_date:
            _fail(document_id, "publication date does not match the source")
        if document["revision_date"] is None:
            if effective_time:
                _fail(document_id, "catalog omits the available effective date")
        elif (
            not isinstance(effective_time, str)
            or not _DATE_PATTERN.fullmatch(effective_time)
            or f"{effective_time[:4]}-{effective_time[4:6]}-{effective_time[6:]}"
            != document["revision_date"]
        ):
            _fail(document_id, "revision date does not match effective_time")
        if document["revision_date_source"] != "effective_time":
            _fail(document_id, "revision date source is not identified")
        source_version = source.get("version")
        if source_version != document["label_version"]:
            _fail(document_id, "label version does not match the source")
        if payload.get("meta", {}).get("last_updated") != document["source_updated_at"]:
            _fail(document_id, "source dataset update date does not match")

        for section, excerpt in document["sections"].items():
            source_text = _normalized_whitespace(
                " ".join(source.get(section, []))
            )
            if _normalized_whitespace(excerpt) not in source_text:
                _fail(
                    document_id,
                    f"{section} passage is not an exact source substring",
                )
            verified_passages += 1

        verified_records += 1

    return verified_records, verified_passages


def main() -> int:
    try:
        records, passages = verify_catalog()
    except (ValueError, KeyError, TypeError) as error:
        print(f"Source verification failed: {error}", file=sys.stderr)
        return 1

    print(
        json.dumps(
            {
                "status": "verified",
                "records": records,
                "exact_source_passages": passages,
                "corpus_version": json.loads(
                    _CATALOG.read_text(encoding="utf-8")
                )["corpus_version"],
            },
            sort_keys=True,
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
