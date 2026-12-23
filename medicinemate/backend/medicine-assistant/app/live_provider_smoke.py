import os
from decimal import Decimal, ROUND_CEILING, ROUND_FLOOR
from pathlib import Path
from typing import Any
from urllib.parse import parse_qs, urlparse

from firebase_admin import firestore

from .ai_safety import (
    is_safe_generated_answer,
    provider_input_token_upper_bound,
)
from .ai_spend import (
    AISpendLimitExceeded,
    AISpendStore,
    FirestoreAISpendStore,
    SpendReservation,
    calculate_cost_usd,
)
from .config import (
    AI_SPEND_SAFETY_MULTIPLIER,
    LOCAL_EMULATOR_PROJECT_ID,
    Settings,
    load_backend_env,
)
from .models import EvidenceStatus
from .providers import (
    AIProvider,
    OpenAIProvider,
    ProviderGeneration,
    ProviderUsage,
)
from .retrieval import MedicineRetriever
from .security import firebase_admin_app


_MEDICINE = "Low Dose Aspirin 81 mg"
_SUPPORTED_QUESTION = "What warnings are listed?"
_UNSUPPORTED_QUESTION = "What side effects are listed?"
_MICRO_USD = Decimal("1000000")
_LEDGER_COLLECTION = "medicineInfoAISpending"


def main() -> int:
    load_backend_env()
    if os.environ.get("ENABLE_LIVE_PROVIDER_TEST", "").strip().casefold() != "true":
        print("live_provider_test=BLOCKED reason=explicit_opt_in_required")
        return 2

    try:
        settings = Settings.from_env()
        _validate_settings(settings)
        retriever = MedicineRetriever.from_file(
            Path(__file__).resolve().parents[1]
            / "knowledge"
            / "catalog.json"
        )
        firebase_app = firebase_admin_app(settings)
        spend_store = FirestoreAISpendStore(settings)
        ledger_db = firestore.client(app=firebase_app)
        provider = OpenAIProvider(
            api_key=settings.ai_api_key or "",
            model=settings.ai_model or "",
        )
    except Exception as error:
        print(
            "live_provider_test=BLOCKED "
            f"reason=configuration_error error_type={type(error).__name__}"
        )
        return 2

    return run_one_smoke_request(
        settings=settings,
        retriever=retriever,
        provider=provider,
        spend_store=spend_store,
        ledger_db=ledger_db,
    )


def run_one_smoke_request(
    *,
    settings: Settings,
    retriever: MedicineRetriever,
    provider: AIProvider,
    spend_store: AISpendStore,
    ledger_db: Any,
) -> int:
    try:
        if os.environ.get("ENABLE_LIVE_PROVIDER_TEST", "").strip().casefold() != "true":
            print("live_provider_test=BLOCKED reason=explicit_opt_in_required")
            return 2
        _validate_settings(settings)
        unsupported = retriever.retrieve(_MEDICINE, _UNSUPPORTED_QUESTION)
        unsupported_abstained = (
            unsupported.status in {EvidenceStatus.INSUFFICIENT, EvidenceStatus.REJECTED}
            and not unsupported.passages
        )
        if not unsupported_abstained:
            raise RuntimeError("unsupported_query_did_not_abstain")

        retrieval = retriever.retrieve(_MEDICINE, _SUPPORTED_QUESTION)
        if retrieval.status != EvidenceStatus.MATCHED or not retrieval.passages:
            raise RuntimeError("supported_query_has_no_retrieved_evidence")

        passages = tuple(
            {
                "passage_id": passage.passage_id,
                "section": passage.section,
                "text": passage.text,
            }
            for passage in retrieval.passages
        )
        medicine_name = retrieval.passages[0].source.medicine_name
        input_bound = provider_input_token_upper_bound(
            medicine_name,
            _SUPPORTED_QUESTION,
            passages,
        )
        if input_bound > settings.ai_max_input_tokens:
            raise RuntimeError("input_token_limit_exceeded")

        input_price = settings.ai_input_price_per_million_usd
        output_price = settings.ai_output_price_per_million_usd
        if input_price is None or output_price is None:
            raise RuntimeError("verified_model_pricing_missing")

        maximum_cost = calculate_cost_usd(
            input_tokens=settings.ai_max_input_tokens,
            output_tokens=settings.ai_max_output_tokens,
            input_price_per_million=input_price,
            output_price_per_million=output_price,
        ) * AI_SPEND_SAFETY_MULTIPLIER

        reservation = spend_store.reserve(maximum_cost)
        ledger_before = _read_month_ledger(ledger_db, reservation.month)
        reservation_document = _read_reservation(ledger_db, reservation)
        if (
            reservation_document.get("status") != "reserved"
            or reservation_document.get("reserved_microusd")
            != reservation.reserved_microusd
        ):
            spend_store.release(reservation)
            raise RuntimeError("spend_reservation_not_persisted")
        _ensure_within_ceiling(settings, ledger_before)

        try:
            generation = provider.generate(
                medicine_name,
                _SUPPORTED_QUESTION,
                passages,
                max_output_tokens=settings.ai_max_output_tokens,
            )
        except Exception:
            spend_store.settle(reservation, None)
            ledger_ok, within_budget = _verify_settlement(
                ledger_db,
                settings,
                reservation,
                ledger_before,
                actual_cost=None,
            )
            print("openai_authentication=NOT_VERIFIED")
            print("responses_api=FAIL")
            print("provider_request_count=1")
            print(f"spend_ledger_reconciliation={'PASS' if ledger_ok else 'FAIL'}")
            print(f"monthly_budget_enforced={'PASS' if within_budget else 'FAIL'}")
            return 1

        if (
            not isinstance(generation, ProviderGeneration)
            or not isinstance(generation.usage, ProviderUsage)
        ):
            spend_store.settle(reservation, None)
            ledger_ok, within_budget = _verify_settlement(
                ledger_db,
                settings,
                reservation,
                ledger_before,
                actual_cost=None,
            )
            print("openai_authentication=PASS")
            print("responses_api=PASS")
            print("provider_request_count=1")
            print("actual_token_usage=UNAVAILABLE")
            print("actual_request_cost_usd=UNAVAILABLE")
            print(f"spend_ledger_reconciliation={'PASS' if ledger_ok else 'FAIL'}")
            print(f"monthly_budget_enforced={'PASS' if within_budget else 'FAIL'}")
            return 1

        actual_cost = calculate_cost_usd(
            input_tokens=generation.usage.input_tokens,
            output_tokens=generation.usage.output_tokens,
            input_price_per_million=input_price,
            output_price_per_million=output_price,
        )
        spend_store.settle(reservation, actual_cost)
        ledger_ok, within_budget = _verify_settlement(
            ledger_db,
            settings,
            reservation,
            ledger_before,
            actual_cost=actual_cost,
        )

        available_ids = {passage["passage_id"] for passage in passages}
        citation_ids = generation.cited_passage_ids
        citations_valid = (
            not generation.insufficient_evidence
            and isinstance(citation_ids, tuple)
            and bool(citation_ids)
            and isinstance(generation.answer, str)
            and bool(generation.answer.strip())
            and len(generation.answer) <= 3000
            and len(citation_ids) == len(set(citation_ids))
            and all(isinstance(item, str) and item in available_ids for item in citation_ids)
            and is_safe_generated_answer(generation.answer)
        )
        source_metadata_valid = citations_valid and _source_metadata_is_valid(
            retrieval.passages,
            citation_ids,
        )
        tokens_within_limits = (
            generation.usage.input_tokens <= settings.ai_max_input_tokens
            and generation.usage.output_tokens <= settings.ai_max_output_tokens
        )

        print("openai_authentication=PASS")
        print("responses_api=PASS")
        print(f"model_id={settings.ai_model}")
        print("retrieved_evidence=PASS")
        print(
            "unsupported_question_abstained="
            f"{'PASS' if unsupported_abstained else 'FAIL'}"
        )
        print(
            "citations_valid="
            f"{'PASS' if citations_valid and source_metadata_valid else 'FAIL'}"
        )
        print(f"source_metadata_valid={'PASS' if source_metadata_valid else 'FAIL'}")
        print(f"input_tokens={generation.usage.input_tokens}")
        print(f"output_tokens={generation.usage.output_tokens}")
        print(f"actual_request_cost_usd={actual_cost:.10f}")
        print(f"token_limits={'PASS' if tokens_within_limits else 'FAIL'}")
        print(f"spend_ledger_reconciliation={'PASS' if ledger_ok else 'FAIL'}")
        print(f"monthly_budget_enforced={'PASS' if within_budget else 'FAIL'}")
        print("provider_request_count=1")
        print("answer_text=not_printed")
        return (
            0
            if citations_valid
            and source_metadata_valid
            and tokens_within_limits
            and ledger_ok
            and within_budget
            else 1
        )
    except AISpendLimitExceeded:
        print("live_provider_test=BLOCKED reason=monthly_spending_limit_reached")
        print("provider_request_count=0")
        return 2
    except Exception as error:
        print(f"live_provider_test=FAIL error_type={type(error).__name__}")
        return 1


def _validate_settings(settings: Settings) -> None:
    if settings.firebase_project_id != LOCAL_EMULATOR_PROJECT_ID:
        raise ValueError("local_emulator_project_required")
    if settings.ai_enabled:
        raise ValueError("regular_ai_feature_must_remain_disabled")
    if settings.ai_provider != "openai":
        raise ValueError("openai_provider_required")
    if settings.ai_model != "gpt-6-luna":
        raise ValueError("verified_model_required")
    if not settings.ai_api_key or not settings.ai_api_key.strip():
        raise ValueError("api_key_missing")


def _read_month_ledger(ledger_db: Any, month: str) -> dict[str, int]:
    snapshot = ledger_db.collection(_LEDGER_COLLECTION).document(month).get()
    data = snapshot.to_dict() if snapshot.exists else {}
    if not isinstance(data, dict):
        raise RuntimeError("spend_ledger_invalid")
    spent = data.get("spent_microusd", 0)
    reserved = data.get("reserved_microusd", 0)
    if (
        not isinstance(spent, int)
        or isinstance(spent, bool)
        or spent < 0
        or not isinstance(reserved, int)
        or isinstance(reserved, bool)
        or reserved < 0
    ):
        raise RuntimeError("spend_ledger_invalid")
    return {"spent_microusd": spent, "reserved_microusd": reserved}


def _read_reservation(ledger_db: Any, reservation: SpendReservation) -> dict[str, Any]:
    snapshot = (
        ledger_db.collection(_LEDGER_COLLECTION)
        .document(reservation.month)
        .collection("reservations")
        .document(reservation.reservation_id)
        .get()
    )
    data = snapshot.to_dict()
    if not isinstance(data, dict):
        raise RuntimeError("spend_reservation_invalid")
    return data


def _ensure_within_ceiling(settings: Settings, ledger: dict[str, int]) -> bool:
    ceiling = int(
        (settings.ai_monthly_spend_ceiling_usd * _MICRO_USD).to_integral_value(
            rounding=ROUND_FLOOR
        )
    )
    return ledger["spent_microusd"] + ledger["reserved_microusd"] <= ceiling


def _verify_settlement(
    ledger_db: Any,
    settings: Settings,
    reservation: SpendReservation,
    ledger_before: dict[str, int],
    *,
    actual_cost: Decimal | None,
) -> tuple[bool, bool]:
    ledger_after = _read_month_ledger(ledger_db, reservation.month)
    settled_reservation = _read_reservation(ledger_db, reservation)
    expected_spend = (
        reservation.reserved_microusd
        if actual_cost is None
        else _to_microusd(actual_cost)
    )
    ledger_ok = (
        settled_reservation.get("status") == "settled"
        and settled_reservation.get("reserved_microusd")
        == reservation.reserved_microusd
        and ledger_after["spent_microusd"]
        >= ledger_before["spent_microusd"] + expected_spend
        and ledger_after["reserved_microusd"] >= 0
    )
    return ledger_ok, _ensure_within_ceiling(settings, ledger_after)


def _to_microusd(value: Decimal) -> int:
    return int(
        (value * _MICRO_USD).to_integral_value(rounding=ROUND_CEILING)
    )


def _source_metadata_is_valid(passages, citation_ids: tuple[str, ...]) -> bool:
    by_id = {passage.passage_id: passage for passage in passages}
    for passage_id in citation_ids:
        passage = by_id.get(passage_id)
        if passage is None:
            return False
        source = passage.source
        parsed = urlparse(source.source_url)
        if (
            not source.document_id
            or passage_id != f"{source.document_id}#{passage.section}"
            or not source.medicine_name
            or not source.source_title
            or parsed.scheme != "https"
            or parsed.hostname != "api.fda.gov"
            or parsed.path != "/drug/label.json"
            or parse_qs(parsed.query).get("search")
            != [f'id:"{source.document_id}"']
        ):
            return False
    return True


if __name__ == "__main__":
    raise SystemExit(main())
