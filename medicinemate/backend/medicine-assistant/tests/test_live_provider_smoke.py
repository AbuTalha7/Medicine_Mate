from datetime import datetime, timezone
from decimal import Decimal, ROUND_CEILING
from pathlib import Path

from app import config
from app.ai_spend import SpendReservation
from app.config import LOCAL_EMULATOR_PROJECT_ID, Settings
from app.live_provider_smoke import run_one_smoke_request
from app.providers import ProviderGeneration, ProviderUsage
from app.retrieval import MedicineRetriever


class _Snapshot:
    def __init__(self, value):
        self.exists = value is not None
        self._value = value

    def to_dict(self):
        return self._value


class _Document:
    def __init__(self, db, month, reservation_id=None):
        self._db = db
        self._month = month
        self._reservation_id = reservation_id

    def get(self):
        if self._reservation_id is None:
            return _Snapshot(self._db.months.get(self._month))
        return _Snapshot(
            self._db.reservations.get((self._month, self._reservation_id))
        )

    def collection(self, name):
        assert name == "reservations"
        return _ReservationCollection(self._db, self._month)


class _ReservationCollection:
    def __init__(self, db, month):
        self._db = db
        self._month = month

    def document(self, reservation_id):
        return _Document(self._db, self._month, reservation_id)


class _LedgerCollection:
    def __init__(self, db):
        self._db = db

    def document(self, month):
        return _Document(self._db, month)


class _LedgerDb:
    def __init__(self):
        self.months = {}
        self.reservations = {}

    def collection(self, name):
        assert name == "medicineInfoAISpending"
        return _LedgerCollection(self)


class _FakeSpendStore:
    def __init__(self, db):
        self._db = db
        self.reservations = []

    def reserve(self, maximum_cost_usd):
        month = datetime.now(timezone.utc).strftime("%Y-%m")
        amount = int(
            (maximum_cost_usd * Decimal("1000000")).to_integral_value(
                rounding=ROUND_CEILING
            )
        )
        reservation = SpendReservation("smoke-test-reservation", month, amount)
        ledger = self._db.months.setdefault(
            month,
            {"spent_microusd": 0, "reserved_microusd": 0},
        )
        ledger["reserved_microusd"] += amount
        self._db.reservations[(month, reservation.reservation_id)] = {
            "status": "reserved",
            "reserved_microusd": amount,
        }
        self.reservations.append(reservation)
        return reservation

    def settle(self, reservation, actual_cost_usd):
        amount = (
            reservation.reserved_microusd
            if actual_cost_usd is None
            else int(
                (actual_cost_usd * Decimal("1000000")).to_integral_value(
                    rounding=ROUND_CEILING
                )
            )
        )
        ledger = self._db.months[reservation.month]
        ledger["reserved_microusd"] -= reservation.reserved_microusd
        ledger["spent_microusd"] += amount
        self._db.reservations[
            (reservation.month, reservation.reservation_id)
        ]["status"] = "settled"

    def release(self, reservation):
        ledger = self._db.months[reservation.month]
        ledger["reserved_microusd"] -= reservation.reserved_microusd
        self._db.reservations[
            (reservation.month, reservation.reservation_id)
        ]["status"] = "released"


class _FakeProvider:
    def __init__(self):
        self.calls = []

    def generate(self, medicine_name, question, passages, *, max_output_tokens):
        self.calls.append((medicine_name, question, passages, max_output_tokens))
        return ProviderGeneration(
            answer="The label lists important warnings.",
            cited_passage_ids=(passages[0]["passage_id"],),
            insufficient_evidence=False,
            usage=ProviderUsage(input_tokens=120, output_tokens=24),
        )


class _FailingProvider:
    def __init__(self):
        self.calls = []

    def generate(self, medicine_name, question, passages, *, max_output_tokens):
        self.calls.append((medicine_name, question, passages, max_output_tokens))
        raise RuntimeError("provider response detail must not be printed")


def _settings(**overrides):
    values = {
        "firebase_project_id": LOCAL_EMULATOR_PROJECT_ID,
        "auth_emulator_host": "127.0.0.1:9099",
        "firestore_emulator_host": "127.0.0.1:8080",
        "ai_enabled": False,
        "ai_provider": "openai",
        "ai_model": "gpt-6-luna",
        "ai_api_key": "mock-secret-never-print",
    }
    values.update(overrides)
    return Settings(**values)


def _retriever():
    catalog = Path(__file__).resolve().parents[1] / "knowledge" / "catalog.json"
    return MedicineRetriever.from_file(catalog)


def test_smoke_makes_one_grounded_call_and_reconciles_usage(monkeypatch, capsys):
    monkeypatch.setenv("ENABLE_LIVE_PROVIDER_TEST", "true")
    db = _LedgerDb()
    spend_store = _FakeSpendStore(db)
    provider = _FakeProvider()

    result = run_one_smoke_request(
        settings=_settings(),
        retriever=_retriever(),
        provider=provider,
        spend_store=spend_store,
        ledger_db=db,
    )

    output = capsys.readouterr().out
    assert result == 0
    assert len(provider.calls) == 1
    assert provider.calls[0][1] == "What warnings are listed?"
    assert "side effects" not in repr(provider.calls[0])
    assert provider.calls[0][3] == 512
    assert len(spend_store.reservations) == 1
    assert "input_tokens=120" in output
    assert "output_tokens=24" in output
    assert "actual_request_cost_usd=0.0000240000" in output
    assert "citations_valid=PASS" in output
    assert "source_metadata_valid=PASS" in output
    assert "spend_ledger_reconciliation=PASS" in output
    assert "monthly_budget_enforced=PASS" in output
    assert "mock-secret-never-print" not in output


def test_provider_failure_is_not_retried_and_reserved_maximum_is_settled(
    monkeypatch,
    capsys,
):
    monkeypatch.setenv("ENABLE_LIVE_PROVIDER_TEST", "true")
    db = _LedgerDb()
    spend_store = _FakeSpendStore(db)
    provider = _FailingProvider()

    result = run_one_smoke_request(
        settings=_settings(),
        retriever=_retriever(),
        provider=provider,
        spend_store=spend_store,
        ledger_db=db,
    )

    output = capsys.readouterr().out
    reservation = spend_store.reservations[0]
    ledger = db.months[reservation.month]
    assert result == 1
    assert len(provider.calls) == 1
    assert ledger["spent_microusd"] == reservation.reserved_microusd
    assert ledger["reserved_microusd"] == 0
    assert "spend_ledger_reconciliation=PASS" in output
    assert "provider_request_count=1" in output
    assert "provider response detail" not in output


def test_smoke_requires_explicit_opt_in_before_any_provider_or_spend_call(
    monkeypatch,
    capsys,
):
    monkeypatch.delenv("ENABLE_LIVE_PROVIDER_TEST", raising=False)
    db = _LedgerDb()
    spend_store = _FakeSpendStore(db)
    provider = _FakeProvider()

    result = run_one_smoke_request(
        settings=_settings(),
        retriever=_retriever(),
        provider=provider,
        spend_store=spend_store,
        ledger_db=db,
    )

    assert result == 2
    assert provider.calls == []
    assert spend_store.reservations == []
    assert "explicit_opt_in_required" in capsys.readouterr().out


def test_smoke_rejects_nonapproved_model_before_reserving_or_calling_provider(
    monkeypatch,
):
    monkeypatch.setenv("ENABLE_LIVE_PROVIDER_TEST", "true")
    db = _LedgerDb()
    spend_store = _FakeSpendStore(db)
    provider = _FakeProvider()

    result = run_one_smoke_request(
        settings=_settings(ai_model="unverified-test-model"),
        retriever=_retriever(),
        provider=provider,
        spend_store=spend_store,
        ledger_db=db,
    )

    assert result == 1
    assert provider.calls == []
    assert spend_store.reservations == []


def test_backend_dotenv_loading_uses_local_file_without_overriding_process_env(
    monkeypatch,
    tmp_path,
):
    env_file = tmp_path / ".env"
    env_file.write_text(
        "OPENAI_API_KEY=placeholder-test-value\nMEDICINE_AI_MODEL=file-model\n",
        encoding="utf-8",
    )
    monkeypatch.setattr(config, "_BACKEND_ENV_PATH", env_file)
    monkeypatch.setenv("OPENAI_API_KEY", "process-only-test-value")
    monkeypatch.delenv("MEDICINE_AI_MODEL", raising=False)
    monkeypatch.delenv("PYTHON_DOTENV_DISABLED", raising=False)

    config.load_backend_env()

    assert config.os.environ["OPENAI_API_KEY"] == "process-only-test-value"
    assert config.os.environ["MEDICINE_AI_MODEL"] == "file-model"
