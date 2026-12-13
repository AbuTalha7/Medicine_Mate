import 'dart:math' as math;

import 'package:flutter/material.dart';

class ClockIllustration extends StatefulWidget {
  final bool active;
  final bool disableAnimations;

  const ClockIllustration({
    super.key,
    required this.active,
    required this.disableAnimations,
  });

  @override
  State<ClockIllustration> createState() => _ClockIllustrationState();
}

class _ClockIllustrationState extends State<ClockIllustration>
    with TickerProviderStateMixin {
  late final AnimationController _minuteHand;
  late final AnimationController _hourHand;
  late final AnimationController _pulse;
  late final AnimationController _bell;
  late final AnimationController _capsules;
  late final Animation<double> _bellAngle;

  @override
  void initState() {
    super.initState();
    // The minute hand makes one turn every six seconds; the hour hand is slower.
    _minuteHand = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    );
    _hourHand = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 60),
    );
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    _bell = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    _capsules = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
    );
    _bellAngle = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0, end: -0.22), weight: 7),
      TweenSequenceItem(tween: Tween(begin: -0.22, end: 0.22), weight: 14),
      TweenSequenceItem(tween: Tween(begin: 0.22, end: -0.1), weight: 10),
      TweenSequenceItem(tween: Tween(begin: -0.1, end: 0), weight: 8),
      TweenSequenceItem(tween: ConstantTween<double>(0), weight: 61),
    ]).animate(_bell);
    _syncAnimations();
  }

  @override
  void didUpdateWidget(covariant ClockIllustration oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active ||
        oldWidget.disableAnimations != widget.disableAnimations) {
      _syncAnimations();
    }
  }

  void _syncAnimations() {
    final controllers = [_minuteHand, _hourHand, _pulse, _bell, _capsules];
    if (widget.disableAnimations) {
      for (final controller in controllers) {
        controller.stop();
        controller.value = 0;
      }
    } else if (widget.active) {
      // Start the clock loops only while its page is the visible page.
      for (final controller in controllers) {
        controller.repeat();
      }
    } else {
      for (final controller in controllers) {
        controller.stop();
        controller.value = 0;
      }
    }
  }

  @override
  void dispose() {
    _minuteHand.dispose();
    _hourHand.dispose();
    _pulse.dispose();
    _bell.dispose();
    _capsules.dispose();
    super.dispose();
  }

  Widget _pulseRing(double phase) {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        // Each ring grows and fades, then restarts while this slide is active.
        final progress = (_pulse.value + phase) % 1;
        return Transform.scale(
          scale: 0.72 + progress * 0.45,
          child: Opacity(
            opacity: (1 - progress) * 0.5,
            child: Container(
              width: 204,
              height: 204,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _floatingCapsule(double x, double y, double phase) {
    return AnimatedBuilder(
      animation: _capsules,
      builder: (context, child) {
        // A sine wave gently lifts each capsule at a different phase.
        final offset = math.sin((_capsules.value + phase) * math.pi * 2) * 9;
        return Positioned(left: x, top: y + offset, child: child!);
      },
      child: const _Capsule(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 270,
      height: 260,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          _pulseRing(0),
          _pulseRing(0.5),
          _floatingCapsule(31, 103, 0.12),
          _floatingCapsule(218, 91, 0.48),
          _floatingCapsule(57, 196, 0.78),
          Container(
            width: 174,
            height: 174,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.16),
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Center(
              child: Container(
                width: 150,
                height: 150,
                decoration: const BoxDecoration(
                  color: Color(0xFFB2DFDB),
                  shape: BoxShape.circle,
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    const Positioned(top: 14, child: _ClockTick()),
                    Positioned(
                      top: 41,
                      left: 72,
                      child: AnimatedBuilder(
                        animation: _hourHand,
                        builder: (context, _) => Transform.rotate(
                          angle: _hourHand.value * math.pi * 2,
                          alignment: Alignment.bottomCenter,
                          child: Container(
                            width: 6,
                            height: 34,
                            decoration: BoxDecoration(
                              color: const Color(0xFF245F68),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 27,
                      left: 73,
                      child: AnimatedBuilder(
                        animation: _minuteHand,
                        builder: (context, _) => Transform.rotate(
                          angle: _minuteHand.value * math.pi * 2,
                          alignment: Alignment.bottomCenter,
                          child: Container(
                            width: 4,
                            height: 48,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Container(
                      width: 12,
                      height: 12,
                      decoration: const BoxDecoration(
                        color: Color(0xFF1F7A8C),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: 25,
            right: 76,
            child: AnimatedBuilder(
              animation: _bell,
              builder: (context, child) => Transform.rotate(
                angle: widget.disableAnimations ? 0 : _bellAngle.value,
                alignment: Alignment.topCenter,
                child: child,
              ),
              child: const Icon(
                Icons.notifications_active_rounded,
                size: 36,
                color: Color(0xFFFFC857),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ClockTick extends StatelessWidget {
  const _ClockTick();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 5,
      height: 10,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }
}

class _Capsule extends StatelessWidget {
  const _Capsule();

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: const SizedBox(
        width: 30,
        height: 13,
        child: Row(
          children: [
            Expanded(child: ColoredBox(color: Colors.white)),
            Expanded(child: ColoredBox(color: Color(0xFFFFC857))),
          ],
        ),
      ),
    );
  }
}
