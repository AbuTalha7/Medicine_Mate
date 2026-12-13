# MedicineMate

MedicineMate is a Flutter app configured for the Firebase project
`medicine-mate`.

## Firebase features

- Email/password sign-in and registration use Firebase Authentication.
- User profiles and app records are stored in Cloud Firestore under
  `users/{uid}`. Medicines, appointments, dose logs, and refill records are
  stored in that user's subcollections.
- Prescription files can be uploaded with `PrescriptionStorageService` to
  `users/{uid}/prescriptions/`.
- Push notifications use Firebase Cloud Messaging. Users can opt in from
  **Settings → Firebase push notifications**.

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
