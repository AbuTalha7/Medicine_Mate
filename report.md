# MedicineMate Project Report

**Date:** 2026-12-07  
**Repository:** `AbuTalha7/Medicine_Mate`

## Executive Summary

MedicineMate is a cross-platform Flutter application for medicine and health schedule management. The app is integrated with Firebase for authentication, user data storage, prescription files, and push notifications. The implementation uses the Provider package for state management and includes dedicated screens and widgets for medicines, appointments, prescriptions, analytics, caregivers, reminders, and health reports.

## Current State

- Application package: `medicinemate`
- Version: `1.0.0+1`
- Framework: Flutter
- Language: Dart
- Dart SDK constraint: `^3.13.3`
- Configured platforms: Android, iOS, macOS, Web, and Windows
- Primary backend: Firebase

The repository currently contains uncommitted modifications and newly added source files. The report should therefore be treated as an overview of the working tree, not solely of the latest commit.

## Architecture

The application follows a feature-oriented Flutter structure:

- `lib/main.dart` initializes Firebase, messaging, and local notifications, then configures application providers and themes.
- `lib/models/` contains domain models for medicines, appointments, dose logs, refill records, and user profiles.
- `lib/providers/` contains ChangeNotifier classes for authentication, medicines, appointments, dose tracking, and settings.
- `lib/repositories/` separates repository interfaces and implementations, including an in-memory repository and a Firestore implementation.
- `lib/services/` contains Firebase messaging, local notification, and prescription storage services.
- `lib/screens/` contains application flows and feature screens.
- `lib/widgets/` contains reusable UI components.
- `lib/theme/` contains light and dark themes and theme state.

The app repository is injected through a single `MedicineRepository` instance in `main.dart`. Provider proxy classes reload medicine, appointment, and dose state based on the authenticated user.

## Core Features

The source tree indicates support for:

- Authentication and user registration
- Medicine inventory and medicine details
- Dose logging and dose history
- Appointment scheduling
- Refill history
- Prescription vault and prescription details
- Prescription file uploads
- Health analytics and calendar views
- Medication interaction checking
- AI assistant interface
- Caregiver and family management
- Caregiver invitations
- Family dashboards and member details
- Notifications and SOS flows
- Streaks and badges
- Health report export
- Scanner and scan result screens
- Profile and application settings
- Light/dark themes and configurable theme seed color

## Firebase Integration

Firebase is configured for the project `medicine-mate`.

- Authentication: email/password sign-in and registration
- Firestore: user profiles and app records under `users/{uid}` subcollections
- Cloud Storage: prescription uploads under `users/{uid}/prescriptions/`
- Cloud Messaging: push notification opt-in and notification handling
- Local notifications: scheduled or displayed notifications through `flutter_local_notifications`

Android, iOS, macOS, Web, and Windows Firebase configuration files or generated options are present. Linux is not included in the current FlutterFire configuration.

## Security Rules

### Firestore

The included Firestore rules allow read and write access only when the authenticated user UID matches the requested `users/{userId}` path. Nested user documents inherit the same ownership constraint.

### Storage

Prescription uploads are restricted to the matching authenticated user. The rules allow reads and writes only for prescriptions stored below `users/{userId}/prescriptions/`. Writes are additionally restricted to files smaller than 10 MB and to images or PDF documents.

## Dependencies

Key runtime dependencies include:

- `provider`
- `firebase_core`
- `firebase_auth`
- `cloud_firestore`
- `firebase_storage`
- `firebase_messaging`
- `flutter_local_notifications`
- `timezone`
- `flutter_timezone`
- `cupertino_icons`

Development dependencies include `flutter_test` and `flutter_lints`.

## Testing

The repository has a widget test at `medicinemate/test/widget_test.dart`. It verifies that the splash screen displays the MedicineMate name and the `Never miss a dose` tagline. Beyond this focused splash test, no additional test suite was identified in the initial source inventory.

## Platform and Setup Notes

Before running the app:

1. Enable Email/Password authentication in Firebase Console.
2. Create the Firestore database.
3. Enable the project's default Storage bucket.
4. Deploy the Firestore and Storage rules.
5. Configure iOS APNs capabilities and credentials for push notifications.
6. Configure a Web Push certificate/VAPID key for browser notifications.

The Android package name is `com.example.medicine_mate`. The iOS and macOS bundle identifier is `com.example.medicineMate`. Firebase app registrations should remain aligned with these identifiers.

## Recommendations

- Expand automated tests to cover authentication, providers, repositories, medicine flows, appointments, dose tracking, and storage interactions.
- Define a clear separation between online Firestore behavior and offline or fallback behavior.
- Add Firebase Emulator integration tests for Firestore and Storage security rules.
- Add validation and test coverage for prescription file types and size limits.
- Document user flows and feature ownership in the README.
- Review whether messaging support should be enabled or intentionally omitted for each platform.
- Address all outstanding working-tree changes before preparing a release or merging the implementation.
