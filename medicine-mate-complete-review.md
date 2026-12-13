# MedicineMate — Complete Repository Review

**Basis:** the current working tree at review time. Source line references below point to the working tree, not necessarily the last commit. This is a read-only application review; only this report file is being added.

**Working-tree note:** the repository already contained many modified and untracked files before this report was created. Those files were not reverted or edited. In particular, the app source and configuration were already dirty. Treat this report as describing the exact code that was inspected, not as a clean-commit audit.

**Validation performed:** `flutter analyze` and `flutter test` were run from `medicinemate/`; results are included in Part 7. No live Firebase console/database read was performed while preparing this report. A prior task did successfully deploy the repository's Firestore rules to project `medicine-mate`; that external action does not prove that the deployed rules still match the console today.

## Part 1 of 8 — Project Overview and Startup

### 1. `lib/` inventory

Each current Dart source file under `lib/` is listed once.

**Root/configuration**
- `lib/main.dart` — Firebase/service startup, dependency providers, app theme and root screen.
- `lib/firebase_options.dart` — generated Firebase app options for web, Android, iOS, macOS and Windows.

**Models**
- `lib/models/appointment.dart` — appointment data and JSON conversion.
- `lib/models/dose_log.dart` — dose status/log data and JSON conversion.
- `lib/models/medicine.dart` — medicine, stock and schedule data and JSON conversion.
- `lib/models/refill_record.dart` — refill record data and JSON conversion.
- `lib/models/user_profile.dart` — name, email and phone profile data.

**Providers**
- `lib/providers/appointment_provider.dart` — appointment state and repository operations.
- `lib/providers/auth_provider.dart` — Firebase Auth state and Firestore user profile.
- `lib/providers/dose_provider.dart` — dose logs, status operations and dose statistics.
- `lib/providers/medicine_provider.dart` — medicine inventory, refills and stock updates.
- `lib/providers/settings_provider.dart` — forwards theme notifier changes to listeners.

**Repositories**
- `lib/repositories/medicine_repository.dart` — data-layer interface.
- `lib/repositories/firestore_medicine_repository.dart` — authenticated-user Firestore implementation.
- `lib/repositories/in_memory_repository.dart` — in-process sample-data implementation; it is not selected in `main.dart`.

**Screens**
- `lib/screens/add_appointment_screen.dart` — appointment form/save.
- `lib/screens/add_medicine_screen.dart` — medicine form/save and links to scanner/interactions.
- `lib/screens/ai_assistant_screen.dart` — local demonstration chat.
- `lib/screens/analytics_screen.dart` — static adherence chart/summary.
- `lib/screens/appointments_screen.dart` — provider-backed upcoming/past appointment list.
- `lib/screens/calendar_screen.dart` — static calendar/schedule display.
- `lib/screens/caregiver_management_screen.dart` — static caregiver/family management UI.
- `lib/screens/dashboard_screen.dart` — dashboard, quick links and sample summary cards.
- `lib/screens/family_group_dashboard_screen.dart` — static family summary.
- `lib/screens/family_member_detail_screen.dart` — static family member detail.
- `lib/screens/health_report_export_screen.dart` — report preview and UI-only export controls.
- `lib/screens/history_screen.dart` — static medication history.
- `lib/screens/home_screen.dart` — static medicine list and detail navigation.
- `lib/screens/interaction_checker_screen.dart` — static interaction examples.
- `lib/screens/inventory_screen.dart` — provider-backed stock list/refill.
- `lib/screens/invite_caregiver_screen.dart` — local-only invitation form.
- `lib/screens/login_screen.dart` — login UI.
- `lib/screens/main_navigation.dart` — four-tab root navigation.
- `lib/screens/medicine_detail_screen.dart` — static medicine detail/actions.
- `lib/screens/notifications_screen.dart` — static notification list.
- `lib/screens/onboarding_screen.dart` — three local onboarding slides.
- `lib/screens/prescription_detail_screen.dart` — static prescription detail.
- `lib/screens/prescription_vault_screen.dart` — static prescription list.
- `lib/screens/profile_screen.dart` — profile, links and logout.
- `lib/screens/refill_history_screen.dart` — static refill history.
- `lib/screens/registration_screen.dart` — registration UI.
- `lib/screens/scan_result_screen.dart` — static scan-result fields and simulated save.
- `lib/screens/scanner_screen.dart` — simulated scanner UI.
- `lib/screens/settings_screen.dart` — theme, local settings and push registration.
- `lib/screens/sos_screen.dart` — SOS confirmation UI.
- `lib/screens/sos_sent_screen.dart` — static “alert sent” confirmation.
- `lib/screens/splash_screen.dart` — animated startup screen.
- `lib/screens/streaks_badges_screen.dart` — static streak, badge and leaderboard UI.

**Services**
- `lib/services/firebase_messaging_service.dart` — Firebase Messaging registration and callbacks.
- `lib/services/notification_service.dart` — local notifications and remote-message display.
- `lib/services/prescription_storage_service.dart` — authenticated Cloud Storage file operations.

**Theme**
- `lib/theme/app_theme.dart` — light/dark Material themes.
- `lib/theme/theme_controller.dart` — in-memory global theme mode and seed color.

**Widgets**
- `lib/widgets/appointment_card.dart` — appointment card.
- `lib/widgets/badge_tile.dart` — badge tile.
- `lib/widgets/bouncing_dots.dart` — animated splash dots.
- `lib/widgets/caregiver_card.dart` — caregiver card.
- `lib/widgets/chat_bubble.dart` — chat message bubble.
- `lib/widgets/ecg_painter.dart` — splash ECG painter.
- `lib/widgets/family_member_card.dart` — family member card.
- `lib/widgets/floating_pills.dart` — splash background pill painter.
- `lib/widgets/interaction_result_card.dart` — interaction result card.
- `lib/widgets/medicine_card.dart` — medicine summary card.
- `lib/widgets/prescription_card.dart` — prescription card.
- `lib/widgets/round_bot_fab.dart` — animated assistant launcher.
- `lib/widgets/scan_frame.dart` — scanner-frame drawing.
- `lib/widgets/status_chip.dart` — status chip used in caregiver/family cards.
- `lib/widgets/stock_card.dart` — inventory stock card.

### Other files, dependencies and Android configuration

- `test/widget_test.dart` is the only file found under `test/`.
- The image assets present are `assets/images/banner.png`, `assets/images/logo.png` and `assets/images/medicine.png`; `pubspec.yaml` declares `assets/images/` at lines 68–70.
- `firebase.json` points Firestore rules to `firestore.rules` and Storage rules to `storage.rules` (lines 2–7). It also includes FlutterFire app mappings for Android, iOS, macOS, web and Windows (lines 8–26).
- `.firebaserc` maps the default project to `medicine-mate` (lines 1–5).
- `firestore.rules` and `storage.rules` are described in Part 3 and quoted in Part 8.
- `pubspec.yaml` declares Dart SDK `^3.13.3` (line 22). Runtime dependencies: Flutter SDK; `provider ^6.1.2`; `flutter_local_notifications ^23.0.1`; `timezone ^0.11.2`; `flutter_timezone ^5.1.1`; `cupertino_icons ^1.0.8`; `firebase_core ^5.2.0`; `firebase_auth ^7.1.0`; `cloud_firestore ^7.2.0`; `firebase_storage ^14.1.0`; `firebase_messaging ^17.1.0` (lines 30–45). Dev dependencies: Flutter test SDK and `flutter_lints ^6.0.0` (lines 47–56).
- `android/app/src/main/AndroidManifest.xml` declares `POST_NOTIFICATIONS`, `SCHEDULE_EXACT_ALARM` and `RECEIVE_BOOT_COMPLETED` (lines 1–4), a scheduled-notification receiver (lines 37–39), and a boot receiver whose `android:enabled` is `false` (lines 40–50).
- `android/app/google-services.json` is present. Its package name is `com.example.medicine_mate` (line 12), matching `applicationId` and `namespace` in `android/app/build.gradle.kts` (lines 11 and 23). The Google Services plugin is declared in `android/settings.gradle.kts` (line 24) and applied in the app Gradle file (line 4).
- Firebase `projectId` is `medicine-mate` for web (firebase options line 47), Android (57), iOS (65), macOS (74) and Windows (83). Linux is explicitly unsupported by `DefaultFirebaseOptions.currentPlatform` (lines 31–35).

### 2. Startup sequence and route selection

`main()` initializes Flutter bindings, awaits Firebase, awaits Firebase Messaging initialization, awaits local-notification initialization, and only then calls `runApp`:

```dart
WidgetsFlutterBinding.ensureInitialized();
await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
await FirebaseMessagingService.instance.initialize();
await NotificationService.instance.init();
runApp(const MedicineMateApp());
```

Evidence: [main.dart](./medicinemate/lib/main.dart#L19).

The global repository is `FirestoreMedicineRepository`, not `InMemoryRepository` ([main.dart](./medicinemate/lib/main.dart#L27)). The providers are declared in this order: `AuthProvider`; `MedicineProvider` proxying Auth; `AppointmentProvider` proxying Auth; `DoseProvider` proxying both Auth and Medicine; `SettingsProvider` ([main.dart](./medicinemate/lib/main.dart#L34)). Medicine, appointment and dose proxies call `reloadForUser(auth.currentUserId)` in their `update` callbacks ([main.dart](./medicinemate/lib/main.dart#L37)). Provider creation is lazy by default because no provider sets `lazy: false`; declaration order is not proof every provider is instantiated immediately. Dose and Settings have no screen consumer found, so they may not be instantiated during ordinary navigation.

The app constructs light and dark themes from the selected seed color and uses the global theme mode; initial mode is light ([main.dart](./medicinemate/lib/main.dart#L71), [theme_controller.dart](./medicinemate/lib/theme/theme_controller.dart#L4)). The root `home` is always `SplashScreen` ([main.dart](./medicinemate/lib/main.dart#L83)). There is no root auth gate that chooses MainNavigation for an already-signed-in user. Splash replaces itself with Onboarding; Onboarding replaces itself with Login; successful login replaces Login with MainNavigation; successful registration clears the stack and opens MainNavigation ([splash_screen.dart](./medicinemate/lib/screens/splash_screen.dart#L67), [onboarding_screen.dart](./medicinemate/lib/screens/onboarding_screen.dart#L40), [login_screen.dart](./medicinemate/lib/screens/login_screen.dart#L27), [registration_screen.dart](./medicinemate/lib/screens/registration_screen.dart#L49)).

### 3. Splash screen

Splash owns four controllers: intro (3.5 seconds), pulse (1.4 seconds), pills (9 seconds) and background (7 seconds); normal motion starts intro/pulse/pills/background and navigates after 3.5 seconds. Reduced motion skips the animated sequence and navigates after one second. Navigation uses a 600 ms fade. It cancels the timer and disposes all four controllers in `dispose()` ([splash_screen.dart](./medicinemate/lib/screens/splash_screen.dart#L19), [splash_screen.dart](./medicinemate/lib/screens/splash_screen.dart#L47), [splash_screen.dart](./medicinemate/lib/screens/splash_screen.dart#L67), [splash_screen.dart](./medicinemate/lib/screens/splash_screen.dart#L82)). The splash also animates the logo, ECG, typewriter tagline and dots ([splash_screen.dart](./medicinemate/lib/screens/splash_screen.dart#L167)).

## Part 2 of 8 — Authentication and User Profile

### 4. Register, login, logout, password reset and Google sign-in

- **Login:** `AuthProvider.login()` locally checks a basic email regex and password length ≥ 6, then calls `signInWithEmailAndPassword`, obtains the Firebase `User`, and awaits `_loadUserProfile`. The Login screen awaits the provider result, checks `mounted`, then replaces itself with MainNavigation on success ([auth_provider.dart](./medicinemate/lib/providers/auth_provider.dart#L37), [login_screen.dart](./medicinemate/lib/screens/login_screen.dart#L27)).
- **Registration:** validates name, email, phone digit count (10–13) and password length (≥ 6), calls `createUserWithEmailAndPassword`, updates the Firebase display name, then writes `users/{uid}` with `profile.toJson()`. A Firebase Auth error or Firebase error returns `false`; there is no rollback/delete of the newly created Auth account ([auth_provider.dart](./medicinemate/lib/providers/auth_provider.dart#L70), [auth_provider.dart](./medicinemate/lib/providers/auth_provider.dart#L90)). Registration screen displays provider/form errors and clears the route stack on success ([registration_screen.dart](./medicinemate/lib/screens/registration_screen.dart#L49)).
- **Logout:** awaits Firebase `signOut()`, clears `isLoggedIn`, `currentUser` and `error`, then notifies listeners. Profile clears the route stack and returns to Login ([auth_provider.dart](./medicinemate/lib/providers/auth_provider.dart#L122), [profile_screen.dart](./medicinemate/lib/screens/profile_screen.dart#L16)).
- **Forgot password:** not implemented. No password-reset call or forgot-password screen was found in `lib/`.
- **Google sign-in:** not implemented. The Login screen's Google button has `onPressed: null` ([login_screen.dart](./medicinemate/lib/screens/login_screen.dart#L133)); no Google Auth package or Google sign-in method was found.
- **Visible errors:** Login and registration render `AuthProvider.error` in their screens ([login_screen.dart](./medicinemate/lib/screens/login_screen.dart#L102), [registration_screen.dart](./medicinemate/lib/screens/registration_screen.dart#L186)). Auth exception mapping covers invalid credential/wrong password/user not found, email already in use, invalid email, weak password and network failure; other codes use Firebase's message or a generic authentication error ([auth_provider.dart](./medicinemate/lib/providers/auth_provider.dart#L171)).

### 5. Signed-in identity and user changes

`AuthProvider` subscribes to `FirebaseAuth.authStateChanges()`, reads `FirebaseAuth.currentUser?.uid` through `currentUserId`, clears local profile/login state on a null auth user, and loads a profile for a non-null user ([auth_provider.dart](./medicinemate/lib/providers/auth_provider.dart#L20), [auth_provider.dart](./medicinemate/lib/providers/auth_provider.dart#L35), [auth_provider.dart](./medicinemate/lib/providers/auth_provider.dart#L130)). The repository also reads `FirebaseAuth.instance.currentUser?.uid` at the time of each operation. Reads return an empty list when uid is null; writes throw `StateError` ([firestore_medicine_repository.dart](./medicinemate/lib/repositories/firestore_medicine_repository.dart#L67), [firestore_medicine_repository.dart](./medicinemate/lib/repositories/firestore_medicine_repository.dart#L107)).

Medicine, Appointment and Dose providers reload when the proxy sees a changed uid. `reloadForUser` schedules a microtask rather than clearing lists synchronously ([medicine_provider.dart](./medicinemate/lib/providers/medicine_provider.dart#L49), [appointment_provider.dart](./medicinemate/lib/providers/appointment_provider.dart#L43), [dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L50)). Their `load()` methods replace their lists on success, but on failure only set `error`; they do not clear a prior user's list ([medicine_provider.dart](./medicinemate/lib/providers/medicine_provider.dart#L35)). Thus prior data can remain in provider memory during reload and, if a new user's load fails, can remain displayed. Logout normally triggers a null-uid read that returns an empty list, but clearing is asynchronous.

### 6. Profile document and missing-document behavior

`UserProfile` has required `name`, `email`, `phone` strings. `toJson` writes those three fields, and `fromJson` defaults missing values to empty strings ([user_profile.dart](./medicinemate/lib/models/user_profile.dart#L1)).

`_loadUserProfile(User user)` gets `users/{user.uid}`. If `snapshot.data()` is null, it creates a profile from Firebase Auth display name/email/phone and writes it to that same document; otherwise it decodes the document ([auth_provider.dart](./medicinemate/lib/providers/auth_provider.dart#L140)). This is the existing ensure-if-missing behavior, but it is not a separately named `ensureProfile()` method.

Important actual failure path: on a `FirebaseException`, `_loadUserProfile` creates an in-memory profile, sets `isLoggedIn = true`, stores an error, and returns normally. Since login awaits this method and then returns `true`, login can navigate to MainNavigation even though the Firestore profile was not loaded or saved ([auth_provider.dart](./medicinemate/lib/providers/auth_provider.dart#L158)). Registration does not delete the Auth user when its Firestore profile write fails, leaving the Auth account created.

## Part 3 of 8 — Data Layer

### 7. Models and serialization

- **Medicine:** `id`, `name`, `dosage`, `frequency`, legacy `time`, `foodInstruction`, `category`, nullable `startDate`, `doseTimes` (`List<TimeOfDay>`), `totalStock`, `remainingStock`, `lowStockThreshold`, `isCritical`, `notes`. Defaults: empty id, category `Tablet`, no start date/times, total stock defaults to remaining stock in the constructor, threshold 10, non-critical, empty notes ([medicine.dart](./medicinemate/lib/models/medicine.dart#L3)). JSON writes every field; dates use ISO strings/null; each TimeOfDay is a `{hour, minute}` map ([medicine.dart](./medicinemate/lib/models/medicine.dart#L70)). `fromJson` uses `DateTime.tryParse` for startDate and defaults missing fields; missing `totalStock` is explicitly decoded as 0, not constructor fallback ([medicine.dart](./medicinemate/lib/models/medicine.dart#L87)).
- **DoseLog:** `id`, `medicineId`, `scheduledTime`, nullable `actualTime`, `DoseStatus` (`upcoming`, `taken`, `missed`, `skipped`, `snoozed`). DateTimes use ISO strings; status serializes by enum name and decodes with `DoseStatus.values.byName`, which throws for an unknown status ([dose_log.dart](./medicinemate/lib/models/dose_log.dart#L1), [dose_log.dart](./medicinemate/lib/models/dose_log.dart#L32)). `DateTime.parse` is used for required and non-null optional dates.
- **Appointment:** `id`, `doctorName`, `reason`, `dateTime`, `location`, `notes`; dateTime is ISO string and parsed by `DateTime.parse` ([appointment.dart](./medicinemate/lib/models/appointment.dart#L1)).
- **RefillRecord:** `id`, `medicineId`, `quantityAdded`, `date`, `pharmacy`; date is ISO string and parsed by `DateTime.parse` ([refill_record.dart](./medicinemate/lib/models/refill_record.dart#L1)).
- **UserProfile:** `name`, `email`, `phone`; all are strings and missing JSON values default to `''` ([user_profile.dart](./medicinemate/lib/models/user_profile.dart#L1)).

No model converts Firestore `Timestamp`; data uses ISO strings/maps. Local DateTime values serialized without an explicit timezone offset are parsed as local DateTimes on the receiving device. That preserves a local-looking time but does not encode a timezone/instant policy. `Medicine.copyWith` cannot clear `startDate` because null means “keep old”; `DoseLog.copyWith` cannot clear `actualTime` for the same reason ([medicine.dart](./medicinemate/lib/models/medicine.dart#L36), [dose_log.dart](./medicinemate/lib/models/dose_log.dart#L18)).

### 8. Repository interface and implementations

`MedicineRepository` exposes reads/writes for medicines, dose logs, refill records and appointments; appointments and medicines also have update/delete methods. It has no profile or Storage methods ([medicine_repository.dart](./medicinemate/lib/repositories/medicine_repository.dart#L6)).

**Firestore implementation** uses `users/{currentUid}/{subcollection}`. Reads call `.get()` on the whole subcollection and decode all documents. Adds call `.set({...data, 'id': documentId})`, generating a Firestore document ID when model id is empty. Updates call `.set(data)` (full replacement/upsert, not merge); deletes call `.delete()`. It has no `try/catch`, batch or transaction ([firestore_medicine_repository.dart](./medicinemate/lib/repositories/firestore_medicine_repository.dart#L67), [firestore_medicine_repository.dart](./medicinemate/lib/repositories/firestore_medicine_repository.dart#L78), [firestore_medicine_repository.dart](./medicinemate/lib/repositories/firestore_medicine_repository.dart#L88)).

Method/path mapping:
- `getMedicines/addMedicine/updateMedicine/deleteMedicine` → `users/{uid}/medicines`.
- `getDoseLogs/logDose` → `users/{uid}/doseLogs`; `logDose` uses `.set`, so it upserts by log id.
- `getRefillRecords/addRefill` → `users/{uid}/refillRecords`.
- `getAppointments/addAppointment/updateAppointment/deleteAppointment` → `users/{uid}/appointments`.

The paths are built by `_userCollection` as `.collection('users').doc(userId).collection(collection)` ([firestore_medicine_repository.dart](./medicinemate/lib/repositories/firestore_medicine_repository.dart#L118)). Queries contain no `where`, `orderBy` or compound query in this repository; no composite index is required by the current repository queries.

**In-memory implementation** seeds four medicines and two appointments, starts with empty dose/refill lists, and modifies ordinary process memory only. It is not created by `main.dart`; it does not persist across app restarts ([in_memory_repository.dart](./medicinemate/lib/repositories/in_memory_repository.dart#L8), [in_memory_repository.dart](./medicinemate/lib/repositories/in_memory_repository.dart#L53)).

### 9. All Firebase data paths and rules comparison

| Data | Actual path | Backend | Rule result |
|---|---|---|---|
| Auth profile | Firestore `users/{uid}` | Firestore | Allowed for owner |
| Medicines | Firestore `users/{uid}/medicines/{id}` | Firestore | Allowed for owner |
| Dose logs | Firestore `users/{uid}/doseLogs/{id}` | Firestore | Allowed for owner |
| Refills | Firestore `users/{uid}/refillRecords/{id}` | Firestore | Allowed for owner; code name is `refillRecords`, not `refills` |
| Appointments | Firestore `users/{uid}/appointments/{id}` | Firestore | Allowed for owner |
| Messaging installation | Firestore `users/{uid}/devices/{installationId}` | Firestore | Allowed for owner |
| Prescriptions | Storage `users/{uid}/prescriptions/{fileName}` | Cloud Storage | Allowed by Storage rule for owner, subject to rule size/type condition |

`firestore.rules` allows authenticated users to read/write only their own `users/{userId}` document and recursively everything beneath it. It does not allow documents outside `users/{uid}/...`; no code Firestore write outside that root was found ([firestore.rules](./medicinemate/firestore.rules#L5), [firebase_messaging_service.dart](./medicinemate/lib/services/firebase_messaging_service.dart#L94)). The recursive rule is broader than a per-collection schema rule because it permits any nested document under the user's own tree, but it does not grant cross-user access.

Storage rules permit an owner to read the user's prescription files and write/delete under that location; upload size must be below 10 MiB and declared contentType must match image or PDF ([storage.rules](./medicinemate/storage.rules#L5)).

## Part 4 of 8 — Providers and Business Logic

### 10. Provider state, loading and writes

- **AuthProvider:** `isLoggedIn`, `currentUser`, `isLoading`, `error`; login, register, logout; auth-state subscription; profile read/create. Its Firebase profile failure fallback is documented in Part 2.
- **MedicineProvider:** medicines list, `isLoading`, `error`, loaded uid; exposes immutable list, `lowStockMedicines`, lookup, load/reload, add/update/delete, refill, adjustStock. Load notifies before and after the async read; write operations await repository then reload. Refill updates medicine stock first, adds refill record second, then reloads; these are separate writes, not atomic ([medicine_provider.dart](./medicinemate/lib/providers/medicine_provider.dart#L35), [medicine_provider.dart](./medicinemate/lib/providers/medicine_provider.dart#L70)).
- **AppointmentProvider:** appointments list, loading/error/loaded uid; `upcoming` and `past` are based on current DateTime; load/reload/add/update/delete, with writes followed by reload ([appointment_provider.dart](./medicinemate/lib/providers/appointment_provider.dart#L19)).
- **DoseProvider:** logs, loading/error/loaded uid and a MedicineProvider dependency; load/reload, generation, late status, status changes, snooze and derived calculations. It is wired as a proxy depending on Auth and Medicine but no screen reads it ([main.dart](./medicinemate/lib/main.dart#L55)).
- **SettingsProvider:** reads/writes theme mode and seed color through global notifiers; it has no persistence ([settings_provider.dart](./medicinemate/lib/providers/settings_provider.dart#L5)).

Medicine, appointment and dose provider `load()` methods catch any `exception`, set `error`, and notify in `finally`; on failure they retain the previous list. This differs from write methods, which allow repository errors to propagate to callers ([medicine_provider.dart](./medicinemate/lib/providers/medicine_provider.dart#L35), [appointment_provider.dart](./medicinemate/lib/providers/appointment_provider.dart#L29), [dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L36)).

### 11. Dose generation, statuses and calculations

`todayDoses` filters existing logs by local year/month/day and sorts by scheduled time. `generateTodayDoses()` loops all medicines; it uses `doseTimes`, or parses the legacy `time` as a single daily time when `doseTimes` is empty. It creates a log per time for today and uses a deterministic medicine/time id. It does **not** inspect `frequency` or `startDate`; malformed legacy time components default to zero in `_parseLegacyTime` ([dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L23), [dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L56), [dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L210)).

`markLateDoses()` marks an `upcoming` log missed only when it is more than 60 minutes late, then reloads. It is only called from `generateTodayDoses()`. No UI calls either method, so this automatic generation/missed path is not running from the app's screens ([dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L83)).

`markTaken(id)` returns if there is no in-memory log or it is already taken; otherwise it writes status `taken` plus `actualTime=now`, decrements stock by one, and reloads. The dose-log write and stock write are separate. If the stock update fails after the log succeeds, the log can say Taken while stock is unchanged. Concurrent calls can also race because there is no transaction/lock. `adjustStock` rejects a negative result, but the dose can still be marked taken when stock is zero ([dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L98), [medicine_provider.dart](./medicinemate/lib/providers/medicine_provider.dart#L96)).

`markMissed`/`markSkipped` write a new status. `snooze` marks the existing log `snoozed` and adds a hard-coded 10 minutes to its scheduled time; it does not call `NotificationService.scheduleSnooze`. `nextUpcomingDose` only accepts status `upcoming`, so snoozed doses are excluded ([dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L108), [dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L113), [dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L130)). No undo method exists.

Current formulas:
- `todayTakenCount`: count of today's logs whose status is `taken`; `todayTotalCount`: all today's logs, regardless of status ([dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L125)).
- `adherenceForDays(days)`: `taken / relevant`, where relevant logs have scheduled time after `now - Duration(days: days)`; empty set returns 0. It has no upper time bound, so future logs (if present) count in the denominator ([dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L141)).
- `currentStreak`: begins today and walks backward by 24-hour increments; each day must have at least one log and every log that day must be taken, otherwise it returns the streak so far. A no-dose day today returns 0 even if yesterday was perfect ([dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L152)).
- `weeklyAdherence`: seven local calendar dates, each day's taken count divided by that day's total logs; empty days return 0 ([dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L171)).
- `points`: each taken log is 10 points. Unlock flags compare points/streak to 10 points or 3/7/30/90 days ([dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L187)).
- No days-of-stock-left formula is implemented. Inventory displays “`remainingStock of totalStock units`” as `daysLeft`, which is a unit count, not days ([inventory_screen.dart](./medicinemate/lib/screens/inventory_screen.dart#L149)).

### 12. Dose method call sites

Search across all `lib/**/*.dart` found only definitions and provider-internal calls for `generateTodayDoses`, `markLateDoses`, `markTaken`, `markMissed`, `markSkipped` and `snooze`; no screen/widget calls them. `markLateDoses` is called only by `generateTodayDoses`. No `undo` method or call exists. The visible Taken/Snooze buttons in Medicine Detail have empty callbacks ([medicine_detail_screen.dart](./medicinemate/lib/screens/medicine_detail_screen.dart#L127)).

## Part 5 of 8 — Screens and Navigation

### 13. Screen inventory and actual behavior

“Partial” means some useful behavior is real but significant behavior/data remains static or incomplete. “UI only” means the screen does not perform its apparent backend operation.

| Screen | How reached | Data source | Actions that work / do not work | Status and evidence |
|---|---|---|---|---|
| Add Appointment | Appointments → `+` | Firestore via AppointmentProvider; local notification scheduling | Saves appointment; schedules selected reminders. Location/notes optional. | Partial — awaits provider and scheduler ([add_appointment_screen.dart](./medicinemate/lib/screens/add_appointment_screen.dart#L77)) |
| Add Medicine | Dashboard, Home, Inventory | Firestore via MedicineProvider | Saves medicine. Scanner/interactions are separate UI routes. | Partial — awaits `addMedicine` ([add_medicine_screen.dart](./medicinemate/lib/screens/add_medicine_screen.dart#L37)) |
| AI Assistant | Dashboard quick action/FAB, Profile, Interaction Checker | Hard-coded initial chat and canned local answer | Typing adds a fixed “demo answer”; clear chat works locally. | UI/demo — answer string is literal ([ai_assistant_screen.dart](./medicinemate/lib/screens/ai_assistant_screen.dart#L43)) |
| Analytics | Dashboard | Hard-coded chart/stat values | Export navigates to report; period chips do nothing. | UI only — `0.92`, `54`, `4`, `2` constants ([analytics_screen.dart](./medicinemate/lib/screens/analytics_screen.dart#L57)) |
| Appointments | Dashboard | AppointmentProvider/Firestore | Upcoming/past filter, refresh, retry, add. | Partial/working data flow ([appointments_screen.dart](./medicinemate/lib/screens/appointments_screen.dart#L48)) |
| Calendar | Bottom tab | Hard-coded month, days, schedule | Previous/next month buttons are empty callbacks. | UI only — fixed November 2026 ([calendar_screen.dart](./medicinemate/lib/screens/calendar_screen.dart#L24)) |
| Caregiver Management | Profile | Hard-coded caregiver/patient/invitation data | Invite opens form; manage sheet changes temporary local switch state. Remove/accept/decline do nothing. | UI only ([caregiver_management_screen.dart](./medicinemate/lib/screens/caregiver_management_screen.dart#L91)) |
| Dashboard | MainNavigation Home tab | Greeting/name and medicine count are provider-backed; summary, next dose, streak are static | Routes to other screens; static next medicine is Vitamin D regardless of provider data. | Partial ([dashboard_screen.dart](./medicinemate/lib/screens/dashboard_screen.dart#L23), [dashboard_screen.dart](./medicinemate/lib/screens/dashboard_screen.dart#L114)) |
| Family Group Dashboard | Dashboard/Caregiver Management | Hard-coded family data | Opens static member detail. | UI only ([family_group_dashboard_screen.dart](./medicinemate/lib/screens/family_group_dashboard_screen.dart#L24)) |
| Family Member Detail | Family Group Dashboard | Hard-coded schedule/adherence | Send reminder and Call are empty callbacks. | UI only ([family_member_detail_screen.dart](./medicinemate/lib/screens/family_member_detail_screen.dart#L26)) |
| Health Report Export | Analytics/History | Hard-coded report | Generate only shows “Report generated”; Email/WhatsApp/Other do nothing. | UI only ([health_report_export_screen.dart](./medicinemate/lib/screens/health_report_export_screen.dart#L64)) |
| History | Dashboard | Hard-coded entries | Export route works; filter chips do nothing. | UI only ([history_screen.dart](./medicinemate/lib/screens/history_screen.dart#L30)) |
| Home (“Today's Medication”) | Dashboard “See all” | Four hard-coded medicines | Cards open static Medicine Detail; Add opens real add form; notification icon does nothing. | UI/demo ([home_screen.dart](./medicinemate/lib/screens/home_screen.dart#L10)) |
| Interaction Checker | Add Medicine | Fixed medicine names/results | Selection changes local state; Check reveals fixed results independent of selected medicines. | UI only ([interaction_checker_screen.dart](./medicinemate/lib/screens/interaction_checker_screen.dart#L18)) |
| Inventory | MainNavigation Inventory tab | MedicineProvider/Firestore | Search, stock summaries and refill work; refill history opens static screen. | Partial/working core data ([inventory_screen.dart](./medicinemate/lib/screens/inventory_screen.dart#L100)) |
| Invite Caregiver | Caregiver Management | Local form state | Relation/switch controls change locally; Send invitation is empty. | UI only ([invite_caregiver_screen.dart](./medicinemate/lib/screens/invite_caregiver_screen.dart#L25)) |
| Login | Onboarding | Firebase Auth and profile provider | Login works through AuthProvider. Google is disabled; forgot password absent. | Partial ([login_screen.dart](./medicinemate/lib/screens/login_screen.dart#L27)) |
| Main Navigation | Login/Registration success | IndexedStack of four screens | Tabs switch locally. | Working shell; Home, Calendar, Inventory, Profile ([main_navigation.dart](./medicinemate/lib/screens/main_navigation.dart#L18)) |
| Medicine Detail | Home card | Hard-coded Panadol details | Taken/Snooze callbacks are empty; values do not correspond to tapped medicine. | UI only ([medicine_detail_screen.dart](./medicinemate/lib/screens/medicine_detail_screen.dart#L44)) |
| Notifications | Profile | Hard-coded notifications | Mark all read, Taken and Snooze callbacks are empty. | UI only ([notifications_screen.dart](./medicinemate/lib/screens/notifications_screen.dart#L12)) |
| Onboarding | Splash | Three hard-coded slides | Next/Skip routes to Login. | Working navigation, informational UI ([onboarding_screen.dart](./medicinemate/lib/screens/onboarding_screen.dart#L17)) |
| Prescription Detail | Prescription Vault | Hard-coded details | Share/Delete are empty callbacks. | UI only ([prescription_detail_screen.dart](./medicinemate/lib/screens/prescription_detail_screen.dart#L13)) |
| Prescription Vault | Profile | Four hard-coded prescriptions | Opens detail; Add opens scanner in prescription mode; search is empty. | UI only ([prescription_vault_screen.dart](./medicinemate/lib/screens/prescription_vault_screen.dart#L12)) |
| Profile | MainNavigation Profile tab | Auth profile name/email; static stats | Links to screens and logout; Edit Profile/Personal Information do not edit. | Partial ([profile_screen.dart](./medicinemate/lib/screens/profile_screen.dart#L37)) |
| Refill History | Inventory | Hard-coded refill list | No provider/repository read. | UI only ([refill_history_screen.dart](./medicinemate/lib/screens/refill_history_screen.dart#L10)) |
| Registration | Login | Firebase Auth + Firestore profile | Registration calls AuthProvider; Terms acceptance is not stored. | Partial; account can remain if profile write fails ([registration_screen.dart](./medicinemate/lib/screens/registration_screen.dart#L49)) |
| Scan Result | Scanner | Hard-coded editable-looking values | “Save” shows success and navigates away; does not save medicine/prescription. | UI only/false success ([scan_result_screen.dart](./medicinemate/lib/screens/scan_result_screen.dart#L28)) |
| Scanner | Dashboard, Add Medicine, Prescription Vault | No camera/OCR/barcode backend found | Mode changes locally; shutter opens static result; flash/gallery/type controls do nothing. | UI only ([scanner_screen.dart](./medicinemate/lib/screens/scanner_screen.dart#L20)) |
| Settings | Profile | Local widget state/global in-memory theme; Firebase Messaging for push toggle | Theme changes current session; language/reminder/biometric toggles do not persist/affect app behavior. | Partial ([settings_screen.dart](./medicinemate/lib/screens/settings_screen.dart#L15)) |
| SOS | Dashboard | Hard-coded contact/critical-medication data | Confirmation opens “Alert sent”; no message/location/contact operation. | UI only ([sos_screen.dart](./medicinemate/lib/screens/sos_screen.dart#L20)) |
| SOS Sent | SOS | Hard-coded confirmation | Back to home clears stack; Call is empty; no alert was sent. | UI only ([sos_sent_screen.dart](./medicinemate/lib/screens/sos_sent_screen.dart#L20)) |
| Splash | App root | Static assets/animation | Timer replaces it with Onboarding. | Working animation/navigation ([splash_screen.dart](./medicinemate/lib/screens/splash_screen.dart#L47)) |
| Streaks & Badges | Dashboard/Profile | Hard-coded streak/badges/leaderboard | Badge dialog and leaderboard switch work locally only. | UI only ([streaks_badges_screen.dart](./medicinemate/lib/screens/streaks_badges_screen.dart#L67)) |

### 14. Navigation map and back behavior

All navigation found is imperative `Navigator` plus `MaterialPageRoute`/`PageRouteBuilder`; no named route table was found. Main flow: `Splash → Onboarding → Login → MainNavigation`; Login → Registration; successful registration clears stack to MainNavigation; logout clears stack to Login. MainNavigation uses an `IndexedStack` with Home/Dashboard, Calendar, Inventory and Profile tabs ([main_navigation.dart](./medicinemate/lib/screens/main_navigation.dart#L18)).

Other routes: Dashboard → Streaks, Home (“See all”), SOS, History, Analytics, Add Medicine, Scanner, Appointments, AI Assistant, Family Group; Home → Medicine Detail/Add Medicine; Inventory → Refill History/Add Medicine; Appointments → Add Appointment; Add Medicine → Scanner/Interaction Checker; Interaction Checker → AI; Profile → Caregivers, Prescription Vault, Notifications, Streaks, Settings, AI; Caregivers → Family Group/Invite; Family Group → Family Member Detail; Analytics/History → Health Report; Prescription Vault → Prescription Detail/Scanner; Scanner → Scan Result; SOS → SOS Sent. Evidence for the route calls is grouped in [dashboard_screen.dart](./medicinemate/lib/screens/dashboard_screen.dart#L32), [profile_screen.dart](./medicinemate/lib/screens/profile_screen.dart#L109), [caregiver_management_screen.dart](./medicinemate/lib/screens/caregiver_management_screen.dart#L69), [prescription_vault_screen.dart](./medicinemate/lib/screens/prescription_vault_screen.dart#L39), [scanner_screen.dart](./medicinemate/lib/screens/scanner_screen.dart#L20), [sos_screen.dart](./medicinemate/lib/screens/sos_screen.dart#L28).

No unreachable screen class was identified in the screen list/route scan. Login and Registration success replace/clear prior routes; logout clears to Login. Add forms pop after success. No path was found that returns from a successful login to Splash.

### 15. Hard-coded data still shown

- Dashboard: static Vitamin D “next dose”, summary `2/4`, `1:00 PM`, low stock `1`, and 5-day streak even while its greeting/count use providers ([dashboard_screen.dart](./medicinemate/lib/screens/dashboard_screen.dart#L23), [dashboard_screen.dart](./medicinemate/lib/screens/dashboard_screen.dart#L178)).
- Home: Panadol, Insulin, Vitamin D and Metformin data; “Good Morning, Abu Talha”; four scheduled medicines; 5-day streak ([home_screen.dart](./medicinemate/lib/screens/home_screen.dart#L10), [home_screen.dart](./medicinemate/lib/screens/home_screen.dart#L49)).
- Medicine Detail: Panadol 500 mg, twice daily, 8:00 AM, stock 12 and static dosage warning ([medicine_detail_screen.dart](./medicinemate/lib/screens/medicine_detail_screen.dart#L44)).
- Calendar: November 2026, fixed date 10 as today, fixed missed dates 6/18, and three static medicines/statuses ([calendar_screen.dart](./medicinemate/lib/screens/calendar_screen.dart#L24), [calendar_screen.dart](./medicinemate/lib/screens/calendar_screen.dart#L122)).
- Analytics/History: fixed 92%, chart ratios, 54 taken/4 missed/2 skipped and four dated history rows ([analytics_screen.dart](./medicinemate/lib/screens/analytics_screen.dart#L75), [history_screen.dart](./medicinemate/lib/screens/history_screen.dart#L30)).
- Profile/Streaks: 4 medicines, 5-day streak, 92% adherence, 320 points, badge unlocks and leaderboard including “Abu Talha” ([profile_screen.dart](./medicinemate/lib/screens/profile_screen.dart#L69), [streaks_badges_screen.dart](./medicinemate/lib/screens/streaks_badges_screen.dart#L67), [streaks_badges_screen.dart](./medicinemate/lib/screens/streaks_badges_screen.dart#L220)).
- Refill History/Notifications: fixed dates, pharmacies, low-stock and dose messages ([refill_history_screen.dart](./medicinemate/lib/screens/refill_history_screen.dart#L15), [notifications_screen.dart](./medicinemate/lib/screens/notifications_screen.dart#L14)).
- Caregiver, Family and SOS: fixed Mother/Father/Hamza/Ayesha/Ahmed/Sara and phone numbers/statuses; SOS “sent” content is not backed by a send operation ([caregiver_management_screen.dart](./medicinemate/lib/screens/caregiver_management_screen.dart#L91), [family_group_dashboard_screen.dart](./medicinemate/lib/screens/family_group_dashboard_screen.dart#L35), [sos_screen.dart](./medicinemate/lib/screens/sos_screen.dart#L116), [sos_sent_screen.dart](./medicinemate/lib/screens/sos_sent_screen.dart#L30)).
- Prescription/Health Report: fixed doctors, dates, medicines and adherence percentages ([prescription_vault_screen.dart](./medicinemate/lib/screens/prescription_vault_screen.dart#L12), [health_report_export_screen.dart](./medicinemate/lib/screens/health_report_export_screen.dart#L128)).
- AI/Interaction/Scan Result: initial chat and canned answers, a fixed list and fixed interaction claims, and fixed Panadol/doctor scan fields ([ai_assistant_screen.dart](./medicinemate/lib/screens/ai_assistant_screen.dart#L15), [interaction_checker_screen.dart](./medicinemate/lib/screens/interaction_checker_screen.dart#L20), [scan_result_screen.dart](./medicinemate/lib/screens/scan_result_screen.dart#L28)).

### 16. Forms: validation and persistence

- **Login:** email/password `TextField`s; no widget Form validators. Provider rejects invalid email and password shorter than six. Forgot password absent; Google button disabled ([login_screen.dart](./medicinemate/lib/screens/login_screen.dart#L70), [auth_provider.dart](./medicinemate/lib/providers/auth_provider.dart#L37)).
- **Registration:** name non-empty; email regex; phone must have 10–13 digits after stripping non-digits; password at least six; confirmation must match; Terms checkbox required. Saves name/email/normalized phone to `users/{uid}` and password only to Firebase Auth. Terms acceptance is not saved ([registration_screen.dart](./medicinemate/lib/screens/registration_screen.dart#L87), [registration_screen.dart](./medicinemate/lib/screens/registration_screen.dart#L147), [auth_provider.dart](./medicinemate/lib/providers/auth_provider.dart#L96)).
- **Add Medicine:** name, dosage, stock, frequency, time are required; stock must parse to an integer ≥ 0. Food instruction has no validator. Frequency/time are not parsed or validated as a schedule. Saves the corresponding Medicine fields; no doseTimes/startDate are collected ([add_medicine_screen.dart](./medicinemate/lib/screens/add_medicine_screen.dart#L117)).
- **Add Appointment:** doctor/reason required; date/time required and must be future; location/notes optional. Reminder switches affect only local notification scheduling and are not fields in Appointment ([add_appointment_screen.dart](./medicinemate/lib/screens/add_appointment_screen.dart#L36), [add_appointment_screen.dart](./medicinemate/lib/screens/add_appointment_screen.dart#L77)).
- **Add prescription:** no working upload form/file picker. “Add Prescription” opens Scanner; Scan Result fields are pre-filled `TextFormField`s without a form key/validators and do not save ([prescription_vault_screen.dart](./medicinemate/lib/screens/prescription_vault_screen.dart#L51), [scan_result_screen.dart](./medicinemate/lib/screens/scan_result_screen.dart#L112)).
- **Invite caregiver:** Name and Email or phone are plain `TextField`s, no validators/controllers or persistence; relation and four access switches are local; Send invitation callback is empty ([invite_caregiver_screen.dart](./medicinemate/lib/screens/invite_caregiver_screen.dart#L25), [invite_caregiver_screen.dart](./medicinemate/lib/screens/invite_caregiver_screen.dart#L93)).

## Part 6 of 8 — Notifications, Messaging, Storage and Other Features

### 17. Local notifications

`main()` calls `NotificationService.init()`. It initializes timezone data/local timezone, the local notification plugin, then creates dose, appointment, refill and critical channels. Initialization errors are caught and logged with `debugPrint`; the exception does not stop app startup ([notification_service.dart](./medicinemate/lib/services/notification_service.dart#L29)).

`requestPermissions()` can request Android notifications, exact alarms and iOS alert/badge/sound permissions, but no call to this local-notification permission method was found. Android manifest includes notification/exact-alarm permissions. The settings push toggle requests **Firebase Messaging** permission, not `NotificationService.requestPermissions()` ([notification_service.dart](./medicinemate/lib/services/notification_service.dart#L62), [settings_screen.dart](./medicinemate/lib/screens/settings_screen.dart#L60)).

`scheduleMedicine()` schedules one exact daily notification per `doseTimes` entry; if `doseTimes` is empty it schedules none. `_nextTime` rolls a time that is not after now to tomorrow. It chooses the critical channel when `medicine.isCritical`. No screen/provider calls `scheduleMedicine` or `cancelMedicine`; editing/deleting/taking/skipping a medicine does not cancel/reschedule reminders ([notification_service.dart](./medicinemate/lib/services/notification_service.dart#L93), [notification_service.dart](./medicinemate/lib/services/notification_service.dart#L266)).

Add Appointment awaits `scheduleAppointment`, which schedules 24-hour and/or 2-hour reminders only if the computed reminder time is still future. It uses stable appointment/reminder IDs. No update/delete UI caller cancels or reschedules them. The service catches scheduling errors and only logs them, so the form can proceed/close without the user being told that a reminder failed ([notification_service.dart](./medicinemate/lib/services/notification_service.dart#L132), [add_appointment_screen.dart](./medicinemate/lib/screens/add_appointment_screen.dart#L97)).

`scheduleSnooze` exists but has no caller. DoseProvider snooze uses its own fixed 10 minutes and does not invoke it. There is no low-stock scheduling method/caller. Critical channel is selected for critical medicine reminders; no automatic missed-critical-dose alert is implemented. Notification taps only log payload; no actions/deep links are handled ([notification_service.dart](./medicinemate/lib/services/notification_service.dart#L181), [notification_service.dart](./medicinemate/lib/services/notification_service.dart#L347)). Android declares the boot receiver but disables it, so reboot rescheduling is not enabled ([AndroidManifest.xml](./medicinemate/android/app/src/main/AndroidManifest.xml#L40)).

### 18. Firebase Messaging

The background entry point only initializes Firebase; it does not inspect or display the incoming message itself. Foreground `onMessage` passes notification messages to `showRemoteMessage`; `onMessageOpenedApp` only logs message id. No cold-start `getInitialMessage` handler was found ([firebase_messaging_service.dart](./medicinemate/lib/services/firebase_messaging_service.dart#L12), [firebase_messaging_service.dart](./medicinemate/lib/services/firebase_messaging_service.dart#L30)).

Settings calls `requestPermissionAndRegister`; web requires a compile-time `FIREBASE_VAPID_KEY` and uses `firebase-messaging-sw.js`. The returned installation ID is saved to `users/{uid}/devices/{installationId}` with `updatedAt` server timestamp. Disable unregisters and deletes that device doc for the current uid ([firebase_messaging_service.dart](./medicinemate/lib/services/firebase_messaging_service.dart#L66), [firebase_messaging_service.dart](./medicinemate/lib/services/firebase_messaging_service.dart#L94), [firebase_messaging_service.dart](./medicinemate/lib/services/firebase_messaging_service.dart#L116)).

Logout does not call Messaging `disable()`. No message-sending code, Cloud Function, `functions/` directory or `firebase-functions` configuration was found; `firebase.json` has no functions section. Sending push messages therefore requires a backend that is not present in this repository.

### 19. Cloud Storage prescriptions

`PrescriptionStorageService.upload()` validates a filename (letters/digits/dot/underscore/hyphen), non-empty data smaller than 10 MiB, requires an Auth uid, uploads to `users/{uid}/prescriptions/{fileName}`, and returns `reference.fullPath`, not a download URL. `download()` returns bytes; `delete()` deletes the path. No call site for this service was found in `lib/`; the vault/scanner screens are not wired to it ([prescription_storage_service.dart](./medicinemate/lib/services/prescription_storage_service.dart#L16)).

There is no code that detects Firebase billing plan. If Storage returns a Firebase exception (including a plan/permission error), this service does not catch or translate it; the exception propagates. The repository alone cannot prove which status code a particular Firebase project will return. Storage rules enforce owner and size/contentType checks, but the client provides `contentType` metadata ([storage.rules](./medicinemate/storage.rules#L8)).

### 20. Scanner, AI, interaction, SOS, report, caregiver and family features

- Scanner has no camera/OCR/barcode package or capture call: shutter opens a static result; flashlight/gallery/type controls are empty. “Save medicine/prescription” displays a success SnackBar and clears routes without writing data ([scanner_screen.dart](./medicinemate/lib/screens/scanner_screen.dart#L20), [scan_result_screen.dart](./medicinemate/lib/screens/scan_result_screen.dart#L85)).
- AI Assistant has canned starter messages and appends the same demo answer for every user prompt; no model/API/network call exists ([ai_assistant_screen.dart](./medicinemate/lib/screens/ai_assistant_screen.dart#L43)).
- Interaction Checker displays fixed medicine names and two fixed results; selected medicines do not determine the results ([interaction_checker_screen.dart](./medicinemate/lib/screens/interaction_checker_screen.dart#L20)).
- SOS only shows a confirmation dialog and static “Alert sent” route; it does not contact a caregiver, call, or share location ([sos_screen.dart](./medicinemate/lib/screens/sos_screen.dart#L20)).
- Health Report is a fixed preview; Generate PDF only displays a SnackBar; sharing buttons do nothing ([health_report_export_screen.dart](./medicinemate/lib/screens/health_report_export_screen.dart#L64)).
- Caregiver/family screens use hard-coded data and local toggles; no caregiver repository, Firestore writes or invitation send operation was found ([caregiver_management_screen.dart](./medicinemate/lib/screens/caregiver_management_screen.dart#L91), [invite_caregiver_screen.dart](./medicinemate/lib/screens/invite_caregiver_screen.dart#L93)).

## Part 7 of 8 — Settings, Theme and Quality

### 21. Settings persistence and behavior

Theme mode and seed color are `ValueNotifier`s in memory, initialized to light mode and teal seed. Settings changes rebuild app themes through `ValueListenableBuilder`; no persistence layer is used, so selections reset on process restart ([theme_controller.dart](./medicinemate/lib/theme/theme_controller.dart#L3), [main.dart](./medicinemate/lib/main.dart#L71)).

Language, dose reminders, refill alerts, appointment reminders and biometric login are local `SettingsScreen` fields. They are not saved and do not change app localization, biometric authentication or reminder scheduling. There is no snooze-length setting; DoseProvider hard-codes 10 minutes ([settings_screen.dart](./medicinemate/lib/screens/settings_screen.dart#L15), [settings_screen.dart](./medicinemate/lib/screens/settings_screen.dart#L207), [dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L113)). Firebase push registration is the exception: its switch calls Firebase Messaging register/unregister.

No debug-only “Check Firebase” settings section or `kDebugMode` guard was found.

### 22. Requested checks and searches

Commands were run from `D:\Mobile App\medicinemate`.

**`flutter analyze` — full output**
```text
Analyzing medicinemate...
No issues found! (ran in 83.4s)
```

**`flutter test` — full output**
```text
00:00 +0: loading D:/Mobile App/medicinemate/test/widget_test.dart
00:00 +0: shows the MedicineMate splash screen
00:00 +1: All tests passed!
```

**Search/review results**
- `TODO`/`FIXME` in `lib/`: none found. Android Gradle has template TODO comments, outside the requested `lib/` search ([build.gradle.kts](./medicinemate/android/app/build.gradle.kts#L22)).
- Unused imports: none reported by `flutter analyze`.
- Unused files: no automated unused-file analyzer was run. `InMemoryRepository` is unused by app wiring; `PrescriptionStorageService` has no caller; the SettingsProvider is declared but SettingsScreen accesses global notifiers directly. These are unused paths, not proven dead code.
- Duplicate widgets: no duplicate-class issue reported by analyzer; no semantic duplicate-widget tool was run.
- `print`/`debugPrint`: no plain `print()` found. Firebase Messaging logs at [firebase_messaging_service.dart](./medicinemate/lib/services/firebase_messaging_service.dart#L37), [firebase_messaging_service.dart](./medicinemate/lib/services/firebase_messaging_service.dart#L42), [firebase_messaging_service.dart](./medicinemate/lib/services/firebase_messaging_service.dart#L54), [firebase_messaging_service.dart](./medicinemate/lib/services/firebase_messaging_service.dart#L111). Local notification failures are logged at [notification_service.dart](./medicinemate/lib/services/notification_service.dart#L56), [notification_service.dart](./medicinemate/lib/services/notification_service.dart#L86), [notification_service.dart](./medicinemate/lib/services/notification_service.dart#L115), [notification_service.dart](./medicinemate/lib/services/notification_service.dart#L165), [notification_service.dart](./medicinemate/lib/services/notification_service.dart#L200), and corresponding cancellation/test handlers at lines 126, 175, 209, 224, 348. No Firestore/repository debug log was found.
- Catch blocks in `lib/`: Auth login/register/profile (`auth_provider.dart` lines 58, 61, 110, 113, 158); provider loads (`medicine_provider.dart` 41, `appointment_provider.dart` 35, `dose_provider.dart` 42); Add Medicine (55), Add Appointment (104), Inventory (56), Settings (81, 88, 93); NotificationService catches init/permission/scheduling/cancel/test errors at lines 56, 86, 115, 126, 165, 175, 200, 209, 224; Messaging catches registration/write errors at lines 53, 60 and 111. Repository write methods have no catch. Several notification/Messaging failures are debug-log-only and not surfaced to users.
- Hard-coded colors occur across many screens/widgets (including splash, scanner, SOS, status colors and custom robot illustration), e.g. [splash_screen.dart](./medicinemate/lib/screens/splash_screen.dart#L113), [scanner_screen.dart](./medicinemate/lib/screens/scanner_screen.dart#L31), [sos_screen.dart](./medicinemate/lib/screens/sos_screen.dart#L27), [round_bot_fab.dart](./medicinemate/lib/widgets/round_bot_fab.dart#L25). Several are intentional semantic/illustration colors, not all dark-mode defects; fixed white/black surfaces are the main contrast risk.
- No `setState`/BuildContext-after-await defect was found in inspected screen paths: async screen methods check `mounted` before UI use (e.g. [add_appointment_screen.dart](./medicinemate/lib/screens/add_appointment_screen.dart#L103), [add_medicine_screen.dart](./medicinemate/lib/screens/add_medicine_screen.dart#L54), [settings_screen.dart](./medicinemate/lib/screens/settings_screen.dart#L80), [profile_screen.dart](./medicinemate/lib/screens/profile_screen.dart#L17)).
- Text controllers in Login, Registration, Add Medicine, Add Appointment and AI Assistant are disposed. Inventory’s temporary refill controller is disposed after its dialog; Splash cancels timer/disposes controllers; Onboarding, BouncingDots and RoundBotFab dispose their controllers ([login_screen.dart](./medicinemate/lib/screens/login_screen.dart#L20), [registration_screen.dart](./medicinemate/lib/screens/registration_screen.dart#L27), [add_medicine_screen.dart](./medicinemate/lib/screens/add_medicine_screen.dart#L27), [add_appointment_screen.dart](./medicinemate/lib/screens/add_appointment_screen.dart#L27), [ai_assistant_screen.dart](./medicinemate/lib/screens/ai_assistant_screen.dart#L36), [round_bot_fab.dart](./medicinemate/lib/widgets/round_bot_fab.dart#L48)).

### 23. Tests and coverage

`test/widget_test.dart` pumps `SplashScreen`, checks “MedicineMate”, advances 2.5 seconds, checks “Never miss a dose”, then advances another three seconds ([widget_test.dart](./medicinemate/test/widget_test.dart#L6)). It does not test Firebase initialization, auth/profile, Firestore paths/rules, repository writes, providers, dose calculations/actions, notification permissions/scheduling, Storage, navigation after auth, forms, or any of the UI-only screens.

## Part 8 of 8 — Problems Found and Summary

### 24A. Logical problems

| ID | Evidence | What is wrong | Severity | Recommended fix (not applied) |
|---|---|---|---|---|
| L1 | [auth_provider.dart](./medicinemate/lib/providers/auth_provider.dart#L158) | Profile read/write failure creates a fake in-memory profile and sets `isLoggedIn=true`; login then returns success because the helper swallowed the Firebase exception. | High | Keep Firebase Auth identity distinct from profile-loaded state; expose profile error and do not report profile success. Retry/create profile explicitly. |
| L2 | [auth_provider.dart](./medicinemate/lib/providers/auth_provider.dart#L90) | Auth account is created before Firestore profile write; failure returns false but does not delete/sign out the account. Retrying the same email can produce email-already-in-use. | High | Roll back the just-created Auth account on profile failure, or ensure/recover the profile on next sign-in with a clear recovery state. |
| L3 | [main.dart](./medicinemate/lib/main.dart#L83) | Every cold start begins Splash → Onboarding → Login even if Firebase restores a signed-in user; no root auth gate. | Medium | Route based on auth state/profile completion, with loading state and signed-in path. |
| L4 | [dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L98) | No screen invokes dose generation or Taken/Missed/Skipped/Snooze methods; UI actions are empty. Consequently no dose logs are generated and stock is not reduced by the user-facing Taken action. | High | Wire real scheduled dose ids to provider actions and generate/reconcile doses at appropriate lifecycle times. |
| L5 | [dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L56) | Generation uses doseTimes or one legacy time every day, ignoring medicine frequency and startDate. | High | Model recurrence explicitly and generate only valid doses for the date/rule. |
| L6 | [dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L87) | Missed marking only runs inside `generateTodayDoses`; no caller invokes generation. | High | Run a tested reconciliation mechanism and define exact missed-time policy. |
| L7 | [dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L101) | Taken log and stock decrement are separate operations; zero stock still permits Taken status, and repeated/concurrent calls can cause inconsistent stock/log state. | High | Use an idempotent transaction/batch or server-side operation; guard stock and duplicate actions atomically. |
| L8 | [medicine_provider.dart](./medicinemate/lib/providers/medicine_provider.dart#L78) | Refill writes updated medicine first and refill history second; second failure leaves stock updated without history. | Medium | Commit both writes atomically or expose/repair partial failure. |
| L9 | [dose_provider.dart](./medicinemate/lib/providers/dose_provider.dart#L113) | Snooze hard-codes 10 minutes, does not schedule a notification, and snoozed status is excluded from next-upcoming query. | Medium | Use persisted setting, schedule reminder, and include snoozed entries in upcoming-dose flow. |
| L10 | [dashboard_screen.dart](./medicinemate/lib/screens/dashboard_screen.dart#L23) | Dashboard's next dose, summary and streak are fixed values; Home and Medicine Detail show separate fixed data. | High | Build dashboard/detail from providers and show genuine empty/loading/error states. |
| L11 | [inventory_screen.dart](./medicinemate/lib/screens/inventory_screen.dart#L149) | UI field named `daysLeft` displays “N of M units”, not days of supply. | Medium | Rename it to stock units, or calculate days using actual daily dosage/frequency. |
| L12 | [notification_service.dart](./medicinemate/lib/services/notification_service.dart#L347) | Notification taps only log payload; no action/deep link. Service catches scheduling errors and only logs them, so callers may present success despite failed reminders. | Medium | Handle tap/action payloads and return/report scheduling failures to UI. |
| L13 | [settings_screen.dart](./medicinemate/lib/screens/settings_screen.dart#L15) | Reminder, language and biometric toggles are local UI state and reset; they do not control behavior. | Medium | Persist settings and connect each enabled control to real functionality or label it unavailable. |
| L14 | [scan_result_screen.dart](./medicinemate/lib/screens/scan_result_screen.dart#L85) | Scan Result reports “Medicine saved” and leaves the screen without calling repository or Storage. | High | Save validated scan fields through the actual provider, or do not show success. |
| L15 | [sos_screen.dart](./medicinemate/lib/screens/sos_screen.dart#L28) | SOS confirmation navigates to “Alert sent” without sending anything; location/contact switches are not used. | High | Integrate a real backend/contact workflow and show success only after confirmed delivery. |
| L16 | [health_report_export_screen.dart](./medicinemate/lib/screens/health_report_export_screen.dart#L64) | Generate PDF only shows a SnackBar; sharing actions are no-ops and preview is static. | Medium | Generate from actual provider data and use a real export/share implementation. |
| L17 | [prescription_storage_service.dart](./medicinemate/lib/services/prescription_storage_service.dart#L16) | Storage service is not called by screens; `upload` returns a Storage path rather than download URL/metadata. | Medium | Wire a real picker/upload/vault flow and persist stable metadata/path; request URL only if the UI needs it. |
| L18 | [medicine_provider.dart](./medicinemate/lib/providers/medicine_provider.dart#L41) | Failed reload retains old provider data; after account change a failed new-user load can leave previous-user items visible. | High | Clear sensitive lists immediately on uid change and scope state to the uid; display load errors distinctly. |
| L19 | [add_medicine_screen.dart](./medicinemate/lib/screens/add_medicine_screen.dart#L55) | Add Medicine/Add Appointment catch only `FirebaseException`; repository can throw `StateError` when unauthenticated, which is not presented as a friendly error. | Medium | Catch expected non-Firebase failures too and show a useful error while preserving the original cause in logs. |
| L20 | [appointment_provider.dart](./medicinemate/lib/providers/appointment_provider.dart#L21) | Upcoming/past derives from client local `DateTime.now()` and ISO strings do not store an explicit timezone. Cross-timezone semantics are not defined. | Medium | Define whether appointments represent local wall time or absolute instants and serialize consistently. |

### 24B. Physical/technical problems and risks

| ID | Evidence | What is wrong/risk | Severity | Recommended fix (not applied) |
|---|---|---|---|---|
| P1 | [firebase_options.dart](./medicinemate/lib/firebase_options.dart#L31) | Linux runner exists in the project, but Firebase options explicitly throw UnsupportedError on Linux. | Medium | Configure/register Linux Firebase support or explicitly remove/disable Linux target. |
| P2 | [build.gradle.kts](./medicinemate/android/app/build.gradle.kts#L36) | Release build is signed with debug signing configuration. | High for production | Configure a protected release keystore/signing setup before publishing. |
| P3 | [AndroidManifest.xml](./medicinemate/android/app/src/main/AndroidManifest.xml#L40) | Scheduled-notification boot receiver is explicitly disabled, so reboot recovery is not active. | Medium | Enable/configure reboot receiver and verify required plugin manifest/setup. |
| P4 | [AndroidManifest.xml](./medicinemate/android/app/src/main/AndroidManifest.xml#L1) | Main manifest lists notification permissions but not INTERNET. Whether merged dependency/debug manifests provide it for release was not established by this source inspection. | Medium, verify | Inspect the **merged release manifest** and ensure INTERNET permission is present in the shipped variant. |
| P5 | [firestore.rules](./medicinemate/firestore.rules#L5) | Recursive rule allows any document/field under the authenticated user's own user tree; it is owner-only but does not validate document schemas or individual subcollections. | Low/Medium | Keep owner isolation; add validation/collection-specific constraints if clients should not write arbitrary user-owned paths. |
| P6 | [firebase-messaging-sw.js](./medicinemate/web/firebase-messaging-sw.js#L8) | Web service worker initializes Firebase and calls `firebase.messaging()` but defines no background message handler. | Medium | Add/verify web background notification handling and deployment of the service worker. |
| P7 | [firebase_messaging_service.dart](./medicinemate/lib/services/firebase_messaging_service.dart#L139) | Firebase Messaging reports support only for web, Android, iOS and macOS; Windows/Linux are unsupported by this wrapper. | Low/Medium | Gate UI by platform and document supported targets. |
| P8 | [build.gradle.kts](./medicinemate/android/app/build.gradle.kts#L11) | Package/application id remains `com.example.medicine_mate`; it matches the current google-services package, so it is internally consistent but is a template identity for a release product. | Low | Choose a permanent unique application id and register matching Firebase app before release. |
| P9 | [prescription_storage_service.dart](./medicinemate/lib/services/prescription_storage_service.dart#L34) | Storage client accepts supplied MIME metadata and has no exception translation; no special billing-plan handling. | Medium | Validate actual file type/size as appropriate, show Storage errors, and verify project billing/service availability. |
| P10 | [auth_provider.dart](./medicinemate/lib/providers/auth_provider.dart#L158) | The profile-failure fallback is a success-shaped state and can conceal Firestore permission/configuration problems from the user. | High | Separate Auth identity from profile-loaded state and surface Firestore failures. |

The Firebase API keys in client configuration are Firebase client identifiers, not service-account credentials. No service-account private key or server credential was found in the inspected repository files. A client key alone is not a substitute for Firebase Security Rules.

### 25. One-page summary and top fixes

**What works end to end in the current code:** Firebase is initialized before `runApp`; Firebase Auth email/password login and account creation are called; successful profile creation writes `users/{uid}`; MedicineRepository in the running app is Firestore-backed; Add Medicine awaits its repository/provider write; Inventory reads medicines and its refill action updates medicine stock and writes a refill record; Appointments reads/writes Firestore and attempts local reminders; logout calls Firebase sign-out. Android Google Services package configuration matches the app id. The current Firestore rules are owner-scoped.

**What is only visual/demo or incomplete:** dose generation/actions are not called from UI; Home, Calendar, History, Analytics, Refill History, notifications, prescriptions, caregiver/family, scanner, interaction checker, SOS and health report largely use hard-coded data/no-op controls. Settings except theme and Firebase push registration are local only. Cloud Storage service is not used by the prescription screens. There is no push-message sender/backend.

**Top 10 fixes to prioritize**
1. Remove the fake-profile success fallback; represent profile-load failure honestly and recover missing profiles.
2. Roll back or recover Auth accounts when registration's Firestore write fails.
3. Add a signed-in route gate for cold starts and clear provider data immediately on uid changes.
4. Wire dose generation and Taken/Skip/Snooze actions into real medicine/dose data.
5. Implement recurrence from frequency/startDate and verify missed-dose timing.
6. Make dose status and stock changes atomic/idempotent; prevent taking a dose at zero stock.
7. Connect local notification permissions, medicine scheduling/cancellation, snooze scheduling, tap behavior and reboot recovery; report failures to users.
8. Replace static dashboard/detail/history/calendar/analytics values with provider data.
9. Connect prescription picking/upload/vault to Storage and Firestore metadata; show actual upload errors.
10. Persist settings and either implement or clearly disable UI-only scanner, AI, interaction, SOS, caregiver and report features.

**Most likely reason the UI can look successful while data is missing:** login profile loading can fail and still create an in-memory fallback profile with `isLoggedIn=true`; registration can leave an Auth-only account after the profile write fails. Medicine saves themselves do not update a local list before the Firestore write: `MedicineProvider.addMedicine` awaits the repository then reloads, and Add Medicine awaits that provider call. Therefore a medicine write failure should not silently look like a successful Firestore save; however the screen catches only FirebaseException, so non-Firebase failures can escape.
