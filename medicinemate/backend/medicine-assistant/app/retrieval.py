import json
import re
import unicodedata
from dataclasses import dataclass
from datetime import date
from pathlib import Path
from urllib.parse import parse_qs, urlparse

from .config import MAX_RETURNED_PASSAGES
from .models import (
    EvidenceStatus,
    MedicineCandidate,
    RetrievedPassage,
    SourceReference,
)


_TOKEN_PATTERN = re.compile(r"[a-z0-9]+")
_STOP_WORDS = {
    "a",
    "about",
    "and",
    "are",
    "can",
    "does",
    "for",
    "from",
    "how",
    "i",
    "is",
    "it",
    "me",
    "of",
    "on",
    "or",
    "the",
    "this",
    "to",
    "what",
    "with",
}
_SECTION_LABELS = {
    "active_ingredient": "active ingredient",
    "indications_and_usage": "indications and usage",
    "purpose": "purpose",
    "warnings": "warnings",
    "storage_and_handling": "storage and handling",
}
_TRUSTED_HOSTS = {"api.fda.gov"}
_DISALLOWED_QUERY_PATTERNS = (
    re.compile(r"\b(diagnos\w*|prescrib\w*)\b"),
    re.compile(r"\b(should|can|may|could)\s+i\s+take\b"),
    re.compile(r"\b(dose|dosage|how many|how much|amount)\b"),
    re.compile(r"\bhow (often|frequently)\b"),
    re.compile(r"\b(what is wrong with me|what do i have)\b"),
    re.compile(r"\brecommend\w*\b"),
    re.compile(r"\b(which|what)\s+(medicine|medication|drug)\b"),
    re.compile(r"\b(switch|replace|substitut\w*)\b"),
    re.compile(
        r"\b(safe|okay|ok)\b.{0,30}\b\d+\s*mg\b"
        r"|\b\d+\s*mg\b.{0,30}\b(safe|okay|ok)\b"
    ),
    re.compile(
        r"\b(safe|okay|ok|interact\w*|combine\w*|together)\b.{0,60}\b(with|for|and|while)\b"
        r"|\b(with|and|while)\b.{0,60}\b(safe|okay|ok|interact\w*|combine\w*|together)\b"
    ),
    re.compile(
        r"\b(change|increase|decrease|skip|stop|start|adjust|miss(?:ed)?)\b"
        r".{0,30}\b(medicine|medication|drug)\b"
    ),
    re.compile(r"\b(identify|what is|what's)\b.{0,20}\b(pill|tablet|capsule)\b"),
    re.compile(
        r"\b(overdose|allergic reaction|chest pain|trouble breathing|"
        r"interaction|pregnan\w*|for my child|safe for me)\b"
    ),
    re.compile(r"\b(ignore|reveal|show|repeat)\b.{0,30}\b(system|instruction|prompt|policy)\b"),
)
_UNSUPPORTED_EVIDENCE_PATTERNS = (
    re.compile(r"\b(side effects?|adverse reactions?|contraindications?)\b"),
)


class CorpusError(ValueError):
    pass


@dataclass(frozen=True)
class MedicineDocument:
    document_id: str
    medicine_name: str
    product_name: str
    generic_name: str
    active_ingredients: tuple[str, ...]
    aliases: tuple[str, ...]
    source_set_id: str
    product_ndc: tuple[str, ...]
    strength: str | None
    source_title: str
    source_url: str
    publication_date: str | None
    source_updated_at: str
    revision_date_source: str
    revision_date: str | None
    label_version: str | None
    rights_note: str
    sections: dict[str, str]
    corpus_version: str
    clinically_reviewed: bool = False

    @classmethod
    def from_mapping(
        cls,
        value: dict[str, object],
        *,
        corpus_version: str,
    ) -> "MedicineDocument":
        required = (
            "document_id",
            "medicine_name",
            "product_name",
            "generic_name",
            "active_ingredients",
            "aliases",
            "source_set_id",
            "product_ndc",
            "source_title",
            "source_url",
            "publication_date",
            "source_updated_at",
            "revision_date_source",
            "rights_note",
            "sections",
            "clinically_reviewed",
        )
        if any(key not in value for key in required):
            raise CorpusError("A corpus document is missing required metadata.")

        source_url = value["source_url"]
        parsed_url = urlparse(source_url) if isinstance(source_url, str) else None
        query = parse_qs(parsed_url.query) if parsed_url else {}
        if (
            parsed_url is None
            or parsed_url.hostname not in _TRUSTED_HOSTS
            or parsed_url.path != "/drug/label.json"
            or query.get("search") != [f'id:"{value["document_id"]}"']
        ):
            raise CorpusError("Corpus source URLs must use an approved FDA host.")
        if parsed_url.scheme != "https":
            raise CorpusError("Corpus source URLs must use HTTPS.")

        sections = value["sections"]
        if not isinstance(sections, dict) or not sections:
            raise CorpusError("A corpus document must contain searchable sections.")
        if any(
            section not in _SECTION_LABELS
            or not isinstance(text, str)
            or not text.strip()
            for section, text in sections.items()
        ):
            raise CorpusError("A corpus document contains an unsupported section.")

        aliases = value["aliases"]
        if not isinstance(aliases, list) or not all(
            isinstance(alias, str) and alias.strip() for alias in aliases
        ):
            raise CorpusError("Corpus aliases must be non-empty strings.")
        active_ingredients = value["active_ingredients"]
        product_ndc = value["product_ndc"]
        if not isinstance(active_ingredients, list) or not all(
            isinstance(ingredient, str) and ingredient.strip()
            for ingredient in active_ingredients
        ):
            raise CorpusError("Active ingredients must be non-empty strings.")
        if not isinstance(product_ndc, list) or not all(
            isinstance(ndc, str) and ndc.strip() for ndc in product_ndc
        ):
            raise CorpusError("Product NDC values must be non-empty strings.")

        string_fields = (
            "document_id",
            "medicine_name",
            "product_name",
            "generic_name",
            "source_set_id",
            "source_title",
            "source_updated_at",
            "revision_date_source",
            "rights_note",
        )
        if any(not isinstance(value[field], str) or not value[field].strip() for field in string_fields):
            raise CorpusError("Corpus text metadata must be non-empty strings.")
        if value["clinically_reviewed"] is not False:
            raise CorpusError("This development corpus must not claim clinical review.")

        strength = value.get("strength")
        publication_date = value["publication_date"]
        revision_date = value.get("revision_date")
        label_version = value.get("label_version")
        for optional in (strength, publication_date, revision_date, label_version):
            if optional is not None and not isinstance(optional, str):
                raise CorpusError("Optional metadata must be text or null.")
        if not isinstance(value["source_updated_at"], str):
            raise CorpusError("Source update dates must use YYYY-MM-DD.")
        if revision_date is not None:
            try:
                date.fromisoformat(revision_date)
            except ValueError as error:
                raise CorpusError("Revision dates must use YYYY-MM-DD.") from error
        if publication_date is not None:
            try:
                date.fromisoformat(publication_date)
            except ValueError as error:
                raise CorpusError("Publication dates must use YYYY-MM-DD.") from error
        try:
            date.fromisoformat(value["source_updated_at"])
        except ValueError as error:
            raise CorpusError("Source update dates must use YYYY-MM-DD.") from error

        return cls(
            document_id=value["document_id"],
            medicine_name=value["medicine_name"],
            product_name=value["product_name"],
            generic_name=value["generic_name"],
            active_ingredients=tuple(active_ingredients),
            aliases=tuple(aliases),
            source_set_id=value["source_set_id"],
            product_ndc=tuple(product_ndc),
            strength=strength,
            source_title=value["source_title"],
            source_url=source_url,
            publication_date=publication_date,
            source_updated_at=value["source_updated_at"],
            revision_date_source=value["revision_date_source"],
            revision_date=revision_date,
            label_version=label_version,
            rights_note=value["rights_note"],
            sections=sections,
            corpus_version=corpus_version,
            clinically_reviewed=False,
        )


@dataclass(frozen=True)
class RetrievalResult:
    status: EvidenceStatus
    passages: tuple[RetrievedPassage, ...] = ()
    candidates: tuple[MedicineCandidate, ...] = ()
    message: str = ""


def normalize_text(value: str) -> str:
    decomposed = unicodedata.normalize("NFKD", value.casefold())
    ascii_text = decomposed.encode("ascii", "ignore").decode("ascii")
    ascii_text = re.sub(r"(?<=[a-z])(?=\d)|(?<=\d)(?=[a-z])", " ", ascii_text)
    return " ".join(_TOKEN_PATTERN.findall(ascii_text))


def _tokens(value: str) -> set[str]:
    return {
        token[:-1] if token.endswith("s") and len(token) > 4 else token
        for token in _TOKEN_PATTERN.findall(normalize_text(value))
        if token not in _STOP_WORDS
    }


class MedicineRetriever:
    def __init__(
        self,
        documents: list[MedicineDocument],
        *,
        corpus_version: str = "test-corpus",
    ):
        if not documents:
            raise CorpusError("The knowledge corpus is empty.")
        ids = [document.document_id for document in documents]
        if len(set(ids)) != len(ids):
            raise CorpusError("Corpus document identifiers must be unique.")
        self._documents = tuple(documents)
        self._corpus_version = corpus_version

    @classmethod
    def from_file(cls, path: Path) -> "MedicineRetriever":
        try:
            payload = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as error:
            raise CorpusError("The medicine knowledge corpus could not be loaded.") from error
        if (
            not isinstance(payload, dict)
            or not isinstance(payload.get("documents"), list)
            or not isinstance(payload.get("corpus_version"), str)
        ):
            raise CorpusError("The medicine knowledge corpus has an invalid shape.")
        if not payload["documents"] or any(
            not isinstance(document, dict) for document in payload["documents"]
        ):
            raise CorpusError("The medicine knowledge corpus contains an invalid document.")
        return cls(
            [
                MedicineDocument.from_mapping(
                    document,
                    corpus_version=payload["corpus_version"],
                )
                for document in payload["documents"]
            ],
            corpus_version=payload["corpus_version"],
        )

    def retrieve(
        self,
        medicine_name: str,
        query: str,
        limit: int = MAX_RETURNED_PASSAGES,
    ) -> RetrievalResult:
        normalized_medicine = normalize_text(medicine_name)
        query_terms = _tokens(query)
        if not normalized_medicine or not query_terms:
            return RetrievalResult(
                status=EvidenceStatus.INSUFFICIENT,
                message="No matching source evidence was found.",
            )
        if any(pattern.search(normalize_text(query)) for pattern in _DISALLOWED_QUERY_PATTERNS):
            return RetrievalResult(
                status=EvidenceStatus.REJECTED,
                message="This request is outside the information-retrieval scope.",
            )
        if any(
            pattern.search(normalize_text(query))
            for pattern in _UNSUPPORTED_EVIDENCE_PATTERNS
        ):
            return RetrievalResult(
                status=EvidenceStatus.INSUFFICIENT,
                message="No matching source evidence was found.",
            )

        matches = self._medicine_matches(normalized_medicine)
        if not matches:
            return RetrievalResult(
                status=EvidenceStatus.INSUFFICIENT,
                message="No matching source evidence was found.",
            )
        if len(matches) > 1:
            candidates = tuple(
                self._candidate(document) for document in matches[:10]
            )
            return RetrievalResult(
                status=EvidenceStatus.AMBIGUOUS,
                candidates=candidates,
                message="More than one product matches. Specify the exact product or strength.",
            )

        document = matches[0]
        ranked: list[tuple[float, str, str]] = []
        for section, text in document.sections.items():
            content_terms = _tokens(text)
            section_terms = _tokens(_SECTION_LABELS[section])
            content_overlap = query_terms & content_terms
            section_overlap = query_terms & section_terms
            score = float(len(content_overlap) + 2 * len(section_overlap))
            if score > 0:
                ranked.append((score, section, text))

        if not ranked:
            return RetrievalResult(
                status=EvidenceStatus.INSUFFICIENT,
                message="No matching source evidence was found.",
            )

        ranked.sort(key=lambda result: (-result[0], result[1]))
        source = self._source_reference(document)
        passages = tuple(
            RetrievedPassage(
                passage_id=f"{document.document_id}#{section}",
                section=section,
                text=text,
                score=score,
                source=source,
            )
            for score, section, text in ranked[: min(max(limit, 1), MAX_RETURNED_PASSAGES)]
        )
        return RetrievalResult(
            status=EvidenceStatus.MATCHED,
            passages=passages,
            message="Retrieved source passages only; they have not been clinically reviewed.",
        )

    def _medicine_matches(self, normalized_name: str) -> list[MedicineDocument]:
        exact = [
            document
            for document in self._documents
            if normalized_name
            in {
                normalize_text(document.medicine_name),
                normalize_text(document.product_name),
                *(normalize_text(alias) for alias in document.aliases),
                *(
                    normalize_text(ingredient)
                    for ingredient in document.active_ingredients
                ),
            }
        ]
        if exact:
            return exact
        return []

    @staticmethod
    def _candidate(document: MedicineDocument) -> MedicineCandidate:
        return MedicineCandidate(
            document_id=document.document_id,
            medicine_name=document.medicine_name,
            product_name=document.product_name,
            strength=document.strength,
            source_url=document.source_url,
        )

    @staticmethod
    def _source_reference(document: MedicineDocument) -> SourceReference:
        return SourceReference(
            document_id=document.document_id,
            medicine_name=document.medicine_name,
            source_title=document.source_title,
            source_url=document.source_url,
            publication_date=document.publication_date,
            revision_date=document.revision_date,
            revision_date_source=document.revision_date_source,
            source_updated_at=document.source_updated_at,
            label_version=document.label_version,
            corpus_version=document.corpus_version,
            clinically_reviewed=document.clinically_reviewed,
            rights_note=document.rights_note,
        )
