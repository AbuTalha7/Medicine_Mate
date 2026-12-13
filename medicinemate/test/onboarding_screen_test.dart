import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicinemate/screens/onboarding_screen.dart';

void main() {
  testWidgets('onboarding advances, saves, and replaces with Login', (
    tester,
  ) async {
    var onboardingSaved = false;
    final observer = _TestNavigatorObserver();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [observer],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: OnboardingScreen(
          saveOnboardingSeen: () async {
            onboardingSaved = true;
            return true;
          },
          loginScreenBuilder: (_) =>
              const Scaffold(body: Center(child: Text('Login destination'))),
        ),
      ),
    );

    expect(find.text('Never miss a dose'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    expect(find.text('Get Started'), findsOneWidget);
    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    expect(onboardingSaved, isTrue);
    expect(observer.replacedRouteName, '/login');
    expect(find.text('Login destination'), findsOneWidget);
  });

  testWidgets(
    'layout fills compact, wide, and tall viewports without overflow',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      Widget onboarding(double textScale, double bottomInset) => MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            textScaler: TextScaler.linear(textScale),
            padding: EdgeInsets.only(bottom: bottomInset),
            viewPadding: EdgeInsets.only(bottom: bottomInset),
          ),
          child: child!,
        ),
        home: OnboardingScreen(
          saveOnboardingSeen: () async => true,
          loginScreenBuilder: (_) => const Scaffold(),
        ),
      );

      const viewports = [Size(360, 640), Size(1900, 850), Size(800, 1200)];

      for (final viewport in viewports) {
        tester.view.physicalSize = viewport;
        final bottomInset = viewport.width == 360 ? 24.0 : 0.0;
        await tester.pumpWidget(
          onboarding(viewport.width == 360 ? 1.5 : 1, bottomInset),
        );
        expect(tester.takeException(), isNull, reason: 'Viewport: $viewport');

        final gradient = tester.renderObject<RenderBox>(
          find.byKey(
            const ValueKey('onboarding-gradient-area-Never miss a dose'),
          ),
        );
        final gradientOrigin = gradient.localToGlobal(Offset.zero);
        expect(gradientOrigin.dx, closeTo(0, 0.01));
        expect(
          gradientOrigin.dx + gradient.size.width,
          closeTo(viewport.width, 0.01),
          reason: 'Gradient right edge at $viewport',
        );

        final sheet = tester.renderObject<RenderBox>(
          find.byKey(const ValueKey('onboarding-sheet-Never miss a dose')),
        );
        final sheetBottom = sheet.localToGlobal(Offset(0, sheet.size.height));
        expect(
          sheetBottom.dy,
          closeTo(viewport.height, 0.01),
          reason: 'Sheet bottom at $viewport',
        );

        final buttonRect = tester.getRect(find.byType(ElevatedButton));
        final buttonBottom = buttonRect.bottom;
        expect(
          viewport.height - buttonBottom,
          greaterThanOrEqualTo(24 + bottomInset),
          reason: 'Button bottom padding at $viewport',
        );
      }
    },
  );
}

class _TestNavigatorObserver extends NavigatorObserver {
  String? replacedRouteName;

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    replacedRouteName = newRoute?.settings.name;
  }
}
