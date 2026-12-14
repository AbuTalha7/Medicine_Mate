import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../widgets/onboarding/bottle_illustration.dart';
import '../widgets/onboarding/clock_illustration.dart';
import '../widgets/onboarding/flame_illustration.dart';
import '../widgets/onboarding/onboarding_page.dart';
import 'login_screen.dart';

class OnboardingScreen extends StatefulWidget {
  final Future<bool> Function()? saveOnboardingSeen;
  final WidgetBuilder? loginScreenBuilder;
  final bool replay;

  const OnboardingScreen({
    super.key,
    this.saveOnboardingSeen,
    this.loginScreenBuilder,
    this.replay = false,
  });

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  static const _slides = [
    _OnboardingSlide(
      title: 'Never miss a dose',
      description:
          'Get a gentle reminder for every medicine, right on time, every day.',
      colors: [Color(0xFF1F7A8C), Color(0xFF4DB6AC)],
    ),
    _OnboardingSlide(
      title: 'Track your stock',
      description:
          'See how many pills are left and get an alert before you run out.',
      colors: [Color(0xFF245F8A), Color(0xFF3FA7B8)],
    ),
    _OnboardingSlide(
      title: 'Stay on a streak',
      description: 'Build a healthy habit, earn badges and keep your daily streak going.',
      colors: [Color(0xFF1F7A8C), Color(0xFF59C1A9)],
    ),
  ];

  final PageController _pageController = PageController();
  int _currentPage = 0;
  double _pageOffset = 0;
  bool _disableAnimations = false;
  bool _isNavigating = false;

  @override
  void initState() {
    super.initState();
    _pageController.addListener(_updatePageOffset);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations = MediaQuery.disableAnimationsOf(context);
  }

  void _updatePageOffset() {
    if (!_pageController.hasClients) return;
    final page = _pageController.page;
    if (page == null || (page - _pageOffset).abs() < 0.001) return;
    setState(() => _pageOffset = page);
  }

  @override
  void dispose() {
    _pageController
      ..removeListener(_updatePageOffset)
      ..dispose();
    super.dispose();
  }

  Future<bool> _saveOnboardingSeen() async {
    final injectedSave = widget.saveOnboardingSeen;
    if (injectedSave != null) return injectedSave();

    final preferences = await SharedPreferences.getInstance();
    return preferences.setBool('onboardingSeen', true);
  }

  Future<void> _openLogin() async {
    if (_isNavigating) return;
    setState(() => _isNavigating = true);
    if (widget.replay) {
      Navigator.pop(context);
      return;
    }
    try {
      final saved = await _saveOnboardingSeen();
      if (!mounted) return;
      if (!saved) {
        setState(() => _isNavigating = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save onboarding progress.')),
        );
        return;
      }
    } catch (exception) {
      debugPrint(
        'Saving onboarding progress failed (${exception.runtimeType}).',
      );
      if (!mounted) return;
      setState(() => _isNavigating = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not save onboarding progress. Try again.'),
        ),
      );
      return;
    }

    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      PageRouteBuilder<void>(
        settings: const RouteSettings(name: '/login'),
        transitionDuration: const Duration(milliseconds: 500),
        reverseTransitionDuration: const Duration(milliseconds: 500),
        pageBuilder: (context, animation, secondaryAnimation) =>
            widget.loginScreenBuilder?.call(context) ?? const LoginScreen(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  void _nextPage() {
    if (_isNavigating) return;
    if (_currentPage == _slides.length - 1) {
      unawaited(_openLogin());
      return;
    }

    _pageController.nextPage(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  void _goToPage(int page) {
    if (_isNavigating || page == _currentPage) return;
    _pageController.animateToPage(
      page,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  Widget _illustration(int index) {
    return switch (index) {
      0 => ClockIllustration(
        active: index == _currentPage,
        disableAnimations: _disableAnimations,
      ),
      1 => BottleIllustration(
        active: index == _currentPage,
        disableAnimations: _disableAnimations,
      ),
      _ => FlameIllustration(
        active: index == _currentPage,
        disableAnimations: _disableAnimations,
      ),
    };
  }

  Widget _pageIndicator(ColorScheme colorScheme) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(_slides.length, (index) {
        final active = index == _currentPage;
        return SizedBox(
          width: 44,
          height: 36,
          child: Center(
            child: GestureDetector(
              key: ValueKey('onboarding-dot-$index'),
              onTap: () => _goToPage(index),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOut,
                width: active ? 24 : 7,
                height: 7,
                decoration: BoxDecoration(
                  color: active
                      ? colorScheme.primary
                      : colorScheme.onSurface.withValues(alpha: 0.24),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _pageControls(ColorScheme colorScheme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _pageIndicator(colorScheme),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: ElevatedButton(
            onPressed: _isNavigating ? null : _nextPage,
            style: ElevatedButton.styleFrom(
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 24),
            ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              transitionBuilder: (child, animation) =>
                  FadeTransition(opacity: animation, child: child),
              child: Text(
                _currentPage == _slides.length - 1 ? 'Get Started' : 'Next',
                key: ValueKey(_currentPage),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final mediaQuery = MediaQuery.of(context);

    return Scaffold(
      // SafeArea and the old centered 480px cap caused the side and bottom gaps.
      backgroundColor: const Color(0xFF1F7A8C),
      resizeToAvoidBottomInset: false,
      body: SizedBox.expand(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: LayoutBuilder(
                builder: (context, constraints) => PageView.builder(
                  controller: _pageController,
                  itemCount: _slides.length,
                  onPageChanged: (page) {
                    setState(() {
                      _currentPage = page;
                      _pageOffset = page.toDouble();
                    });
                  },
                  itemBuilder: (context, index) {
                    final slide = _slides[index];
                    final parallax =
                        ((index - _pageOffset) * constraints.maxWidth * 0.08)
                            .clamp(-48.0, 48.0);
                    return OnboardingPage(
                      key: ValueKey('onboarding-page-$index'),
                      gradientColors: slide.colors,
                      illustration: _illustration(index),
                      title: slide.title,
                      description: slide.description,
                      active: index == _currentPage,
                      disableAnimations: _disableAnimations,
                      parallaxOffset: parallax,
                      footer: _pageControls(colorScheme),
                      viewPaddingBottom: mediaQuery.viewPadding.bottom,
                    );
                  },
                ),
              ),
            ),
            Positioned(
              top: mediaQuery.viewPadding.top + 14,
              right: 16,
              child: IgnorePointer(
                ignoring: _currentPage == _slides.length - 1 || _isNavigating,
                child: AnimatedOpacity(
                  opacity: _currentPage == _slides.length - 1 ? 0 : 1,
                  duration: const Duration(milliseconds: 250),
                  child: TextButton(
                    onPressed: _openLogin,
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: Colors.white.withValues(alpha: 0.18),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 8,
                      ),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text('Skip'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OnboardingSlide {
  final String title;
  final String description;
  final List<Color> colors;

  const _OnboardingSlide({
    required this.title,
    required this.description,
    required this.colors,
  });
}
