import 'package:flutter/material.dart';

class BadgeTile extends StatelessWidget {
  final String name;
  final String requirement;
  final IconData icon;
  final bool unlocked;
  final VoidCallback onTap;

  const BadgeTile({
    super.key,
    required this.name,
    required this.requirement,
    required this.icon,
    required this.unlocked,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = unlocked
        ? Theme.of(context).colorScheme.tertiary
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircleAvatar(
                radius: 25,
                backgroundColor: color.withValues(alpha: unlocked ? 0.2 : 0.12),
                child: Icon(unlocked ? icon : Icons.lock_outline, color: color),
              ),
              const SizedBox(height: 8),
              Text(
                name,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: unlocked
                      ? null
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              Text(
                requirement,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
