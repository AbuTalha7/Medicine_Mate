import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/dose_log.dart';
import '../models/medicine.dart';
import '../providers/auth_provider.dart';
import '../providers/dose_provider.dart';
import '../providers/medicine_provider.dart';
import '../widgets/medicine_card.dart';
import '../widgets/notification_badge_button.dart';
import 'add_medicine_screen.dart';
import 'appointments_screen.dart';
import 'analytics_screen.dart';
import 'history_screen.dart';
import 'home_screen.dart';
import 'medicine_detail_screen.dart';
import 'family_group_dashboard_screen.dart';
import 'sos_screen.dart';
import 'streaks_badges_screen.dart';
import 'ai_assistant_screen.dart';
import 'scanner_screen.dart';
import '../widgets/round_bot_fab.dart';
import '../widgets/state_views.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  void _openScreen(BuildContext context, Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  Future<void> _openAddMedicine(BuildContext context) async {
    await Navigator.push<Medicine>(
      context,
      MaterialPageRoute(
        builder: (_) => AddMedicineScreen(
          onSave: (medicine) =>
              context.read<MedicineProvider>().addMedicine(medicine),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final medicineProvider = context.watch<MedicineProvider>();
    final doseProvider = context.watch<DoseProvider>();
    if (!medicineProvider.isLoading && medicineProvider.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          unawaited(doseProvider.ensureTodayDoses());
        }
      });
    }
    final nextDoseLog = doseProvider.nextUpcomingDose;
    final nextMedicine = nextDoseLog == null
        ? null
        : medicineProvider.findById(nextDoseLog.medicineId);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
        actions: const [NotificationBadgeButton()],
      ),
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 112),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _greetingBanner(context),
                const SizedBox(height: 20),
                _summaryRow(
                  context,
                  medicineProvider,
                  doseProvider,
                  nextDoseLog,
                ),
                const SizedBox(height: 20),
                InkWell(
                  onTap: () =>
                      _openScreen(context, const StreaksBadgesScreen()),
                  child: _streakCard(context, doseProvider),
                ),
                _sectionHeader(
                  context,
                  title: 'Next Dose',
                  action: 'See all',
                  onAction: () => _openScreen(context, const HomeScreen()),
                ),
                if (doseProvider.isLoading)
                  const SizedBox(
                    height: 190,
                    child: LoadingView(message: 'Loading today\'s doses'),
                  )
                else if (doseProvider.error != null)
                  SizedBox(
                    height: 220,
                    child: ErrorView(
                      message: 'Could not load today\'s doses.',
                      onRetry: () => unawaited(doseProvider.ensureTodayDoses()),
                    ),
                  )
                else if (medicineProvider.isLoading)
                  const SizedBox(
                    height: 190,
                    child: LoadingView(message: 'Loading medicines'),
                  )
                else if (medicineProvider.error != null)
                  SizedBox(
                    height: 220,
                    child: ErrorView(
                      message: medicineProvider.friendlyError,
                      onRetry: () => medicineProvider.load(),
                    ),
                  )
                else if (nextDoseLog != null && nextMedicine != null)
                  MedicineCard(
                    medicineId: nextMedicine.id,
                    photoBase64: nextMedicine.photoBase64,
                    onTap: () async {
                      final deletedMedicine = await Navigator.push<Medicine>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => MedicineDetailScreen(
                            medicine: nextMedicine,
                            doseLogId: nextDoseLog.id,
                          ),
                        ),
                      );
                      if (deletedMedicine == null || !context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('${deletedMedicine.name} deleted'),
                          action: SnackBarAction(
                            label: 'UNDO',
                            onPressed: () async {
                              try {
                                await context
                                    .read<MedicineProvider>()
                                    .addMedicine(deletedMedicine);
                              } catch (_) {
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Could not restore the medicine. '
                                      'Try again.',
                                    ),
                                  ),
                                );
                              }
                            },
                          ),
                        ),
                      );
                    },
                    name: nextMedicine.name,
                    dosage: nextMedicine.dosage,
                    frequency: nextMedicine.frequency,
                    time: MaterialLocalizations.of(context).formatTimeOfDay(
                      TimeOfDay.fromDateTime(nextDoseLog.scheduledTime),
                    ),
                    foodInstruction: nextMedicine.foodInstruction,
                    remainingStock: nextMedicine.remainingStock,
                    lowStockThreshold: nextMedicine.lowStockThreshold,
                    doseLog: nextDoseLog,
                    onTaken: doseProvider.markTaken,
                    onSkipped: doseProvider.markSkipped,
                    onSnoozed: doseProvider.snooze,
                    onUndo: doseProvider.undo,
                  )
                else
                  SizedBox(
                    height: 230,
                    child: EmptyView(
                      icon: Icons.medication_outlined,
                      title: medicineProvider.medicines.isEmpty
                          ? 'No medicines yet'
                          : 'No next dose available',
                      message: medicineProvider.medicines.isEmpty
                          ? 'Add a medicine to see your upcoming dose here.'
                          : 'Your medicines do not have a valid dose time yet.',
                      actionLabel: medicineProvider.medicines.isEmpty
                          ? 'Add medicine'
                          : null,
                      onAction: medicineProvider.medicines.isEmpty
                          ? () => _openAddMedicine(context)
                          : null,
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () => _openScreen(context, const SosScreen()),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.error,
                        foregroundColor: Theme.of(context).colorScheme.onError,
                      ),
                      icon: const Icon(Icons.sos),
                      label: const Text('Emergency SOS'),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                _quickActions(context),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: () =>
                            _openScreen(context, const HistoryScreen()),
                        child: const Text('View history'),
                      ),
                      TextButton(
                        onPressed: () =>
                            _openScreen(context, const AnalyticsScreen()),
                        child: const Text('View analytics'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Positioned(right: 14, bottom: 20, child: const RoundBotFab()),
        ],
      ),
    );
  }

  Widget _greetingBanner(BuildContext context) {
    final name = context.select<AuthProvider, String>(
      (provider) => provider.currentUser?.name ?? 'there',
    );
    final medicineCount = context.select<MedicineProvider, int>(
      (provider) => provider.medicines.length,
    );
    return Container(
      height: 180,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(20)),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset('assets/images/banner.png', fit: BoxFit.cover),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.black.withValues(alpha: 0.6),
                  Colors.transparent,
                ],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Good morning,',
                    style: TextStyle(color: Colors.white70, fontSize: 15),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    name,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'You have $medicineCount medicines in your plan',
                    style: TextStyle(color: Colors.white70),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryRow(
    BuildContext context,
    MedicineProvider medicineProvider,
    DoseProvider doseProvider,
    DoseLog? nextDose,
  ) {
    final nextDoseValue =
        medicineProvider.isLoading ||
            medicineProvider.error != null ||
            doseProvider.error != null
        ? '--'
        : nextDose == null
        ? '--'
        : MaterialLocalizations.of(context)
              .formatTimeOfDay(TimeOfDay.fromDateTime(nextDose.scheduledTime));
    final takenValue = doseProvider.isLoading || doseProvider.error != null
        ? '--'
        : '${doseProvider.todayTakenCount}/${doseProvider.todayTotalCount}';

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        Expanded(
          child: _SummaryCard(value: takenValue, label: 'Taken'),
        ),
        Expanded(
          child: _SummaryCard(value: nextDoseValue, label: 'Next dose'),
        ),
        Expanded(
          child: _SummaryCard(
            value: medicineProvider.isLoading || medicineProvider.error != null
                ? '--'
                : '${medicineProvider.lowStockMedicines.length}',
            label: 'Low stock',
          ),
        ),
      ],
    );
  }

  Widget _streakCard(BuildContext context, DoseProvider doseProvider) {
    final primary = Theme.of(context).colorScheme.primary;
    final weeklyAdherence = doseProvider.weeklyAdherence;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.local_fire_department,
                  color: Theme.of(context).colorScheme.tertiary,
                ),
                const SizedBox(width: 8),
                Text(
                  doseProvider.currentStreak == 0
                      ? 'No streak yet'
                      : '${doseProvider.currentStreak}-day streak',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(
                7,
                (index) => CircleAvatar(
                  radius: 13,
                  backgroundColor: weeklyAdherence[index] == 1
                      ? primary
                      : primary.withValues(alpha: 0.15),
                ),
              ),
            ),
            const SizedBox(height: 10),
            const Text('Last 7 days'),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(
    BuildContext context, {
    required String title,
    required String action,
    required VoidCallback onAction,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 8, 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          TextButton(onPressed: onAction, child: Text(action)),
        ],
      ),
    );
  }

  Widget _quickActions(BuildContext context) {
    const actions = [
      (Icons.add_circle_outline, 'Add Medicine'),
      (Icons.qr_code_scanner, 'Scan'),
      (Icons.event, 'Appointments'),
      (Icons.auto_awesome, 'AI Assistant'),
      (Icons.family_restroom, 'Family'),
    ];

    return Wrap(
      alignment: WrapAlignment.spaceEvenly,
      runSpacing: 16,
      children: actions
          .map(
            (action) => _QuickAction(
              icon: action.$1,
              label: action.$2,
              onTap: action.$2 == 'Add Medicine'
                  ? () => _openAddMedicine(context)
                  : action.$2 == 'Scan'
                  ? () => _openScreen(context, const ScannerScreen())
                  : action.$2 == 'Appointments'
                  ? () => _openScreen(context, const AppointmentsScreen())
                  : action.$2 == 'AI Assistant'
                  ? () => _openScreen(context, const AiAssistantScreen())
                  : action.$2 == 'Family'
                  ? () =>
                        _openScreen(context, const FamilyGroupDashboardScreen())
                  : null,
            ),
          )
          .toList(),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final String value;
  final String label;

  const _SummaryCard({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 4),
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

class _QuickAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const _QuickAction({required this.icon, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 78,
        child: Column(
          children: [
            Icon(icon, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}
