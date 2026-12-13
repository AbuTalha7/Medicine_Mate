import 'package:flutter/material.dart';

import 'status_chip.dart';

class FamilyMemberCard extends StatelessWidget {
  final String name;
  final String relation;
  final String status;
  final Color statusColor;
  final IconData statusIcon;
  final String nextDose;
  final double adherence;
  final String? lowStock;
  final VoidCallback onTap;

  const FamilyMemberCard({
    super.key,
    required this.name,
    required this.relation,
    required this.status,
    required this.statusColor,
    required this.statusIcon,
    required this.nextDose,
    required this.adherence,
    required this.lowStock,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: IntrinsicHeight(
          child: Row(
            children: [
              Container(width: 6, color: statusColor),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(child: Text(name.substring(0, 1))),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(relation),
                              ],
                            ),
                          ),
                          StatusChip(
                            label: status,
                            color: statusColor,
                            icon: statusIcon,
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text('Next dose: $nextDose'),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: LinearProgressIndicator(
                              value: adherence,
                              minHeight: 7,
                              borderRadius: BorderRadius.circular(8),
                              color: statusColor,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text('${(adherence * 100).round()}%'),
                        ],
                      ),
                      if (lowStock != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          lowStock!,
                          style: const TextStyle(color: Colors.orange),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
