# MedicineMate

MedicineMate is a Flutter app configured for the Firebase project
`medicine-mate`.

## Firebase features

- Email/password sign-in and registration use Firebase Authentication.
- User profiles and app records are stored in Cloud Firestore under
  `users/{uid}`. Medicines, appointments, dose logs, and refill records are
  stored in that user's subcollections.
- The current prescription screens store compressed images as Base64 in the
  user's Firestore `prescriptions` and `prescriptionImages` subcollections.
  `PrescriptionStorageService` supports `users/{uid}/prescriptions/`, but the
  current screens do not call it.
- Push notifications use Firebase Cloud Messaging. Users can opt in from
  **Settings → Firebase push notifications**.
- Demo data tools are available only in debug builds so sample health records
  cannot be added from a production release.
- Account deletion requires the signed-in user's password again and removes the
  Firebase Auth account, user profile, Firestore records, prescription Storage
  files, and registered device records. **Clear health data** removes health
  records while retaining the sign-in account and profile.

## Android release signing

Release builds are not signed with the public debug key. For a signed release,
create a local, untracked `android/key.properties` file with `storeFile`,
`storePassword`, `keyAlias`, and `keyPassword`. Keep the keystore and this file
out of source control; use a protected upload key and Play App Signing for
distribution. Without this file, the release APK is unsigned.

## Before production

- Publish the Privacy Policy and Terms, then add accessible links to the
registration consent flow. They are not configured in this repository.
- App Check is not activated by the Flutter app source. Configure providers and
verify enforcement for the production Firebase apps in Firebase Console.
- Crash reporting and analytics are not integrated. Before release, evaluate
Firebase Crashlytics for diagnostics; exclude or redact health data and
credentials, and decide separately whether analytics is appropriate.
- The interaction checker uses a provider abstraction and deliberately shows
an unavailable state until a licensed, verified interaction source is
configured. NLM RxNav is the documented integration candidate because its
RxNorm normalization API is public, but the interaction endpoint was not
available from this project environment (HTTP 404). Do not enable
clinical results until the endpoint, licensing terms, normalization,
severity mapping, and attribution have been verified.
- The AI assistant currently uses a local, verified app-support service and
rejects medication/clinical questions. A secure backend integration must
implement `AiAssistantService`, authenticate requests server-side, avoid
embedding provider credentials in Flutter, minimize request fields to
`message`, `category`, and `appVersion`, and deploy a trusted endpoint
before clinical responses can be enabled. No backend URL or credentials
are configured in this repository.
- Caregiver/family sharing is intentionally blocked because secure UID-based
relationship enforcement and trusted backend authorization are not
configured. The repository/provider contract defines invitation expiry,
explicit consent, least-privilege permissions, acceptance, and revocation,
but no client-only relationship grant is implemented. Deploying this
workflow requires a trusted backend, secure Firebase rules, invitation
delivery, and tested account-switch/revocation behavior.
- Firebase Messaging now validates UID-scoped route payloads for medicine,
dose, and appointment taps, handles opened-app and cold-start launches,
deduplicates repeated routes, and rejects missing or unauthorized records.
Lock-screen text is generic. Live device, background-tap, and account-switch
routing still require real-device verification.
- Verify that the deployed Firestore and Storage rules match the source rules
before releasing.

## Before running

1. In Firebase Console, enable **Email/Password** under Authentication.
2. Create the Cloud Firestore database and enable the project's default
   Cloud Storage bucket.
3. Deploy the included per-user security rules:

   ```powershell
   firebase deploy --project medicine-mate --only firestore:rules,storage
   ```

4. For iOS push notifications, enable the Push Notifications capability in
   Xcode and add an APNs authentication key to the Firebase project.
5. For Web push, configure a Web Push certificate in Firebase Console and run
   with its public key:

   ```powershell
   flutter run -d chrome --dart-define=FIREBASE_VAPID_KEY=YOUR_PUBLIC_VAPID_KEY
   ```

Android, iOS, macOS, Web, and Windows Firebase app configurations are present.
The current FlutterFire setup does not include Linux. Firebase Messaging is
implemented for Android, iOS, macOS, and Web; it is not enabled on Windows.

## Reconfiguring Firebase

The generated options are in `lib/firebase_options.dart`. To refresh them after
changing Firebase apps or platforms, run:

```powershell
flutterfire configure --project=medicine-mate --platforms=android,ios,macos,web,windows
```

The Android package name is `com.example.medicine_mate`; the iOS and macOS
bundle identifier is `com.example.medicineMate`. Keep these aligned with the
registered Firebase apps.
