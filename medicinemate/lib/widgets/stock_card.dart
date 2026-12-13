import 'package:flutter/material.dart';

import 'medicine_photo.dart';

class StockCard extends StatelessWidget {
  final String name;
  final String dosage;
  final int tabletsLeft;
  final String daysLeft;
  final double stockLevel;
  final bool lowStock;
  final VoidCallback? onRefill;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;
  final String? photoBase64;

  const StockCard({
    super.key,
    required this.name,
    required this.dosage,
    required this.tabletsLeft,
    required this.daysLeft,
    required this.stockLevel,
    required this.lowStock,
    this.onRefill,
    this.onTap,
    this.onDelete,
    this.photoBase64,
  });

  @override
  Widget build(BuildContext context) {
    final color = stockLevel <= 0.2
        ? Colors.red
        : lowStock
        ? Colors.orange
        : Colors.green;

    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              Row(
                children: [
                  MedicinePhoto(
                    photoBase64: photoBase64,
                    size: 48,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$name $dosage',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text('$tabletsLeft tablets left'),
                        Text(
                          daysLeft,
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (lowStock)
                    Chip(
                      label: const Text('Low stock'),
                      labelStyle: TextStyle(color: color, fontSize: 11),
                      backgroundColor: color.withValues(alpha: 0.12),
                      side: BorderSide.none,
                    ),
                  PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'delete') onDelete?.call();
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'delete', child: Text('Delete')),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: stockLevel,
                minHeight: 8,
                color: color,
                backgroundColor: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              if (lowStock)
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton(
                    onPressed: onRefill,
                    child: const Text('Refill'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
