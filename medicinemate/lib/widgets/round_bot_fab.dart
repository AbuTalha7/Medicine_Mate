import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../screens/ai_assistant_screen.dart';

class RoundBotFab extends StatefulWidget {
  final double right;
  final double bottom;

  const RoundBotFab({super.key, this.right = 14, this.bottom = 20});

  @override
  State<RoundBotFab> createState() => _RoundBotFabState();
}

class _RoundBotFabState extends State<RoundBotFab>
    with TickerProviderStateMixin {
  late final AnimationController _bobController;
  late final AnimationController _blinkController;
  late final AnimationController _glowController;
  late final AnimationController _antennaController;
  bool _pressed = false;

  static const _navy = Color(0xFF0B3540);

  @override
  void initState() {
    super.initState();
    _bobController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);
    _blinkController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3600),
    )..repeat();
    _glowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);
    _antennaController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _bobController.dispose();
    _blinkController.dispose();
    _glowController.dispose();
    _antennaController.dispose();
    super.dispose();
  }

  void _openAssistant() {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 260),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (context, animation, secondaryAnimation) =>
            const AiAssistantScreen(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.96, end: 1).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final routeIsCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final animationsEnabled =
        !reducedMotion &&
        routeIsCurrent &&
        TickerMode.valuesOf(context).enabled;

    return RepaintBoundary(
      child: Semantics(
        button: true,
        label: 'Open AI assistant',
        child: SizedBox(
          width: 76,
          height: 108,
          child: TickerMode(
            enabled: animationsEnabled,
            child: AnimatedBuilder(
              animation: Listenable.merge([
                _bobController,
                _blinkController,
                _glowController,
                _antennaController,
              ]),
              builder: (context, child) {
                final bob = animationsEnabled ? _bobController.value : 0.0;
                final blink = animationsEnabled ? _blinkController.value : 0.0;
                final glow = animationsEnabled ? _glowController.value : 0.0;
                final antenna = animationsEnabled
                    ? _antennaController.value
                    : 0.0;
                final bobProgress = Curves.easeInOut.transform(bob);

                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: 14,
                      bottom: 0,
                      child: Transform.scale(
                        alignment: Alignment.center,
                        scaleX: animationsEnabled
                            ? 1 - (0.35 * bobProgress)
                            : 1,
                        child: Opacity(
                          opacity: animationsEnabled
                              ? 0.28 - (0.14 * bobProgress)
                              : 0.28,
                          child: Container(
                            width: 48,
                            height: 10,
                            decoration: BoxDecoration(
                              color: _navy,
                              borderRadius: BorderRadius.circular(50),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      top: animationsEnabled ? -8 * bobProgress : 0,
                      child: Transform.rotate(
                        angle: animationsEnabled
                            ? (-3 + (6 * bobProgress)) * math.pi / 180
                            : 0,
                        alignment: Alignment.bottomCenter,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _openAssistant,
                          onTapDown: (_) => setState(() => _pressed = true),
                          onTapUp: (_) => setState(() => _pressed = false),
                          onTapCancel: () => setState(() => _pressed = false),
                          child: AnimatedScale(
                            scale: _pressed ? 0.94 : 1,
                            duration: const Duration(milliseconds: 140),
                            curve: Curves.easeOutBack,
                            child: _Robot(
                              blinkScale: animationsEnabled
                                  ? _blinkScale(blink)
                                  : 1,
                              glowProgress: glow,
                              antennaProgress: antenna,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  double _blinkScale(double value) {
    if (value < 0.90 || value > 0.96) return 1;
    final progress = (value - 0.90) / 0.06;
    if (progress < 0.5) {
      return 1 - (0.9 * (progress / 0.5));
    }
    return 0.1 + (0.9 * ((progress - 0.5) / 0.5));
  }
}

class _Robot extends StatelessWidget {
  final double blinkScale;
  final double glowProgress;
  final double antennaProgress;

  const _Robot({
    required this.blinkScale,
    required this.glowProgress,
    required this.antennaProgress,
  });

  @override
  Widget build(BuildContext context) {
    final eyeBlur = 6 + (4 * Curves.easeInOut.transform(glowProgress));
    final eyeSpread = 1 + (2 * Curves.easeInOut.transform(glowProgress));
    final antennaScale =
        1 + (0.2 * Curves.easeInOut.transform(antennaProgress));
    final antennaBlur = 4 + (8 * Curves.easeInOut.transform(antennaProgress));
    final antennaSpread = 1 + (3 * Curves.easeInOut.transform(antennaProgress));

    return SizedBox(
      width: 76,
      height: 98,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 36,
            top: 10,
            child: Container(
              width: 4,
              height: 18,
              decoration: BoxDecoration(
                color: const Color(0xFF0E8FA2),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Positioned(
            left: 31,
            top: 0,
            child: Transform.scale(
              scale: antennaScale,
              child: Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  color: const Color(0xFFDDAE45),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFFDDAE45)
                          .withValues(alpha: 0.5 + (0.4 * antennaProgress)),
                      blurRadius: antennaBlur,
                      spreadRadius: antennaSpread,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(left: 0, top: 46, child: _ear()),
          Positioned(right: 0, top: 46, child: _ear()),
          Positioned(
            left: 5,
            top: 26,
            child: Container(
              width: 66,
              height: 60,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(30),
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.white, Color(0xFFDCE7EA)],
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x59003C46),
                    offset: Offset(0, 6),
                    blurRadius: 14,
                  ),
                ],
              ),
              child: Stack(
                children: [
                  Positioned(
                    left: 8,
                    top: 12,
                    child: Container(
                      width: 50,
                      height: 34,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(17),
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xFF0F4552), Color(0xFF0B3540)],
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x66000000),
                            offset: Offset(0, 2),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                      child: Stack(
                        children: [
                          Positioned(
                            left: 12,
                            top: 10,
                            child: _eye(blinkScale, eyeBlur, eyeSpread),
                          ),
                          Positioned(
                            left: 29,
                            top: 10,
                            child: _eye(blinkScale, eyeBlur, eyeSpread),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(left: 4, top: 36, child: _cheek()),
                  Positioned(right: 4, top: 36, child: _cheek()),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _ear() {
    return Container(
      width: 10,
      height: 22,
      decoration: BoxDecoration(
        color: const Color(0xFF0E8FA2),
        borderRadius: BorderRadius.circular(5),
      ),
    );
  }

  Widget _eye(double blinkScale, double blur, double spread) {
    return Transform.scale(
      alignment: Alignment.center,
      scaleY: blinkScale,
      child: Container(
        width: 9,
        height: 13,
        decoration: BoxDecoration(
          color: const Color(0xFF7FF0F8),
          borderRadius: BorderRadius.circular(5),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF7FF0F8)
                  .withValues(alpha: 0.7 + (0.3 * ((spread - 1) / 2))),
              blurRadius: blur,
              spreadRadius: spread,
            ),
          ],
        ),
      ),
    );
  }

  Widget _cheek() {
    return Opacity(
      opacity: 0.8,
      child: Container(
        width: 7,
        height: 5,
        decoration: BoxDecoration(
          color: const Color(0xFFF4B3C6),
          borderRadius: BorderRadius.circular(3),
        ),
      ),
    );
  }
}
