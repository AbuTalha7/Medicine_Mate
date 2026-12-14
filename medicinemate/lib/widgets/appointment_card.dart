import 'package:flutter/material.dart';

class AppointmentCard extends StatelessWidget {
  final String day;
  final String month;
  final String doctor;
  final String specialty;
  final String time;
  final String location;
  final bool past;
  final String? reminderLabel;
  final VoidCallback? onTap;

  const AppointmentCard({
    super.key,
    required this.day,
    required this.month,
    required this.doctor,
    required this.specialty,
    required this.time,
    required this.location,
    this.past = false,
    this.reminderLabel,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = past ? colorScheme.onSurfaceVariant : colorScheme.primary;

    return Card(
      color: past ? colorScheme.surfaceContainerHighest : null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 58,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Text(
                      day,
                      style: TextStyle(
                        color: color,
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(month, style: TextStyle(color: color)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      doctor,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(specialty),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(Icons.access_time, size: 16),
                        const SizedBox(width: 4),
                        Expanded(child: Text(time)),
                      ],
                    ),
                    Row(
                      children: [
                        const Icon(Icons.location_on_outlined, size: 16),
                        const SizedBox(width: 4),
                        Expanded(child: Text(location)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Chip(
                      avatar: Icon(
                        past ? Icons.check : Icons.notifications_none,
                        size: 16,
                      ),
                      label: Text(
                        past
                            ? 'Completed'
                            : reminderLabel ??
                                  'Reminder: 24 hr and 2 hr before',
                      ),
                      labelStyle: const TextStyle(fontSize: 11),
                      side: BorderSide.none,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
