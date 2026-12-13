import 'package:flutter/material.dart';

class ScanFrame extends StatelessWidget {
  const ScanFrame({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 280,
      height: 190,
      child: Stack(
        children: [
          Positioned.fill(child: CustomPaint(painter: _ScanCornerPainter())),
          Positioned(
            left: 12,
            right: 12,
            top: 94,
            child: Container(height: 2, color: const Color(0xFF4DB6AC)),
          ),
        ],
      ),
    );
  }
}

class _ScanCornerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke;
    const length = 28.0;

    final corners = [
      [Offset.zero, Offset(length, 0), Offset(0, length)],
      [
        Offset(size.width, 0),
        Offset(size.width - length, 0),
        Offset(size.width, length),
      ],
      [
        Offset(0, size.height),
        Offset(length, size.height),
        Offset(0, size.height - length),
      ],
      [
        Offset(size.width, size.height),
        Offset(size.width - length, size.height),
        Offset(size.width, size.height - length),
      ],
    ];

    for (final corner in corners) {
      canvas.drawLine(corner[0], corner[1], paint);
      canvas.drawLine(corner[0], corner[2], paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
