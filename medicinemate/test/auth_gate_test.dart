import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/screens/auth_gate.dart';

void main() {
  group('decideStartScreen', () {
    test('signed out on first launch shows onboarding', () {
      expect(
        decideStartScreen(
          signedIn: false,
          profileLoaded: false,
          onboardingSeen: false,
        ),
        StartScreen.onboarding,
      );
    });

    test('signed out returning user shows login', () {
      expect(
        decideStartScreen(
          signedIn: false,
          profileLoaded: false,
          onboardingSeen: true,
        ),
        StartScreen.login,
      );
    });

    test('signed in with loaded profile shows main navigation', () {
      expect(
        decideStartScreen(
          signedIn: true,
          profileLoaded: true,
          onboardingSeen: false,
        ),
        StartScreen.mainNavigation,
      );
    });

    test('signed in while profile is loading shows loading screen', () {
      expect(
        decideStartScreen(
          signedIn: true,
          profileLoaded: false,
          onboardingSeen: true,
        ),
        StartScreen.loading,
      );
    });
  });
}
