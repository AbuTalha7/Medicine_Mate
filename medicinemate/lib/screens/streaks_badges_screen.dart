import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/dose_log.dart';
import '../providers/dose_provider.dart';
import '../utils/dose_stats.dart';
import '../widgets/badge_tile.dart';
import '../widgets/state_views.dart';

class _Badge {
  final String name;
  final String requirement;
  final IconData icon;
  final bool unlocked;

  const _Badge({
    required this.name,
    required this.requirement,
    required this.icon,
    required this.unlocked,
  });
}

class StreaksBadgesScreen extends StatelessWidget {
  const StreaksBadgesScreen({super.key});

  void _showBadge(
    BuildContext context, {
    required String name,
    required String requirement,
    required bool unlocked,
  }) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(name),
        content: Text(
          '${unlocked ? 'Unlocked' : 'Locked'}\n\nHow to earn it: $requirement',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final doses = context.watch<DoseProvider>();
    if (doses.isLoading) {
      return const Scaffold(
        appBar: _StreakAppBar(),
        body: LoadingView(message: 'Loading your streaks and badges'),
      );
    }
    if (doses.error != null) {
      return Scaffold(
        appBar: const _StreakAppBar(),
        body: ErrorView(
          message: 'Could not load your streaks and badges.',
          onRetry: () => doses.load(),
        ),
      );
    }

    final current = doses.currentStreak;
    final longest = doses.longestStreak;
    final points = doses.points;
    final badges = _badges(points, current);
    final nextBadge = _nextBadge(points, current);

    return Scaffold(
      appBar: const _StreakAppBar(),
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _streakHero(context, current, longest),
            _weekSection(context, doses.history),
            _progressSection(context, nextBadge, current, points),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 20, 16, 8),
              child: Text(
                'Badges',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
            ),
            _badgesGrid(context, badges),
            _familyComingSoon(context),
          ],
        ),
      ),
    );
  }

  Widget _streakHero(BuildContext context, int current, int longest) {
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(24),
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1F7A8C), Color(0xFF4DB6AC)],
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.local_fire_department,
            color: Colors.white,
            size: 54,
          ),
          Text(
            '$current',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 64,
              fontWeight: FontWeight.bold,
            ),
          ),
          const Text(
            'day streak',
            style: TextStyle(color: Colors.white, fontSize: 18),
          ),
          const SizedBox(height: 10),
          Text(
            'Longest streak: $longest ${longest == 1 ? 'day' : 'days'}',
            style: const TextStyle(color: Colors.white),
          ),
        ],
      ),
    );
  }

  Widget _weekSection(BuildContext context, List<DoseLog> logs) {
    final today = localDay(DateTime.now());
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: List.generate(7, (index) {
          final day = DateTime(today.year, today.month, today.day - 6 + index);
          final counts = statusCountsForDay(logs, day);
          final color = _dayColor(counts);
          return Column(
            children: [
              Text(_weekday(day.weekday), style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 6),
              CircleAvatar(
                radius: 17,
                backgroundColor: color,
                child:
                    counts.completed > 0 &&
                        counts.completed == counts.taken &&
                        counts.upcoming == 0
                    ? const Icon(Icons.check, color: Colors.white, size: 17)
                    : null,
              ),
            ],
          );
        }),
      ),
    );
  }

  Widget _progressSection(
    BuildContext context,
    _Badge? nextBadge,
    int currentStreak,
    int points,
  ) {
    if (nextBadge == null) {
      return Card(
        margin: const EdgeInsets.fromLTRB(16, 20, 16, 0),
        child: const ListTile(
          title: Text('All badges unlocked!'),
          subtitle: Text('Keep up your dose routine.'),
        ),
      );
    }

    final firstDose = nextBadge.name == 'First Dose';
    final goal = switch (nextBadge.name) {
      'First Dose' => 1,
      '3-Day Streak' => 3,
      'Perfect Week' => 7,
      '30-Day Streak' => 30,
      '90-Day Streak' => 90,
      _ => 1,
    };
    final progress = (firstDose ? points ~/ 10 : currentStreak) / goal;
    final current = firstDose ? (points ~/ 10).clamp(0, goal) : currentStreak;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Next badge: ${nextBadge.name}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: progress.clamp(0.0, 1.0).toDouble(),
              minHeight: 8,
              borderRadius: BorderRadius.circular(8),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  firstDose
                      ? '$current of 1 taken doses'
                      : '$current of $goal days',
                ),
                Text('$points points'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _badgesGrid(BuildContext context, List<_Badge> badges) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
        childAspectRatio: 0.82,
        children: badges
            .map(
              (badge) => BadgeTile(
                name: badge.name,
                requirement: badge.requirement,
                icon: badge.icon,
                unlocked: badge.unlocked,
                onTap: () => _showBadge(
                  context,
                  name: badge.name,
                  requirement: badge.requirement,
                  unlocked: badge.unlocked,
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  Widget _familyComingSoon(BuildContext context) {
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: ListTile(
        leading: Icon(
          Icons.leaderboard_outlined,
          color: Theme.of(context).colorScheme.primary,
        ),
        title: const Text('Family leaderboard: coming soon'),
      ),
    );
  }

  List<_Badge> _badges(int points, int streak) => [
    _Badge(
      name: 'First Dose',
      requirement: 'Take your first dose',
      icon: Icons.medication,
      unlocked: points >= 10,
    ),
    _Badge(
      name: '3-Day Streak',
      requirement: 'Stay consistent for 3 days',
      icon: Icons.local_fire_department,
      unlocked: streak >= 3,
    ),
    _Badge(
      name: 'Perfect Week',
      requirement: 'Stay consistent for 7 days',
      icon: Icons.star,
      unlocked: streak >= 7,
    ),
    _Badge(
      name: '30-Day Streak',
      requirement: 'Stay consistent for 30 days',
      icon: Icons.workspace_premium,
      unlocked: streak >= 30,
    ),
    _Badge(
      name: '90-Day Streak',
      requirement: 'Stay consistent for 90 days',
      icon: Icons.emoji_events,
      unlocked: streak >= 90,
    ),
  ];

  _Badge? _nextBadge(int points, int streak) {
    final badges = _badges(points, streak);
    for (final badge in badges) {
      if (!badge.unlocked) return badge;
    }
    return null;
  }

  static Color _dayColor(DoseStatusCounts counts) {
    if (counts.missed > 0) return Colors.red;
    if (counts.skipped > 0) return Colors.orange;
    if (counts.completed > 0 &&
        counts.taken == counts.completed &&
        counts.upcoming == 0) {
      return Colors.green;
    }
    return Colors.grey.withValues(alpha: 0.18);
  }

  static String _weekday(int weekday) =>
      const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][weekday - 1];
}

class _StreakAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _StreakAppBar();

  @override
  Widget build(BuildContext context) =>
      AppBar(title: const Text('Streaks & Badges'));

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);
}
