import 'package:flutter/material.dart';

class FlameIllustration extends StatefulWidget {
  final bool active;
  final bool disableAnimations;

  const FlameIllustration({
    super.key,
    required this.active,
    required this.disableAnimations,
  });

  @override
  State<FlameIllustration> createState() => _FlameIllustrationState();
}

class _FlameIllustrationState extends State<FlameIllustration>
    with TickerProviderStateMixin {
  late final AnimationController _flicker;
  late final AnimationController _streak;

  @override
  void initState() {
    super.initState();
    // The flame flickers while the streak controller lights the dots in order.
    _flicker = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
      value: 0.5,
    );
    _streak = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
    );
    _syncAnimations();
  }

  @override
  void didUpdateWidget(covariant FlameIllustration oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active ||
        oldWidget.disableAnimations != widget.disableAnimations) {
      _syncAnimations();
    }
  }

  void _syncAnimations() {
    if (widget.disableAnimations) {
      _flicker.stop();
      _flicker.value = 0.5;
      _streak.stop();
      _streak.value = 1;
    } else if (widget.active) {
      // Run the flicker and dot sequence only for the visible slide.
      _flicker.repeat(reverse: true);
      _streak.repeat();
    } else {
      _flicker.stop();
      _flicker.value = 0.5;
      _streak.stop();
      _streak.value = 0;
    }
  }

  @override
  void dispose() {
    _flicker.dispose();
    _streak.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 230,
      height: 270,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedBuilder(
            animation: _flicker,
            builder: (context, child) => Transform.scale(
              scale: 0.96 + _flicker.value * 0.08,
              child: child,
            ),
            child: const CustomPaint(
              size: Size(150, 174),
              painter: _FlamePainter(),
            ),
          ),
          const SizedBox(height: 22),
          AnimatedBuilder(
            animation: _streak,
            builder: (context, _) => Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(7, (index) {
                final lit =
                    index < 5 &&
                    (widget.disableAnimations ||
                        _streak.value >= (index + 1) / 6);
                return Container(
                  width: 17,
                  height: 17,
                  margin: const EdgeInsets.symmetric(horizontal: 5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: lit
                        ? const Color(0xFFFFC857)
                        : Colors.white.withValues(alpha: 0.08),
                    border: Border.all(
                      color: lit
                          ? const Color(0xFFFFE08A)
                          : Colors.white.withValues(alpha: 0.85),
                      width: 2,
                    ),
                    boxShadow: lit
                        ? [
                            BoxShadow(
                              color: const Color(0xFFFFC857)
                                  .withValues(alpha: 0.4),
                              blurRadius: 10,
                            ),
                          ]
                        : null,
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }
}

class _FlamePainter extends CustomPainter {
  const _FlamePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final scaleX = size.width / 150;
    final scaleY = size.height / 174;
    canvas.save();
    canvas.scale(scaleX, scaleY);

    final outer = Path()
      ..moveTo(76, 8)
      ..cubicTo(82, 43, 116, 52, 124, 87)
      ..cubicTo(134, 126, 111, 163, 76, 166)
      ..cubicTo(42, 168, 19, 143, 25, 111)
      ..cubicTo(29, 88, 47, 72, 53, 47)
      ..cubicTo(65, 60, 69, 73, 68, 87)
      ..cubicTo(92, 63, 94, 37, 76, 8)
      ..close();
    canvas.drawPath(outer, Paint()..color = const Color(0xFFFF8A3D));

    final inner = Path()
      ..moveTo(79, 83)
      ..cubicTo(84, 105, 105, 119, 98, 141)
      ..cubicTo(94, 155, 81, 162, 68, 158)
      ..cubicTo(48, 153, 45, 136, 55, 121)
      ..cubicTo(63, 109, 72, 101, 79, 83)
      ..close();
    canvas.drawPath(inner, Paint()..color = const Color(0xFFFFD45C));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FlamePainter oldDelegate) => false;
}
