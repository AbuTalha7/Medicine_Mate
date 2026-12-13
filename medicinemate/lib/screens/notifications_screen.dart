import 'package:flutter/material.dart';

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          TextButton(onPressed: () {}, child: const Text('Mark all read')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _heading('Today'),
          const _NotificationTile(
            icon: Icons.alarm,
            color: Colors.teal,
            title: 'Dose reminder',
            message: 'It is time to take Vitamin D.',
            unread: true,
            actions: true,
          ),
          const _NotificationTile(
            icon: Icons.inventory_2,
            color: Colors.orange,
            title: 'Low stock alert',
            message: 'Insulin has only 5 units remaining.',
            unread: true,
          ),
          const _NotificationTile(
            icon: Icons.event,
            color: Colors.blue,
            title: 'Appointment reminder',
            message: 'Your doctor appointment is tomorrow at 10:00 AM.',
            unread: false,
          ),
          _heading('Earlier'),
          const _NotificationTile(
            icon: Icons.local_fire_department,
            color: Colors.orange,
            title: 'Streak badge earned',
            message: 'Congratulations on completing a 5-day streak!',
            unread: false,
          ),
          const _NotificationTile(
            icon: Icons.warning_amber,
            color: Colors.red,
            title: 'Missed dose alert',
            message: 'You missed your 8:00 PM Metformin dose.',
            unread: true,
          ),
          const _NotificationTile(
            icon: Icons.message_outlined,
            color: Colors.purple,
            title: 'Caregiver message',
            message: 'Your caregiver sent you a new message.',
            unread: false,
          ),
        ],
      ),
    );
  }

  Widget _heading(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
      child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String message;
  final bool unread;
  final bool actions;

  const _NotificationTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.message,
    required this.unread,
    this.actions = false,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: unread
          ? Theme.of(context).colorScheme.primaryContainer
                .withValues(alpha: 0.35)
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: color.withValues(alpha: 0.15),
            child: Icon(icon, color: color),
          ),
          title: Row(
            children: [
              Expanded(child: Text(title)),
              if (unread)
                const Padding(
                  padding: EdgeInsets.only(left: 6),
                  child: Icon(Icons.circle, size: 9, color: Colors.teal),
                ),
            ],
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message),
              if (actions)
                Row(
                  children: [
                    TextButton(onPressed: () {}, child: const Text('Taken')),
                    TextButton(onPressed: () {}, child: const Text('Snooze')),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
