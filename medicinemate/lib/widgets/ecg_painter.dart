import 'package:flutter/material.dart';

class EcgPainter extends CustomPainter {
  final double progress;

  const EcgPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height * 0.55)
      ..lineTo(size.width * 0.22, size.height * 0.55)
      ..lineTo(size.width * 0.30, size.height * 0.25)
      ..lineTo(size.width * 0.37, size.height * 0.78)
      ..lineTo(size.width * 0.45, size.height * 0.08)
      ..lineTo(size.width * 0.54, size.height * 0.55)
      ..lineTo(size.width * 0.70, size.height * 0.55)
      ..lineTo(size.width, size.height * 0.55);
    final metric = path.computeMetrics().first;
    final visiblePath = metric.extractPath(0, metric.length * progress);
    final paint = Paint()
      ..color = Colors.white
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    canvas.drawPath(visiblePath, paint);
  }

  @override
  bool shouldRepaint(covariant EcgPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
