import 'package:flutter/material.dart';

import '../models/dose_log.dart';

class DoseStatusChip extends StatelessWidget {
  final DoseStatus status;

  const DoseStatusChip({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    final (label, color, icon) = switch (status) {
      DoseStatus.taken => ('Taken', Colors.green, Icons.check_circle),
      DoseStatus.missed => ('Missed', Colors.red, Icons.cancel),
      DoseStatus.skipped => ('Skipped', Colors.orange, Icons.remove_circle),
      DoseStatus.upcoming ||
      DoseStatus.snoozed => ('Upcoming', Colors.grey, Icons.schedule),
    };
    return Chip(
      avatar: Icon(icon, size: 15, color: color),
      label: Text(label),
      labelStyle: TextStyle(color: color, fontSize: 11),
      backgroundColor: color.withValues(alpha: 0.12),
      side: BorderSide.none,
    );
  }
}
