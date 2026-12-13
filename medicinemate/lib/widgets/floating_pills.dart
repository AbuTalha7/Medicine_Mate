import 'dart:math' as math;

import 'package:flutter/material.dart';

class FloatingPills extends StatelessWidget {
  final Animation<double> animation;

  const FloatingPills({super.key, required this.animation});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        painter: _FloatingPillsPainter(animation),
        size: Size.infinite,
      ),
    );
  }
}

class _FloatingPillsPainter extends CustomPainter {
  final Animation<double> animation;

  static const _pills = [
    (0.08, 0.00, 5.0, 0.2, Color(0xB3FFFFFF)),
    (0.20, 0.35, 7.0, -0.5, Color(0xB3FFE08A)),
    (0.32, 0.68, 6.0, 0.4, Color(0xB3F5B4C7)),
    (0.45, 0.18, 8.0, -0.3, Color(0xB3AEE7F2)),
    (0.58, 0.52, 5.5, 0.6, Color(0xB3FFFFFF)),
    (0.69, 0.82, 7.5, -0.6, Color(0xB3FFE08A)),
    (0.78, 0.12, 6.5, 0.3, Color(0xB3F5B4C7)),
    (0.88, 0.44, 8.5, -0.4, Color(0xB3AEE7F2)),
    (0.95, 0.72, 5.0, 0.5, Color(0xB3FFFFFF)),
  ];

  _FloatingPillsPainter(this.animation) : super(repaint: animation);

  @override
  void paint(Canvas canvas, Size size) {
    for (final pill in _pills) {
      final x = size.width * pill.$1;
      final progress = (animation.value * 9 / pill.$3 + pill.$2) % 1;
      final y = size.height + 30 - progress * (size.height + 60);
      final fade = math.sin(progress * math.pi);

      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(pill.$4 + math.sin(progress * math.pi * 2) * 0.12);
      final rect = RRect.fromRectAndRadius(
        const Rect.fromLTWH(-13, -5.5, 26, 11),
        const Radius.circular(6),
      );
      final paint = Paint()..color = pill.$5.withValues(alpha: fade * 0.45);
      canvas.drawRRect(rect, paint);
      canvas.drawRect(
        Rect.fromLTWH(-0.5, -5.5, 1, 11),
        Paint()..color = Colors.white.withValues(alpha: fade * 0.35),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _FloatingPillsPainter oldDelegate) => false;
}
