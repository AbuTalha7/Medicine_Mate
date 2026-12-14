import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:provider/provider.dart';

import 'firebase_options.dart';
import 'providers/appointment_provider.dart';
import 'providers/auth_provider.dart';
import 'providers/dose_provider.dart';
import 'providers/medicine_provider.dart';
import 'providers/prescription_provider.dart';
import 'providers/settings_provider.dart';
import 'repositories/firestore_medicine_repository.dart';
import 'repositories/medicine_repository.dart';
import 'services/firebase_messaging_service.dart';
import 'services/notification_service.dart';
import 'services/preferences_service.dart';
import 'screens/medicine_detail_screen.dart';
import 'screens/splash_screen.dart';
import 'theme/app_theme.dart';
import 'theme/theme_controller.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = PreferencesService();
  themeModeNotifier.value = await preferences.loadThemeMode();
  themeSeedColorNotifier.value = await preferences.loadSeedColor();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  NotificationService.instance.setDoseNotificationHandler(
    _openMedicineFromNotification,
  );
  await FirebaseMessagingService.instance.initialize();
  await NotificationService.instance.init();
  runApp(const MedicineMateApp());
}

final MedicineRepository appRepository = FirestoreMedicineRepository();

Future<void> _openMedicineFromNotification(
  String userId,
  String medicineId,
) async {
  final navigator = appNavigatorKey.currentState;
  final context = appNavigatorKey.currentContext;
  if (navigator == null || context == null) {
    NotificationService.instance.rememberPendingMedicineId(userId, medicineId);
    return;
  }

  final auth = context.read<AuthProvider>();
  if (auth.currentUserId != userId) {
    return;
  }

  final medicineProvider = context.read<MedicineProvider>();
  await medicineProvider.load();
  if (auth.currentUserId != userId) return;
  final medicine = medicineProvider.findById(medicineId);
  final currentNavigator = appNavigatorKey.currentState;
  if (medicine == null || currentNavigator == null) return;
  currentNavigator.push<void>(
    MaterialPageRoute<void>(
      builder: (_) => MedicineDetailScreen(medicine: medicine),
    ),
  );
}

class MedicineMateApp extends StatelessWidget {
  const MedicineMateApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProxyProvider<AuthProvider, MedicineProvider>(
          create: (_) => MedicineProvider(appRepository),
          update: (_, auth, provider) {
            final medicineProvider =
                provider ?? MedicineProvider(appRepository);
            medicineProvider.reloadForUser(auth.currentUserId);
            return medicineProvider;
          },
        ),
        ChangeNotifierProxyProvider<AuthProvider, AppointmentProvider>(
          create: (_) => AppointmentProvider(appRepository),
          update: (_, auth, provider) {
            final appointmentProvider =
                provider ?? AppointmentProvider(appRepository);
            appointmentProvider.reloadForUser(auth.currentUserId);
            return appointmentProvider;
          },
        ),
        ChangeNotifierProxyProvider<AuthProvider, PrescriptionProvider>(
          create: (_) => PrescriptionProvider(appRepository),
          update: (_, auth, provider) {
            final prescriptionProvider =
                provider ?? PrescriptionProvider(appRepository);
            prescriptionProvider.reloadForUser(auth.currentUserId);
            return prescriptionProvider;
          },
        ),
        ChangeNotifierProxyProvider2<
          AuthProvider,
          MedicineProvider,
          DoseProvider
        >(
          create: (context) =>
              DoseProvider(appRepository, context.read<MedicineProvider>()),
          update: (_, auth, medicineProvider, provider) {
            final doseProvider =
                provider ?? DoseProvider(appRepository, medicineProvider);
            doseProvider.reloadForUser(auth.currentUserId);
            return doseProvider;
          },
        ),
        ChangeNotifierProvider(create: (_) => SettingsProvider()),
      ],
      child: ValueListenableBuilder<Color>(
        valueListenable: themeSeedColorNotifier,
        builder: (context, seedColor, _) {
          return ValueListenableBuilder<ThemeMode>(
            valueListenable: themeModeNotifier,
            builder: (context, themeMode, _) {
              return MaterialApp(
                navigatorKey: appNavigatorKey,
                title: 'MedicineMate',
                debugShowCheckedModeBanner: false,
                theme: buildLightTheme(seedColor),
                darkTheme: buildDarkTheme(seedColor),
                themeMode: themeMode,
                home: const SplashScreen(),
              );
            },
          );
        },
      ),
    );
  }
}
