import 'package:flutter/material.dart';

import '../utils/medicine_photo_utils.dart';

class MedicinePhoto extends StatelessWidget {
  final String? photoBase64;
  final double size;
  final BorderRadius borderRadius;

  const MedicinePhoto({
    super.key,
    this.photoBase64,
    required this.size,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
  });

  @override
  Widget build(BuildContext context) {
    final bytes = decodePhotoBase64(photoBase64);
    return ClipRRect(
      borderRadius: borderRadius,
      child: SizedBox(
        width: size,
        height: size,
        child: bytes == null
            ? Image.asset('assets/images/medicine.png', fit: BoxFit.cover)
            : Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true),
      ),
    );
  }
}
