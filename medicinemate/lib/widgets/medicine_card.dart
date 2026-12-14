import 'package:flutter/material.dart';

import '../models/dose_log.dart';
import '../models/medicine.dart';
import '../providers/dose_provider.dart';
import 'dose_action_bar.dart';
import 'dose_status_chip.dart';
import 'medicine_photo.dart';

class MedicineCard extends StatelessWidget {
  final VoidCallback? onTap;
  final String medicineId;
  final String name;
  final String dosage;
  final String frequency;
  final String time;
  final String foodInstruction;
  final int remainingStock;
  final int lowStockThreshold;
  final String? photoBase64;
  final DoseLog? doseLog;
  final Future<DoseActionResult> Function(String)? onTaken;
  final Future<DoseActionResult> Function(String)? onSkipped;
  final Future<DoseActionResult> Function(String)? onSnoozed;
  final Future<DoseActionResult> Function(String)? onUndo;

  const MedicineCard({
    super.key,
    this.onTap,
    this.medicineId = '',
    required this.name,
    required this.dosage,
    required this.frequency,
    required this.time,
    required this.foodInstruction,
    required this.remainingStock,
    this.lowStockThreshold = Medicine.defaultLowStockThreshold,
    this.photoBase64,
    this.doseLog,
    this.onTaken,
    this.onSkipped,
    this.onSnoozed,
    this.onUndo,
  });

  @override
  Widget build(BuildContext context) {
    final bool lowStock = remainingStock <= lowStockThreshold;
    final colorScheme = Theme.of(context).colorScheme;
    final heroTag = 'medicine-${medicineId.isEmpty ? name : medicineId}';

    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Hero(
                    tag: heroTag,
                    child: MedicinePhoto(
                      photoBase64: photoBase64,
                      size: 52,
                      borderRadius: BorderRadius.circular(26),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$name  $dosage',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$frequency  •  $foodInstruction',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Icon(
                              Icons.inventory_2,
                              size: 16,
                              color: lowStock
                                  ? colorScheme.error
                                  : colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '$remainingStock left',
                              style: TextStyle(
                                color: lowStock
                                    ? colorScheme.error
                                    : colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Column(
                      children: [
                        Icon(Icons.access_time, color: colorScheme.primary),
                        const SizedBox(height: 4),
                        Text(
                          time,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (doseLog != null) ...[
                const SizedBox(height: 8),
                DoseStatusChip(status: doseLog!.status),
                if (onTaken != null &&
                    onSkipped != null &&
                    onSnoozed != null &&
                    onUndo != null) ...[
                  const SizedBox(height: 4),
                  DoseActionBar(
                    doseLog: doseLog!,
                    onTaken: onTaken!,
                    onSkipped: onSkipped!,
                    onSnoozed: onSnoozed!,
                    onUndo: onUndo!,
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
