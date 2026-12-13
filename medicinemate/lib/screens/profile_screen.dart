import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../providers/dose_provider.dart';
import '../providers/medicine_provider.dart';
import '../utils/friendly_errors.dart';
import '../utils/dose_stats.dart';
import '../widgets/state_views.dart';
import 'caregiver_management_screen.dart';
import 'notifications_screen.dart';
import 'prescription_vault_screen.dart';
import 'settings_screen.dart';
import 'streaks_badges_screen.dart';
import 'edit_profile_screen.dart';
import 'help_screen.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  Future<void> _logout(BuildContext context) async {
    await context.read<AuthProvider>().logout();
  }

  void _editProfile(BuildContext context) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => const EditProfileScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Consumer<AuthProvider>(
            builder: (context, auth, _) {
              if (!auth.profileLoaded && auth.profileError == null) {
                return const SizedBox(
                  height: 220,
                  child: LoadingView(message: 'Loading your profile'),
                );
              }
              if (auth.profileError != null) {
                return SizedBox(
                  height: 250,
                  child: ErrorView(
                    message: loadingErrorMessage(
                      auth.profileError,
                      itemName: 'profile',
                    ),
                    onRetry: () async {
                      await auth.retryProfileLoad();
                    },
                  ),
                );
              }
              final profile = auth.currentUser;
              if (profile == null || profile.name.trim().isEmpty) {
                return SizedBox(
                  height: 220,
                  child: EmptyView(
                    icon: Icons.person_off_outlined,
                    title: 'Profile name unavailable',
                    message: 'Your profile details could not be found.',
                    actionLabel: 'Retry',
                    onAction: () async {
                      await auth.retryProfileLoad();
                    },
                  ),
                );
              }
              return Container(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer.withValues(alpha: 0.55),
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(28),
                  ),
                ),
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 48,
                      backgroundColor: colorScheme.surface,
                      child: Icon(
                        Icons.person,
                        size: 52,
                        color: colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      profile.name,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      profile.email,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () => _editProfile(context),
                      icon: const Icon(Icons.edit),
                      label: const Text('Edit Profile'),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          Consumer2<MedicineProvider, DoseProvider>(
            builder: (context, medicines, doses, _) {
              final now = localDay(DateTime.now());
              final weekStart = DateTime(now.year, now.month, now.day - 6);
              final loading = medicines.isLoading || doses.isLoading;
              final unavailable =
                  medicines.error != null || doses.error != null;
              final streak = doses.currentStreak;
              final adherence = adherencePercent(doses.history, weekStart, now);
              return Row(
                children: [
                  Expanded(
                    child: _StatCard(
                      label: 'Medicines',
                      value: loading || unavailable
                          ? '--'
                          : '${medicines.medicines.length}',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _StatCard(
                      label: 'Streak',
                      value: loading || unavailable ? '--' : '$streak days',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _StatCard(
                      label: 'Adherence',
                      value: loading || unavailable
                          ? '--'
                          : '${(adherence * 100).round()}%',
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 20),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              'Account & support',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          Card(
            child: Column(
              children: [
                _profileTile(
                  icon: Icons.person_outline,
                  title: 'Personal Information',
                  onTap: () => _editProfile(context),
                ),
                _profileTile(
                  icon: Icons.people_outline,
                  title: 'Caregivers',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const CaregiverManagementScreen(),
                      ),
                    );
                  },
                ),
                _profileTile(
                  icon: Icons.folder_copy_outlined,
                  title: 'Prescription Vault',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const PrescriptionVaultScreen(),
                      ),
                    );
                  },
                ),
                _profileTile(
                  icon: Icons.notifications_none,
                  title: 'Notifications',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const NotificationsScreen(),
                      ),
                    );
                  },
                ),
                _profileTile(
                  icon: Icons.emoji_events_outlined,
                  title: 'Streaks & Badges',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const StreaksBadgesScreen(),
                      ),
                    );
                  },
                ),
                _profileTile(
                  icon: Icons.settings_outlined,
                  title: 'Settings',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const SettingsScreen()),
                    );
                  },
                ),
                _profileTile(
                  icon: Icons.help_outline,
                  title: 'Help & Support',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const HelpScreen(),
                      ),
                    );
                  },
                ),
                _profileTile(
                  icon: Icons.logout,
                  title: 'Logout',
                  iconColor: colorScheme.error,
                  textColor: colorScheme.error,
                  onTap: () => _logout(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _profileTile({
    required IconData icon,
    required String title,
    VoidCallback? onTap,
    Color? iconColor,
    Color? textColor,
  }) {
    return ListTile(
      leading: Icon(icon, color: iconColor),
      title: Text(title, style: TextStyle(color: textColor)),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;

  const _StatCard({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
        child: Column(
          children: [
            Text(
              value,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(label, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
