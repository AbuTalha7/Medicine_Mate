import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/auth_provider.dart';
import 'login_screen.dart';
import 'main_navigation.dart';
import 'onboarding_screen.dart';

enum StartScreen { mainNavigation, loading, onboarding, login }

StartScreen decideStartScreen({
  required bool signedIn,
  required bool profileLoaded,
  required bool onboardingSeen,
}) {
  if (signedIn) {
    return profileLoaded ? StartScreen.mainNavigation : StartScreen.loading;
  }
  return onboardingSeen ? StartScreen.login : StartScreen.onboarding;
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late Future<bool> _onboardingSeen;
  bool _loggingOut = false;
  String? _logoutError;

  @override
  void initState() {
    super.initState();
    _onboardingSeen = _readOnboardingSeen();
  }

  Future<bool> _readOnboardingSeen() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getBool('onboardingSeen') ?? false;
  }

  void _retryOnboardingRead() {
    setState(() => _onboardingSeen = _readOnboardingSeen());
  }

  Future<void> _logOut(AuthProvider auth) async {
    setState(() {
      _loggingOut = true;
      _logoutError = null;
    });
    try {
      await auth.logout();
    } catch (exception) {
      debugPrint('Logout failed (${exception.runtimeType}).');
      if (!mounted) return;
      setState(() {
        _loggingOut = false;
        _logoutError = 'Could not log out. Please try again.';
      });
      return;
    }

    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loggingOut) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return FutureBuilder<bool>(
      future: _onboardingSeen,
      builder: (context, preferencesSnapshot) {
        if (preferencesSnapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Could not load onboarding settings: '
                    '${preferencesSnapshot.error}',
                    textAlign: TextAlign.center,
                  ),
                  TextButton(
                    onPressed: _retryOnboardingRead,
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          );
        }
        if (!preferencesSnapshot.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final auth = context.watch<AuthProvider>();
        final signedIn = auth.currentUserId != null;

        if (signedIn && auth.profileError != null) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Could not load your profile:\n${auth.profileError}',
                      textAlign: TextAlign.center,
                    ),
                    if (_logoutError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _logoutError!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 12,
                      children: [
                        OutlinedButton(
                          onPressed: () async {
                            await auth.retryProfileLoad();
                          },
                          child: const Text('Try again'),
                        ),
                        ElevatedButton(
                          onPressed: () => _logOut(auth),
                          child: const Text('Log out'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return switch (decideStartScreen(
          signedIn: signedIn,
          profileLoaded: auth.profileLoaded,
          onboardingSeen: preferencesSnapshot.data!,
        )) {
          StartScreen.mainNavigation => const MainNavigation(),
          StartScreen.loading => const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          ),
          StartScreen.onboarding => const OnboardingScreen(),
          StartScreen.login => const LoginScreen(),
        };
      },
    );
  }
}
