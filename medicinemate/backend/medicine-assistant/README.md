# Medicine Information API

The backend supports isolated local Firebase emulators and a separate
DevelopmentCloud runtime on Render Free for caregiver testing. Render is
restricted to `medicine-mate-dev-abutalha`, requires a matching Firebase Admin
secret, rejects emulator routing, and keeps AI provider calls disabled. AI
answer generation remains off unless explicitly enabled in the local
development runtime.

The bundled sample corpus contains six OTC product-label records covering
Aspirin, Ibuprofen, and Acetaminophen. It was rechecked against openFDA on
2026-12-20 against the source snapshot dated 2026-12-18, is intentionally
incomplete, and is **not clinically reviewed**.
The records are not recommendations to use a product. openFDA warns that its
data is unvalidated and must not be relied on for medical-care decisions.
Verify current product packaging and consult a pharmacist or clinician.
Generic `Aspirin`, `Ibuprofen`, and `Acetaminophen` queries are intentionally
ambiguous because multiple product labels are represented.

The source labels were queried by record ID from the official openFDA Drug
Label API:

- https://api.fda.gov/drug/label.json?search=id%3A%22008ee85b-5cac-45a6-a857-a828f8125175%22
- https://api.fda.gov/drug/label.json?search=id%3A%224526b08f-a640-90b9-e063-6294a90a1189%22
- https://api.fda.gov/drug/label.json?search=id%3A%224bd1345d-d116-426e-825f-bbf29381746a%22
- https://api.fda.gov/drug/label.json?search=id%3A%22460cceff-0b2e-cbfe-e063-6394a90aa46f%22
- https://api.fda.gov/drug/label.json?search=id%3A%2222d94fd9-9488-a812-e063-6394a90a7ffc%22
- https://api.fda.gov/drug/label.json?search=id%3A%2249576408-6940-93c6-e063-6394a90a6fa8%22

The openFDA terms describe most data as CC0 unless otherwise marked, while
noting some content supplied by private entities may have third-party rights.
The rights status of the individual label records has not been independently
reviewed. Review rights before redistributing or expanding this corpus.

## Requirements

- Python 3.12
- Firebase CLI for local Auth and Firestore emulators
- No model-provider credentials are needed for retrieval-only use or automated
  tests. Gemini generation requires an optional backend-only API key.

Install the backend and test dependencies from this directory:

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r requirements-dev.txt
```

In a separate terminal, from `medicinemate/`, start only local emulators:

```powershell
firebase emulators:start --project demo-medicinemate-integration --only auth,firestore,storage
```

In the backend terminal, from `medicinemate/backend/medicine-assistant/`:

```powershell
$env:APP_ENV = 'development'
$env:FIREBASE_PROJECT_ID = 'demo-medicinemate-integration'
$env:FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:9099'
$env:FIRESTORE_EMULATOR_HOST = '127.0.0.1:8080'
python -m uvicorn app.main:app --host 127.0.0.1 --port 8000
```

`GET http://127.0.0.1:8000/health` is an unauthenticated liveness check only.
Both `POST /v1/medicine-info/retrieve` and
`POST /v1/medicine-info/answer` always require a valid Firebase ID token and a
valid Firebase App Check token. There is no development bypass.
The Auth emulator can issue local ID tokens; the app has no App Check emulator.
This means the local backend has no supported end-to-end Flutter App Check
path. It remains unavailable to the standard app, and token verification must
not be bypassed to make it work. Automated tests replace the Firebase SDK
verification boundary with a strict test verifier for API contract and App
Check enforcement; no tests make a provider or production Firebase request.

The Flutter service in `lib/services/medicine_info_retrieval_service.dart`
provides retrieval and answer calls, accepts only `medicine_name` and `query`,
and attaches Firebase Auth and App Check tokens. The assistant screen has
three explicit modes: local app support, retrieval-only public label excerpts,
and restricted evidence-backed generated answers. Backend access is disabled
unless a Debug build explicitly enables the local backend, uses the isolated
Firebase emulator project, supplies a local backend URL, and enables Debug App
Check. Generation additionally requires an explicit Flutter build flag and
`MEDICINE_AI_ENABLED=true` in the local backend process. There is no production
URL or production Firebase path in the Flutter configuration.

The local Firebase Emulator Suite does not provide a supported App Check
verification path, so a successful authenticated Flutter-to-backend request
has not been verified. Do not bypass Auth or App Check to make the app appear
connected. Establish and verify a valid development App Check arrangement
before treating the Flutter/backend path as operational.

The Flutter gates are compile-time `--dart-define` values:
`MEDICINEMATE_USE_FIREBASE_EMULATORS=true`,
`MEDICINEMATE_MEDICINE_INFO_BACKEND_URL=http://10.0.2.2:8000` (Android
emulator; use `http://127.0.0.1:8000` with the required USB reverse mappings
for a physical device),
`MEDICINEMATE_APPCHECK_DEBUG_ENABLED=true`, and
`MEDICINEMATE_MEDICINE_INFO_ENABLED=true`. They are all disabled or empty by
default. `MEDICINEMATE_AI_GENERATION_ENABLED=true` is a separate optional
Debug-only switch; it does not enable generation unless the backend also has
`MEDICINE_AI_ENABLED=true` and a valid provider configuration. These flags do
not make the current emulator App Check limitation go away, and no production
Firebase or backend configuration should be used for this local workflow.

### Gemini generation and image analysis

The backend uses the official `google-genai` SDK. Set `MEDICINE_AI_PROVIDER`
to `gemini`, `MEDICINE_AI_MODEL` to the model already approved by backend
configuration, and provide `GEMINI_API_KEY` **only to the backend process**
when deliberately testing an isolated development environment. The API key
must never be added to Flutter, source control, command output, or logs. Keep
`MEDICINE_AI_ENABLED` false by default. AI calls use bounded timeouts, one
provider attempt, strict structured output, per-user image quotas, monthly
request/token/spend limits, idempotency, and atomic Gemini spending/token
settlement. Accounting errors fail closed. The Flutter generation gate
`MEDICINEMATE_AI_GENERATION_ENABLED=true` is also required and is Debug-only.
These settings do not enable production AI or remove the local App Check
verification requirement.

The authenticated `POST /v1/medicine-info/image-analysis` endpoint accepts a
JPEG or PNG package/tablet image only after per-request consent and a privacy
review attestation. It enforces actual image format, byte, dimension, and
pixel limits, applies EXIF orientation, re-encodes to strip metadata, does not
persist image bytes, and never includes image data in logs or idempotency
records. The Flutter image tool shows a preview, supports cropping and opaque
redaction, performs on-device OCR privacy checks, and asks for explicit
consent before each upload. The user must inspect the preview: automated
recognition can miss personal information, so images containing a patient
label, prescription, identifiable information, or personal health records
must not be uploaded. The backend cannot independently prove the truth of a
client's privacy attestation; do not treat it as a substitute for user review.

Package mode asks Gemini only to extract visibly printed package text into
bounded structured fields. Missing or unreadable values remain unavailable;
interpretations must be grounded in visible text. Results are unverified and
must be checked against the package. The tool does not diagnose, prescribe,
recommend dosage/treatment, or assess personal safety. Tablet mode returns
visual observations only and always abstains from identifying a medicine.
The six bundled openFDA labels are not a tablet identification catalog.
Possible matches remain unavailable until a reviewed, verified imprint
catalog is added; users should ask a pharmacist to identify an unknown tablet.
Never send identifiable patient information, prescriptions, or health records
to Gemini Free Tier.

The tool remains disabled when either the backend generation setting or
Flutter Debug flag is off. The local Firebase Emulator Suite does not provide
a supported App Check verifier, so tests use a strict test verifier and do
not make live Firebase or AI provider calls. No test or documentation setting
should bypass Auth or App Check.

For isolated Firestore quota/accounting tests, from the project root use the
checked-in `firebase.test.json` configuration and demo project only:

```powershell
$env:PYTHONPATH = 'backend\medicine-assistant'
$env:PATH = (Resolve-Path 'backend\medicine-assistant\.venv\Scripts').Path + ';' + $env:PATH
firebase --config firebase.test.json emulators:exec --project demo-medicinemate-integration --only auth,firestore "python -m pytest -q backend/medicine-assistant/tests/test_firestore_ai_spend_emulator.py backend/medicine-assistant/tests/test_firestore_image_quota_emulator.py"
```

The tablet identification limitation is intentional: no verified imprint
catalog is present. A real Flutter-to-backend App Check request and a live
Gemini image request require an independently configured, authorized
development environment and must be explicitly tested; local contract tests
are not evidence that external provider access works.

## Local caregiver-sharing API (Debug emulator only)

## Canonical caregiver permission model

The implemented and enforced permission model contains seven independent
permissions:

| Permission | Authorized resources |
|---|---|
| `medicine_list` | Medicine list metadata |
| `medication_schedule` | Medication schedules |
| `dose_history` | Dose logs and adherence summaries |
| `appointments` | Appointment metadata |
| `health_reports` | Shared report metadata and PDF/image streaming |
| `prescription_information` | Prescription metadata and authorized private file streaming |
| `wellness_summary` | Daily steps and water summaries |

Permissions default to false and are stored as a complete server-owned
permission set. Owners grant or revoke them; caregivers cannot modify consent.
Every resource endpoint and private-document download calls
`authorized_relationship` again and checks the exact permission, active status,
expiry, account-deletion state, and caregiver UID. Wellness is retained as an
implemented permission because it is exposed by the Flutter UI and backend.

The same emulator-only FastAPI app also exposes a caregiver-sharing API. It
continues to require both verified Firebase ID tokens and Firebase App Check
tokens on every route. The server derives actor UIDs only from verified claims;
patient UIDs in resource paths are selectors and are always checked against an
active relationship and that resource's exact permission.

| Method | Path | Purpose |
|---|---|---|
| POST | `/v1/caregiver/invitations` | Create one-time invitation with explicit permissions and 24/72/168-hour expiry |
| POST | `/v1/caregiver/invitations/validate` | Validate token and return a limited patient display name and permission preview |
| POST | `/v1/caregiver/invitations/accept` | Consume a pending invitation and create an active relationship transactionally |
| POST | `/v1/caregiver/invitations/decline` | Consume a pending invitation as declined |
| GET | `/v1/caregiver/patient/relationships` | List the authenticated patient's relationships and invitations |
| GET | `/v1/caregiver/caregiver/relationships` | List patients authorized for the authenticated caregiver |
| PATCH | `/v1/caregiver/relationships/{id}/permissions` | Replace a relationship's full permission set |
| DELETE | `/v1/caregiver/relationships/{id}` | Revoke relationship access |
| DELETE | `/v1/caregiver/relationships/{id}/remove` | Allow an authorized caregiver to remove their own relationship |
| DELETE | `/v1/caregiver/invitations/{id}` | Revoke a pending invitation |
| GET | `/v1/caregiver/relationships/{id}/audit` | Read participant-visible security events |
| GET | `/v1/caregiver/patients/{uid}/profile` | Read limited patient identity after relationship authorization |
| GET | `/v1/caregiver/patients/{uid}/medicines` | Read medicine-list projection |
| GET | `/v1/caregiver/patients/{uid}/schedule` | Read prescribed schedule projection |
| GET | `/v1/caregiver/patients/{uid}/dose-history` | Read dose history and summary |
| GET | `/v1/caregiver/patients/{uid}/appointments` | Read shared appointment projection |
| GET | `/v1/caregiver/patients/{uid}/reports` | Read persisted, explicitly shared report metadata, if present |
| GET | `/v1/caregiver/patients/{uid}/prescriptions` | Read explicitly shared prescription metadata |
| GET | `/v1/caregiver/patients/{uid}/{resource}/{id}/document` | Stream authorized private report/prescription bytes |
| POST | `/v1/caregiver/cleanup/account` | Revoke patient- and caregiver-side relationships for the caller |
| POST | `/v1/caregiver/cleanup/health-data` | Revoke patient-side relationships for the caller |

Invitation secrets are returned only once in the create response. Firestore
stores a SHA-256 token hash, not the secret. Unknown, expired, self, revoked,
and consumed invitations use a generic unavailable response. Caregiver health
responses are read-only projections; report metadata is empty unless persisted
report documents exist. The owner can explicitly persist a generated PDF as a
private shareable report; it is not publicly linked.

For private document streaming, configure both `STORAGE_EMULATOR_HOST` (or
`FIREBASE_STORAGE_EMULATOR_HOST`) and `FIREBASE_STORAGE_BUCKET` for the local
Storage emulator. The route returns bounded bytes with `Cache-Control:
no-store`; it never returns a public URL. No Storage emulator configuration
means document retrieval fails closed.

The Flutter caregiver screens, provider, HTTP service, and cleanup hooks are
implemented. Caregiver HTTP is available only in explicitly configured Debug
builds: either the local emulator project or DevelopmentCloud with its
Render HTTPS URL and the `medicine-mate-dev-abutalha` Firebase project.
DevelopmentCloud builds do not route Firebase through emulators. Debug
emulator initialization changes the app's runtime Firebase project ID only
for that build; the checked-in production Firebase configuration remains
`medicine-mate`. Release builds always keep caregiver HTTP unavailable.

The local Firebase Emulator Suite does not provide an App Check verifier that
can be used by this backend. The backend still requires Firebase ID-token and
App Check verification for every route, and the Flutter service still attaches
both tokens. Consequently, a successful live Flutter-to-backend caregiver
request is not verified. The Render runtime still requires both Firebase
ID-token and App Check verification; do not disable either verifier or treat a
debug build/API mock test as end-to-end proof. Production caregiver access
remains disabled and is not part of the Render deployment.

## Flutter assistant integration status

The assistant screen defaults to local, documented app-support answers and
requires an explicit user mode selection for retrieval-only excerpts or
generated answers. Text requests use the backend client only when the
compile-time Debug, environment, and App Check gates are configured. Release
builds and the `medicine-mate` Firebase project cannot activate the caregiver
client. The Render deployment keeps AI provider calls disabled; the local
emulator App Check path is unavailable, so end-to-end Flutter/backend
authentication has not been verified. No token-verification bypass or
production backend URL should be introduced.

Retrieval responses contain passages and source metadata, not generated
answers. They explicitly mark the corpus as not clinically reviewed. The
sample corpus supports exact product aliases only; generic names with
multiple products are returned as ambiguous, and unknown or partial medicine
names return insufficient evidence.

## Local-only AI answer route

The answer route sends only a canonicalized, allowlisted general question and
the exact retrieved public passages to the explicitly selected provider. It
does not send Firebase user IDs, names, personal medicine records, prescription
photos, OCR text, or profile data. The route rejects common first/second-person and personal-health
markers, and accepts only a small allowlist of general-label questions; do not
enter personal health information. These are conservative input restrictions,
not clinical or privacy certification. There are no calls to the model when
the feature flag is off, the medicine is ambiguous, retrieval is insufficient,
the request is outside the allowlist, or the spending reservation fails.

## Local one-request provider smoke test

The backend loads configuration from this directory's `.env` file and does not
override variables already set in the process environment. Copy
`.env.example` to `.env` only if `.env` does not already exist, then set
`OPENAI_API_KEY` in that local file using a trusted text editor. Never commit
the `.env` file or paste the key into chat. Root `.gitignore` excludes `.env`
files while allowing `.env.example`.

The live smoke script is an explicit, manually started one-request check. It
requires the local Firestore emulator to be running and both emulator hosts
configured locally, the isolated emulator project, exact configured model
`gpt-6-luna`, and
`MEDICINE_AI_ENABLED=false`. It reserves and reconciles the existing Firestore
spending ledger, checks local retrieval abstention for an unsupported query,
then makes one direct OpenAI Responses API call with only the synthetic
low-dose aspirin label question and retrieved public passages. SDK retries
are disabled. It prints no generated answer, key, or provider error body.

Run from this backend directory after configuring `.env` and starting local
emulators:

```powershell
$env:ENABLE_LIVE_PROVIDER_TEST = 'true'
try {
    .\.venv\Scripts\python.exe -m app.live_provider_smoke
} finally {
    Remove-Item Env:\ENABLE_LIVE_PROVIDER_TEST -ErrorAction SilentlyContinue
}
```

The script uses the Firebase Admin SDK directly against the local Firestore
emulator for its spending ledger; it does not call the authenticated HTTP
route and therefore does not validate Firebase Auth or App Check for a live
request. Do not bypass Auth or App Check to use this script. Automated route
tests remain responsible for checking those boundaries. A local smoke test is
not production-readiness or clinical-validation evidence.

For OpenAI, `OPENAI_CHAT_MODEL` takes precedence over the legacy
`MEDICINE_AI_MODEL` setting. The selected model must have a verified entry in
the backend spending-price table. `OPENAI_EMBEDDING_MODEL` and `RAG_DATA_DIR`
are loaded as configuration, but the current bundled-catalog retriever does
not generate embeddings or read its corpus from `RAG_DATA_DIR`; setting these
values alone does not enable vector retrieval.

The sample configuration selects `gpt-6-luna`, listed as current and priced
at $0.10 / 1M input tokens and $0.50 / 1M output tokens. The local
configuration may select `gpt-4o-mini`; OpenAI currently marks it deprecated,
but its model page still lists the Responses endpoint and structured outputs,
at $0.15 / 1M input tokens and $0.60 / 1M output tokens. Its price entry is
retained for accurate accounting when explicitly configured; it is not the
recommended new default. See the [GPT-6 Luna model
details](https://developers.openai.com/api/docs/models/gpt-6-luna),
[GPT-4o mini model details](https://developers.openai.com/api/docs/models/gpt-4o-mini),
and [official pricing](https://developers.openai.com/api/docs/pricing).

## Gemini provider (disabled by default)

The backend also includes an optional Google Gemini adapter using the
`google-genai` SDK. It accepts `gemini-3.8-flash` or the REST-style
`models/gemini-3.8-flash` setting; the adapter removes the `models/` prefix
before calling the SDK. It requests JSON matching the same answer schema used
by OpenAI, applies a 20-second timeout, disables SDK retries, and maps Gemini
prompt, candidate, and thinking token usage into the existing spend ledger.

Gemini remains opt-in and `MEDICINE_AI_ENABLED` remains `false` by default.
The common selection variables are `MEDICINE_AI_ENABLED`,
`MEDICINE_AI_PROVIDER`, and `MEDICINE_AI_MODEL`; OpenAI can additionally use
`OPENAI_CHAT_MODEL` to select its chat model. OpenAI requires
`OPENAI_API_KEY`; Gemini requires `GEMINI_API_KEY`. Only the key for the
selected provider is loaded, and neither provider's key is a fallback for the
other. Use backend-only environment configuration or a trusted secret manager;
never put provider keys in Flutter, source control, or test fixtures. Example
placeholders are in `.env.example`.
Both providers remain subject to the backend's development-only configuration:
`APP_ENV=development`, the isolated `demo-medicinemate-integration` Firebase
project, and local Firebase emulator hosts. This is not authorization to
connect production Firebase or deploy an AI-enabled backend.

The existing per-user/global request quotas and monthly USD spend ceiling
apply to both providers. A second transactional ledger independently caps
Gemini use at 10 requests, 40,960 input tokens, and 5,120 output tokens per
UTC month by default. These are conservative application limits, not claims
about Google's own quotas or free-tier availability. Missing usage metadata
is charged at the full reserved request/token amount. If reported usage or
cost exceeds its reservation, settlement records the actual amount (saturating
aggregate counters at the signed 64-bit ledger limit while retaining the exact
per-reservation value and an overflow marker), rejects that answer, and blocks
further requests once the configured ceiling or token budget is exhausted.
This can mean provider charges already incurred exceed the application ceiling
for the single anomalous call; the ceiling is a pre-call reservation control,
not a provider-side hard spending limit. Provider-account billing limits are
required to cap charges that occur after a request has already been accepted.

The [official Gemini 3.8 Flash model page](https://ai.google.dev/gemini-api/docs/models/gemini-3.8-flash)
lists stable status and structured-output support. The paid standard text
prices listed when this configuration was prepared on 2026-12-20 are $0.75 /
1M input tokens and $3.75 / 1M output tokens through 2026-12-31, changing to
$1.50 / 1M input tokens and $7.50 / 1M output tokens from 2027-01-01. The
runtime price registry uses those dated rates and is still bounded by the
existing $5 monthly ceiling. Re-check [current Gemini pricing](https://ai.google.dev/gemini-api/docs/pricing)
and account/model availability before any provider enablement; if rates or
model terms change, update the registry and tests first. The code does not
treat free-tier access as unlimited or use zero-dollar pricing.

Google's model documentation distinguishes free-tier and paid-tier data
handling; free-tier prompts may be used to improve Google products. Do not
send personal or identifiable health information to this provider, and do
not enable Gemini until the account's data-processing terms and paid-tier
configuration have been reviewed. The route continues to send only the
canonical approved general question and public catalog passages, never user
records, Firebase identifiers, prescriptions, or OCR data. Enabling this
adapter does not authorize a production deployment or change this backend's
local-emulator-only Firebase boundary.

OpenAI's API data-controls documentation says API content is not used to train
or improve models by default, but abuse-monitoring logs may retain prompts and
responses for up to 30 days. Zero Data Retention requires approval and is not
assumed here. See [OpenAI data controls](https://developers.openai.com/api/docs/guides/your-data/)
and [usage policies](https://openai.com/policies/usage-policies/). Do not
enable this for user-submitted health information.

To explicitly enable a provider in a backend terminal, retain all local
emulator environment values above and set the matching provider/model and
backend-only secret. For example, OpenAI uses:

```powershell
$env:MEDICINE_AI_ENABLED = 'true'
$env:MEDICINE_AI_PROVIDER = 'openai'
$env:MEDICINE_AI_MODEL = 'gpt-6-luna'
$env:MEDICINE_AI_MAX_INPUT_TOKENS = '4096'
$env:MEDICINE_AI_MAX_OUTPUT_TOKENS = '512'
$env:MEDICINE_AI_MONTHLY_SPEND_CEILING_USD = '5.00'
# Supply OPENAI_API_KEY through a backend-only secret manager/environment.
```

For Gemini, select `MEDICINE_AI_PROVIDER=gemini`, set
`MEDICINE_AI_MODEL=models/gemini-3.8-flash`, and supply `GEMINI_API_KEY`
through a backend-only secret manager/environment instead. Do not configure
both providers' keys as a fallback mechanism.

### Gemini adapter smoke test

`app.gemini_provider_smoke` makes exactly one direct call to the existing
`GeminiProvider` per invocation: either the harmless synthetic text fixture or
an explicitly supplied package image. It uses the existing structured
response parsing, 20-second timeout, and single-attempt SDK configuration.
Text generation uses the SDK Pydantic `response_schema`, while package/image
analysis uses the existing image Pydantic schema. The script loads the backend
`.env` for process environment configuration when no explicit mapping is
provided, then validates emulator-only values. It does not initialize Firebase
or print responses, image contents, API keys, or raw provider errors.

This is a provider-adapter check only. It does not call the authenticated
application routes and does not test Firebase Auth/App Check, request quotas,
idempotency, or Firestore accounting. It is not a way to invoke or bypass those
application safeguards. Each direct provider call can incur a Google charge
and is not reconciled against the application's Firestore spend/token ledgers.
The script also requires the isolated emulator environment values as a
fail-closed development check, but makes no Firebase connection. Keep all
normal route safeguards enabled for application testing.

Run these commands in the same PowerShell process that already has
`GEMINI_API_KEY`; do not echo or re-enter the key. These assignments affect
only that PowerShell process. Do not use `setx`, production Firebase settings,
or real patient data.

Setup:

```powershell
Set-Location 'D:\Mobile App\medicinemate\backend\medicine-assistant'
$env:PYTHON_DOTENV_DISABLED = 'true'
$env:APP_ENV = 'development'
$env:FIREBASE_PROJECT_ID = 'demo-medicinemate-integration'
$env:FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:19099'
$env:FIRESTORE_EMULATOR_HOST = '127.0.0.1:18080'
$env:MEDICINE_AI_ENABLED = 'true'
$env:MEDICINE_AI_PROVIDER = 'gemini'
$env:MEDICINE_AI_MODEL = 'models/gemini-3.8-flash'
```

Text smoke test (one request):

```powershell
.\.venv\Scripts\python.exe -m app.gemini_provider_smoke --text --confirm-live-request
```

Image smoke test (one request; provide a reviewed, non-identifiable package
photo, not an illustration, prescription, or patient-labeled image):

```powershell
.\.venv\Scripts\python.exe -m app.gemini_provider_smoke --image 'C:\path\to\reviewed-package.jpg' --confirm-live-request --confirm-image-non-identifiable
```

The image is validated, re-encoded to strip metadata, held in memory only, and
not saved. The command requires an explicit non-identifiable-image confirmation.
Each invocation prints a pass/fail status, model, structured-result counts, and
provider-reported token counts when available; it never prints the generated
answer or image-derived field contents. A package response is not verified
medical information. The exit code is `0` for a parsed structured response,
`1` for a provider/image/response failure, and `2` when opt-in or safe
development configuration is missing.

Run the focused offline tests without making provider requests:

```powershell
$env:PYTHON_DOTENV_DISABLED = 'true'
.\.venv\Scripts\python.exe -m pytest -q tests\test_gemini_provider_smoke.py
```

AI activation fails closed unless the provider and a model with a verified
price entry are explicitly configured: `openai` with `gpt-6-luna`, or `gemini`
with `gemini-3.8-flash` (also accepted with a `models/` prefix). Prices are not
accepted as arbitrary environment overrides. The monthly ceiling can be
lowered but cannot exceed $5.00. Token limits cannot exceed 4,096 input and
512 output tokens. Input sizing uses a conservative UTF-8 byte upper bound
rather than an assumed model tokenizer mapping; provider-reported usage is
used for settlement when available. Gemini's token budget is additionally
controlled by `MEDICINE_AI_GEMINI_MONTHLY_REQUEST_LIMIT`,
`MEDICINE_AI_GEMINI_MONTHLY_INPUT_TOKEN_LIMIT`, and
`MEDICINE_AI_GEMINI_MONTHLY_OUTPUT_TOKEN_LIMIT`; configured values cannot
exceed the development safety caps.
Before generation, a Firestore transaction reserves twice the configured
maximum token cost against the monthly ceiling; after generation it reconciles
with provider-reported input/output usage, or charges the full reservation if
usage is absent or the provider call fails. A failed ledger operation blocks
generation. Actual spend/token usage is reconciled transactionally; usage
above the reservation is recorded, the response is rejected, and later
reservations are evaluated against that actual usage. Crashed processes may
leave a reservation held for the rest of that month, conservatively reducing
available budget.

Existing Firestore request quotas are retained and shared between retrieval
and answer requests: 10 requests per user/day, 60 per user/month and 300
globally/month. At the listed standard rates, the configured maximum token
counts cost about $0.0006656 per completed request before the 2x reservation
factor; 300 such requests would be about $0.20 of provider usage, or about
$0.40 reserved, under these assumptions. The transactional $5 budget remains
the final application-level limit, not a provider-side account spending cap.

The answer response includes an answer, the relevant medicine name, safety and
evidence notices, and source references assembled only from passages actually
retrieved by the server. Model-produced citation IDs are checked against
retrieved passages. Server-side checks reject malformed responses, known
prohibited-advice patterns, and answer clauses that do not exactly match a
complete clause in cited passage text after case and punctuation normalization.
The model is instructed not to paraphrase. These checks do not validate the
clinical correctness or currency of source material and are not a guarantee of
clinical safety.
Retrieved evidence is incomplete and not clinically reviewed. It is not
personalized medical advice, and must not be used to diagnose, prescribe,
adjust medication, or confirm individual safety.

OpenAI and Gemini answer requests require an `Idempotency-Key`. The Flutter
provider retains a cryptographically secure key for the same medicine/query
after an ambiguous transport failure, for up to 24 hours. It discards the key
after a successful response, for different request content, or after expiry.
The backend scopes keys to the verified user and fingerprints the medicine,
canonical question, provider, and model with an HMAC keyed by the random
request key; it does not persist the raw question as the fingerprint.
Reusing a key for different input
returns `409 idempotency_conflict`; a duplicate still in progress returns
`409 idempotency_in_progress`. Completed responses are replayed for up to
24 hours without another provider call or quota charge. If atomic settlement
fails, the backend retains only the reservation/accounting inputs in a
non-expiring pending state; the same key retries settlement without calling
the provider again. Such a recovery returns `503 ai_budget_unavailable`
instead of the answer, because the answer is not persisted before settlement.
Other clients must reuse their original request key after an uncertain
transport failure; the service does not automatically retry HTTP requests.
Expired cache entries are ignored and pruned on the next check or claim.
`firestore.indexes.json` configures Firestore TTL on the user-scoped
idempotency document's `expires_at` field; TTL deletion is asynchronous and
must be deployed and verified separately before production rollout. Firestore
rules deny client access to the idempotency collection, and the backend uses
the Admin SDK.

Run backend tests:

```powershell
python -m pytest -q
```

Run the repeatable relevance and abstention evaluation:

```powershell
python -m pytest -q -s tests\test_retrieval_evaluation.py
```

Re-check every catalog record, product/ingredient metadata, alias grounding,
date, and exact passage against the live official source:

```powershell
python -m app.verify_catalog_sources
```

The emulator-specific Auth and Firestore quota tests are skipped by the plain
pytest command. To run them from the `medicinemate/` project root:

```powershell
$env:PYTHONPATH = (Resolve-Path .\backend\medicine-assistant).Path
firebase emulators:exec --project demo-medicinemate-integration --only auth "python -m pytest -q backend\medicine-assistant\tests\test_firebase_auth_emulator.py"
firebase emulators:exec --project demo-medicinemate-integration --only firestore "python -m pytest -q backend\medicine-assistant\tests\test_firestore_quota_emulator.py"
firebase emulators:exec --project demo-medicinemate-integration --only firestore,storage "python -m pytest -q backend\medicine-assistant\tests\test_caregiver_firestore_emulator.py backend\medicine-assistant\tests\test_caregiver_storage_emulator.py"
Remove-Item Env:\PYTHONPATH
```

For local emulator mode, startup requires `APP_ENV=development`, the
`demo-medicinemate-integration` project, and local Firebase emulator hosts.
Render Free mode instead requires `APP_ENV=development_cloud`, the exact
DevelopmentCloud project, a matching service-account secret, disabled
emulator routing, and disabled AI. The default local quota store uses the
Firestore emulator and does not fall back to in-memory or production
Firestore. See [RENDER_DEPLOYMENT.md](RENDER_DEPLOYMENT.md) for the separate
Render deployment procedure.
