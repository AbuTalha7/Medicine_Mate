import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets/bouncing_dots.dart';
import '../widgets/ecg_painter.dart';
import '../widgets/floating_pills.dart';
import 'auth_gate.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _introController;
  late final AnimationController _pulseController;
  late final AnimationController _pillsController;
  late final AnimationController _backgroundController;
  Timer? _navigationTimer;
  bool _started = false;
  bool _reducedMotion = false;

  static const _introDuration = Duration(milliseconds: 3500);

  @override
  void initState() {
    super.initState();
    _introController = AnimationController(
      vsync: this,
      duration: _introDuration,
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    _pillsController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 9),
    );
    _backgroundController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (_reducedMotion) {
      _introController.value = 1;
      _navigationTimer = Timer(const Duration(seconds: 1), _navigateNext);
      return;
    }
    _introController.forward();
    _pulseController.forward(from: 0.64).then((_) {
      if (mounted) _pulseController.repeat();
    });
    _pillsController.repeat();
    _backgroundController.repeat(reverse: true);
    _navigationTimer = Timer(_introDuration, _navigateNext);
  }

  void _navigateNext() {
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 600),
        reverseTransitionDuration: const Duration(milliseconds: 600),
        pageBuilder: (context, animation, secondaryAnimation) =>
            const AuthGate(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  void dispose() {
    _navigationTimer?.cancel();
    _introController.dispose();
    _pulseController.dispose();
    _pillsController.dispose();
    _backgroundController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AnimatedBuilder(
        animation: _backgroundController,
        builder: (context, child) {
          final t = _backgroundController.value;
          return Container(
            width: double.infinity,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.lerp(
                  Alignment.topLeft,
                  Alignment.topRight,
                  t,
                )!,
                end: Alignment.lerp(
                  Alignment.bottomRight,
                  Alignment.bottomLeft,
                  t,
                )!,
                colors: const [Color(0xFF1F7A8C), Color(0xFF4DB6AC)],
              ),
            ),
            child: child,
          );
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Remove FloatingPills to turn off the floating capsule effect.
            if (!_reducedMotion) FloatingPills(animation: _pillsController),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: AnimatedBuilder(
                    animation: Listenable.merge([
                      _introController,
                      _pulseController,
                    ]),
                    builder: (context, _) {
                      return _SplashContent(
                        introValue: _introController.value,
                        pulseValue: _pulseController.value,
                        reducedMotion: _reducedMotion,
                      );
                    },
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

class _SplashContent extends StatelessWidget {
  final double introValue;
  final double pulseValue;
  final bool reducedMotion;

  const _SplashContent({
    required this.introValue,
    required this.pulseValue,
    required this.reducedMotion,
  });

  @override
  Widget build(BuildContext context) {
    final logoProgress = CurvedAnimation(
      parent: AlwaysStoppedAnimation(introValue),
      curve: const Interval(0, 0.27, curve: Curves.easeOut),
    ).value;
    final nameProgress = CurvedAnimation(
      parent: AlwaysStoppedAnimation(introValue),
      curve: const Interval(0.14, 0.43, curve: Curves.easeOut),
    ).value;
    final ecgProgress = CurvedAnimation(
      parent: AlwaysStoppedAnimation(introValue),
      curve: const Interval(0.04, 0.50, curve: Curves.easeOut),
    ).value;
    final taglineProgress = CurvedAnimation(
      parent: AlwaysStoppedAnimation(introValue),
      curve: const Interval(0.32, 0.68, curve: Curves.linear),
    ).value;
    final pulse = reducedMotion
        ? 1.0
        : TweenSequence<double>([
            TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.1), weight: 20),
            TweenSequenceItem(tween: Tween(begin: 1.1, end: 1.0), weight: 30),
            TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.07), weight: 20),
            TweenSequenceItem(tween: Tween(begin: 1.07, end: 1.0), weight: 30),
          ]).transform(pulseValue);
    final tagline = 'Never miss a dose';
    final characterCount = (tagline.length * taglineProgress).round().clamp(
      0,
      tagline.length,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Opacity(
          opacity: ecgProgress,
          child: CustomPaint(
            size: const Size(170, 34),
            painter: EcgPainter(progress: ecgProgress),
          ),
        ),
        const SizedBox(height: 12),
        // Remove ScaleTransition/this Transform to turn off the heartbeat pulse.
        Transform.scale(
          scale: pulse * (0.5 + logoProgress * 0.5),
          child: Opacity(
            opacity: logoProgress,
            child: Image.asset(
              'assets/images/logo.png',
              width: 140,
              height: 140,
            ),
          ),
        ),
        const SizedBox(height: 24),
        // Remove this FadeTransition/Transform to turn off the name entrance.
        Opacity(
          opacity: nameProgress,
          child: Transform.translate(
            offset: Offset(0, 16 * (1 - nameProgress)),
            child: const Text(
              'MedicineMate',
              style: TextStyle(
                color: Colors.white,
                fontSize: 32,
                fontWeight: FontWeight.bold,
                letterSpacing: 1,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        // Replace characterCount with tagline.length to turn off typewriter text.
        Text(
          tagline.substring(0, characterCount),
          style: const TextStyle(color: Colors.white70, fontSize: 16),
        ),
        const SizedBox(height: 40),
        // Remove BouncingDots to turn off the loader.
        BouncingDots(animate: !reducedMotion),
      ],
    );
  }
}
