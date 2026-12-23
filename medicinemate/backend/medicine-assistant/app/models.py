from datetime import date
from enum import StrEnum
from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field, StringConstraints, field_validator


class EvidenceStatus(StrEnum):
    MATCHED = "matched"
    AMBIGUOUS = "ambiguous"
    INSUFFICIENT = "insufficient_evidence"
    REJECTED = "rejected"


class AnswerStatus(StrEnum):
    GENERATED = "generated"
    AMBIGUOUS = "ambiguous"
    INSUFFICIENT = "insufficient_evidence"
    REJECTED = "rejected"


MedicineName = Annotated[
    str,
    StringConstraints(strip_whitespace=True, min_length=1, max_length=120),
]
UserQuery = Annotated[
    str,
    StringConstraints(strip_whitespace=True, min_length=1, max_length=500),
]


class RetrievalRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    medicine_name: MedicineName
    query: UserQuery

    @field_validator("medicine_name", "query")
    @classmethod
    def reject_control_characters(cls, value: str) -> str:
        if any(ord(character) < 32 and character not in "\t\n\r" for character in value):
            raise ValueError("Control characters are not allowed.")
        return value


class SourceReference(BaseModel):
    document_id: str
    medicine_name: str
    source_title: str
    source_url: str
    publication_date: date | None
    revision_date: date | None
    revision_date_source: str
    source_updated_at: date
    label_version: str | None
    corpus_version: str
    retrieval_method: str = "lexical_token_overlap"
    clinically_reviewed: bool
    rights_note: str


class RetrievedPassage(BaseModel):
    passage_id: str
    section: str
    text: str
    score: float
    source: SourceReference


class MedicineCandidate(BaseModel):
    document_id: str
    medicine_name: str
    product_name: str
    strength: str | None
    source_url: str


class RetrievalResponse(BaseModel):
    status: EvidenceStatus
    passages: list[RetrievedPassage] = Field(default_factory=list)
    candidates: list[MedicineCandidate] = Field(default_factory=list)
    message: str
    clinical_review_status: str = "not_clinically_reviewed"
    request_id: str


class MedicineAnswerResponse(BaseModel):
    status: AnswerStatus
    answer: str = Field(max_length=3000)
    medicine_name: str
    sources: list[SourceReference] = Field(default_factory=list)
    candidates: list[MedicineCandidate] = Field(default_factory=list)
    evidence_limitation_notice: str | None = None
    safety_notice: str
    clinical_review_status: str = "not_clinically_reviewed"
    request_id: str


class MedicineImageField(BaseModel):
    name: str
    visible_text: str | None = Field(default=None, max_length=500)
    interpretation: str | None = Field(default=None, max_length=300)
    confidence: Literal["high", "medium", "low"] = "low"


class MedicineImageObservation(BaseModel):
    feature: Literal["shape", "color", "imprint"]
    observation: str = Field(max_length=300)
    confidence: Literal["high", "medium", "low"] = "low"


class MedicineImageAnalysisResponse(BaseModel):
    status: Literal["analyzed", "abstained"]
    analysis_type: Literal["package", "tablet"]
    fields: list[MedicineImageField] = Field(default_factory=list, max_length=16)
    observations: list[MedicineImageObservation] = Field(
        default_factory=list,
        max_length=4,
    )
    possible_matches: list[str] = Field(default_factory=list, max_length=0)
    message: str = Field(max_length=500)
    uncertainty: str = Field(max_length=500)
    safety_notice: str
    request_id: str
