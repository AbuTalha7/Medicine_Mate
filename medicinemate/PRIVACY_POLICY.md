# MedicineMate Privacy Policy

- **Version:** 1.0
- **Publisher:** Abu Talha (individual developer)
- **Effective date:** 22 December 2026 (2026-12-22)
- **Privacy and support contact:** [at2400793@gmail.com](mailto:at2400793@gmail.com)

This Policy describes information handling in MedicineMate as implemented in
the reviewed application source. It does not claim a particular legal
jurisdiction, regulatory compliance, or provider configuration that has not
been verified. Actual Firebase Console settings, provider terms, and
distribution-market requirements may differ from the source and require owner
verification.

## 1. Information the app handles

The information involved depends on the features you choose to use.

### Account and authentication information

Registration and sign-in support Google Sign-In and email/password through Firebase Authentication. For Google sign-in, the app receives the available Google profile name and email. For email/password sign-in, the app processes the email address and profile details the user provides. MedicineMate does not collect or store account passwords; Firebase Authentication handles password credentials, verification, and reset requests. Email/password accounts must complete email verification before accessing protected features. A phone number is optional profile information. The app stores the profile name, email, and phone number in Firestore and uses the Firebase account ID (UID) to scope account data. The app also stores legal acceptance versions, policy URLs, and acceptance timestamps on the account profile.

### Medicine, prescription, and appointment information

Records may include medicine names, dosage and schedule details, dose history,
stock and batch quantities, expiry dates, notes, photos, refills, pharmacy text,
appointments, and prescription details. Prescription images may be stored in
Firestore and Firebase Storage under account-scoped paths. Medicine photos are
stored in medicine records. Prescription OCR uses Google ML Kit on the selected
image path; the app code does not upload the image to a MedicineMate OCR
endpoint. OCR output can be inaccurate and should be checked before saving or
using it.

Separate medicine-image AI analysis exists as a development-only path. It
requires the image-tools feature to be enabled, local on-device privacy review,
and explicit confirmation that the edited image contains only a medicine
package or tablet and no identifying or patient information. If enabled, the
selected JPEG or PNG image (up to 1 MB) is sent to the local development
backend, which removes image metadata and normalizes it before sending it to
OpenAI for package-text or appearance analysis. This endpoint does not save the
image as a medicine record, but request metadata and an image hash may be used
for idempotency, quotas, and usage accounting. The backend and AI generation
are disabled by default in the app and restricted to a explicit local development configuration in Debug builds. No production image-analysis service or provider retention
behavior has been verified. Do not send images containing prescriptions,
patient labels, or identifying information.

### Fitness, sleep, and nutrition information

You may enter fitness goals, weight, water intake, workouts, sleep sessions,
meal and food details, and nutrient values such as calories, protein,
carbohydrates, fat, fiber, sugar, and sodium.

On supported Android devices, if you grant Health Connect permissions and use
the import feature, the app may read steps, distance, active calories, and
exercise/workout records. Imported daily activity and workout information,
including available source names and device identifiers, is saved to your
account data in Firestore. Sleep and nutrition records in the reviewed app are
user-entered; no Health Connect sleep or nutrition import was found.

### Emergency information

Emergency contacts and optional emergency medical information (notes,
allergies, and a medication summary) are stored in account-scoped Firestore
collections. A configurable emergency number and a legacy emergency contact
number are also stored in local device preferences. Emergency information is
not automatically sent. If you explicitly include it in an editable SMS draft,
you can review it in the device's messaging app before deciding whether to
send.

### Notifications and device information

Local preferences can include reminder settings, quiet hours, privacy mode,
notification read state, appearance choices, and other display settings. If
you enable push registration and platform requirements are met, the app
registers with Firebase Messaging and associates the registration identifier
with your account in Firestore. Messaging registration can be disabled in
Settings. The app attempts to unregister and remove the account-owned device
record during sign-out or account deletion; it does not directly request
deletion of the Firebase Installation ID.

Local notifications may include medicine or appointment names unless the
notification privacy preference hides sensitive content. The operating system
controls lock-screen visibility and notification history. Background remote
notifications can be displayed by the operating system before app code can
process them.

### Reports, diagnostics, and pending actions

The app calculates adherence, trends, inventory status, and report content
from your records. A PDF report may include your name, medicines, dose history,
appointments, adherence, and inventory. It is generated locally. If you choose
to save it privately, the PDF and report metadata are uploaded to your
account-scoped Firebase Storage and Firestore paths. If you print or share it,
the destination you select receives the copy.

Offline dose actions may be stored locally in secure storage and synchronized
when the device reconnects. A pending action can include dose details, a
medicine identifier/signature, stock change, operation identifier, and retry
state. The app also has a legacy preference-storage migration path.

On supported Android, iOS, and macOS release builds, the app enables Firebase
Crashlytics collection for unhandled errors. The app code sends generic error
categories and stack traces rather than original Dart exception text, but
native crashes and provider SDK diagnostics may include additional app,
device, operating-system, or technical information. The app does not provide
an in-app Crashlytics opt-out in the reviewed implementation. Crashlytics
Console configuration, report contents, delivery, and retention have not been
verified for this project.

## 2. How information is used and where it goes

### Firebase services

The app is designed to use:

- **Firebase Authentication** for Google and email/password account creation, sign-in, email verification, password reset, and account identity.
- **Cloud Firestore** for profiles and account-scoped medicine, dose,
  appointment, refill, prescription, wellness, nutrition, sleep, emergency,
  report metadata, and device-registration records.
- **Firebase Storage** for prescription image files and, when you explicitly
  save one, private health-report PDFs.
- **Firebase Messaging and Firebase Installations** for optional device
  registration and message routing.
- **Firebase App Check** for app-attestation tokens when the build and project
  configuration enable it. The reviewed source does not establish that
  production App Check enforcement is active.
- **Firebase Crashlytics** for unhandled release-build diagnostics as described
  above.

Repository Firestore and Storage rules are intended to scope access to the
authenticated account. Source code does not prove that production rules,
project settings, locations, App Check enforcement, or backup settings are
deployed or configured as intended. Firebase data locations and provider
retention/deletion behavior require owner verification.

### openFDA medicine-label lookup

When you use the interaction checker, the app sends selected medicine names to
the public openFDA Drug Labels API over HTTPS. The request does not include
your profile, dose history, appointments, or other patient-specific records
in the inspected implementation. openFDA receives the queried medicine names
and ordinary request/network metadata. Results may be incomplete and do not
establish that a combination is safe.

### Assistant and optional AI processing

The default app assistant uses local, predefined app-support responses. It
does not send those prompts to a remote AI model in the reviewed flow, and its
messages are not persisted by that service. It is not a general clinical
chatbot.

Separate medicine-information backend code is disabled by default and
restricted in the app to a local emulator configuration. If an operator
explicitly enables that development feature and configures a provider, model,
and API key, the question, medicine name, and retrieved medicine-label passages
may be sent to that AI provider for an answer. No production AI backend or
successful production AI request has been verified. This optional development
path must not be treated as an active release feature.

The separate medicine-image analysis path requires an explicit in-app
confirmation after local privacy review. If enabled, it sends the selected
edited image to the development backend and OpenAI as described above; the
backend strips image metadata before provider processing. The app does not
save that uploaded image as a medicine record. Provider processing and
retention terms require owner verification.

### Other providers and user-selected destinations

Google ML Kit is used for on-device prescription text recognition in the
reviewed app code. SDK-level telemetry and model-download behavior have not
been independently verified. Health Connect supplies activity data only after
you grant permission and use the import feature. Printing, sharing, phone, and
SMS actions hand information to the device app or service you choose; those
providers then handle it under their own practices.

No Firebase Analytics initialization or advertising SDK/data-sharing flow was
found in the reviewed app configuration. This source review cannot establish
services operating outside the repository or independent platform/SDK
processing.

## 3. SOS and sensitive sharing

MedicineMate does not dispatch emergency services or automatically contact
anyone. SOS actions open the device dialer or prepare an editable message only
after user confirmation; the app does not place the call or send the SMS. For
urgent help, contact local emergency services directly.

Emergency medical information remains in the user's account unless the user
chooses to include it in a message draft. The user can review and edit the draft
in the SMS application. The app must not be understood to have delivered an
alert or shared information merely because the dialer or messaging application
opened.

## 4. Retention and deletion

The app does not define automatic expiration periods for health records.
Account records generally remain until you delete supported records or request
account deletion, subject to the limitations below and provider retention
practices that have not been verified.

### Clear Health Data

The in-app Clear Health Data action attempts to delete the supported medicine,
dose, appointment, refill, prescription, report, fitness, wellness, Health
Connect, sleep, nutrition, and emergency-information records from Firestore. It
also attempts to remove prescription and saved report files from Firebase
Storage and cancels local reminders. It retains the Firebase account and
profile, emergency contacts, emergency-contact settings, and account
preferences, including push-registration preferences and the account's
device-registration record. It does not unregister push messaging. The
configured emergency number and legacy emergency contact number also remain
in local device preferences.

**Important current limitation:** this action does not explicitly clear the
locally stored pending-dose queue. A queued action may synchronize after health
records are cleared. The Firebase SDK offline cache is not explicitly cleared
either. Therefore this action cannot guarantee removal of every local copy or
prevent all queued data from reappearing. Already delivered notifications,
device backups, and provider backups may also remain. This limitation requires
owner attention and should be addressed before representing Clear Health Data
as complete erasure.

### Account deletion

Account deletion requires reauthentication with the sign-in provider linked to the account (Google reauthentication for Google accounts or the current password for email/password accounts). The app attempts to cancel reminders, unregister messaging, clear account-specific local preferences and pending dose actions, delete account-scoped Firestore records and Storage files, and delete the Firebase Authentication account. The flow reports
incomplete cleanup and supports retry/recovery when a step fails. A successful
client-side flow does not establish immediate deletion from provider backups,
the Firebase SDK cache, operating-system notification history, or third-party
destinations.

An empty `accountDeletionLocks/{uid}` Firestore document may remain to prevent
stale sessions from recreating deleted data. The app does not directly request
Firebase Installation ID deletion. Account deletion does not remove copies of
reports saved or shared elsewhere. The global emergency-number preference and
appearance preferences are not part of account-specific preference cleanup.

### Individual records and exports

The app provides deletion controls for supported records, but deleting a
medicine may retain historical dose and refill records. Storage cleanup can
fail separately from metadata deletion. Exported, printed, or shared reports
are outside the app's control after handoff.

## 5. Security

The application uses Google Sign-In and email/password through Firebase Authentication, account-scoped data paths, repository Firestore and Storage rules, and provider-specific reauthentication for account deletion. Pending offline actions use a secure-storage plugin abstraction.
These are implementation details, not a guarantee of absolute security,
encryption of every copy, or correct production configuration. The Firebase
Console, deployment state, provider controls, and security testing against a
live production project have not been verified.

## 6. Your choices and requests

You can manage supported account records and preferences in the app, disable
push registration, and request account deletion through the available
in-app flow. Availability of legal rights and response procedures depends on applicable
law. No jurisdiction-specific rights, identity-verification process, or request
handling timelines are stated here. Any additional publisher identity or
postal-address disclosures required in an intended market must be determined
under applicable law; no home address is published in this Policy.

For privacy requests or support, contact
[at2400793@gmail.com](mailto:at2400793@gmail.com).

## 7. Adults and children

MedicineMate is intended for adults aged 18 or older and is not intended for
people under 18. The app's technical ability to prevent all underage use has
not been established. If the owner learns that information from a person under
18 has been collected, the owner should review and handle it under applicable
law.

## 8. Changes to this policy

Material changes will be published with an updated version and effective date.
The app records accepted policy versions, URLs, and timestamps and requires
re-consent when configured versions, effective dates, or URLs change.

## 9. Owner verification and service configuration

The following facts are not established by the repository and should be
checked against the release app, provider settings, and intended markets:

- Whether any additional publisher identity or postal-address disclosures are
  required in an intended market. No home address is published here.
- Firebase project services, data locations, rules, backup settings, retention,
  and deletion propagation.
- Crashlytics settings, consent requirements, report contents, and retention.
- Google ML Kit telemetry/model behavior and Health Connect permission and
  transfer disclosures.
- FCM registration, message senders, payloads, and actual delivery.
- Whether any remote AI provider will be enabled in a
  future release, including OpenAI image analysis, and the relevant processors, regions, and retention.
- App store privacy/data-safety declarations and jurisdiction-specific rights,
  age, and notice requirements.
- A complete data-retention schedule and privacy-request process.

No GDPR, HIPAA, or other legal compliance or certification claim is made by
this Policy.
