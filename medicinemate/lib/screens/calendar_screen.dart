import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/dose_log.dart';
import '../providers/dose_provider.dart';
import '../providers/medicine_provider.dart';
import '../utils/dose_stats.dart';
import '../widgets/dose_status_chip.dart';
import '../widgets/state_views.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  late DateTime _today;
  late DateTime _displayedMonth;
  late DateTime _selectedDay;
  bool _ensureStarted = false;

  @override
  void initState() {
    super.initState();
    _today = localDay(DateTime.now());
    _displayedMonth = DateTime(_today.year, _today.month);
    _selectedDay = _today;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ensureStarted) return;
    _ensureStarted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(context.read<DoseProvider>().ensureTodayDoses());
    });
  }

  void _changeMonth(int amount) {
    setState(() {
      _displayedMonth = DateTime(
        _displayedMonth.year,
        _displayedMonth.month + amount,
      );
      _selectedDay = _displayedMonth;
    });
    final firstOfMonth = DateTime(_displayedMonth.year, _displayedMonth.month);
    unawaited(context.read<DoseProvider>().ensureHistoryBefore(firstOfMonth));
  }

  void _goToToday() {
    final today = localDay(DateTime.now());
    setState(() {
      _today = today;
      _displayedMonth = DateTime(today.year, today.month);
      _selectedDay = today;
    });
  }

  @override
  Widget build(BuildContext context) {
    final doses = context.watch<DoseProvider>();
    final medicines = context.watch<MedicineProvider>();

    return Scaffold(
      appBar: AppBar(title: const Text('Medication Calendar')),
      body: doses.isLoading
          ? const LoadingView(message: 'Loading your dose calendar')
          : doses.error != null
          ? ErrorView(
              message: 'Could not load your dose calendar.',
              onRetry: () => unawaited(doses.load()),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _monthHeader(context),
                const SizedBox(height: 16),
                _weekdayRow(),
                const SizedBox(height: 8),
                _calendarGrid(context, doses.history),
                const SizedBox(height: 20),
                Text(
                  'Schedule for ${_selectedDayLabel()}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                _selectedDaySchedule(doses, medicines),
              ],
            ),
    );
  }

  Widget _monthHeader(BuildContext context) {
    return Row(
      children: [
        IconButton(
          onPressed: () => _changeMonth(-1),
          icon: const Icon(Icons.chevron_left),
          tooltip: 'Previous month',
        ),
        Expanded(
          child: Text(
            '${_monthName(_displayedMonth.month)} ${_displayedMonth.year}',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        TextButton(onPressed: _goToToday, child: const Text('Today')),
        IconButton(
          onPressed: () => _changeMonth(1),
          icon: const Icon(Icons.chevron_right),
          tooltip: 'Next month',
        ),
      ],
    );
  }

  Widget _weekdayRow() {
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return Row(
      children: weekdays
          .map(
            (day) => Expanded(
              child: Text(
                day,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _calendarGrid(BuildContext context, List<DoseLog> logs) {
    final firstOfMonth = DateTime(_displayedMonth.year, _displayedMonth.month);
    final offset = firstOfMonth.weekday - DateTime.monday;
    final daysInMonth = DateTime(
      _displayedMonth.year,
      _displayedMonth.month + 1,
      0,
    ).day;
    final cellCount = ((offset + daysInMonth + 6) ~/ 7) * 7;
    final summary = monthSummary(
      logs,
      _displayedMonth.year,
      _displayedMonth.month,
    );

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: cellCount,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 7,
        mainAxisSpacing: 4,
        crossAxisSpacing: 2,
        childAspectRatio: 0.82,
      ),
      itemBuilder: (context, index) {
        final dayNumber = index - offset + 1;
        if (dayNumber < 1 || dayNumber > daysInMonth) {
          return const SizedBox.shrink();
        }

        final day = DateTime(
          _displayedMonth.year,
          _displayedMonth.month,
          dayNumber,
        );
        final isToday = _sameDay(day, _today);
        final isSelected = _sameDay(day, _selectedDay);
        final status = summary[day] ?? DoseDayStatus.none;
        final dotColor = _statusColor(status);
        final colorScheme = Theme.of(context).colorScheme;

        return InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => setState(() => _selectedDay = day),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isToday
                      ? colorScheme.primary
                      : isSelected
                      ? colorScheme.primaryContainer
                      : Colors.transparent,
                  border: isSelected && !isToday
                      ? Border.all(color: colorScheme.primary)
                      : null,
                ),
                child: Text(
                  '$dayNumber',
                  style: TextStyle(
                    color: isToday ? colorScheme.onPrimary : null,
                    fontWeight: isToday || isSelected
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
              ),
              const SizedBox(height: 3),
              if (dotColor != null)
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                )
              else
                const SizedBox(width: 6, height: 6),
            ],
          ),
        );
      },
    );
  }

  Widget _selectedDaySchedule(DoseProvider doses, MedicineProvider medicines) {
    final logs = logsForDay(doses.history, _selectedDay)
      ..sort(
        (first, second) => first.scheduledTime.compareTo(second.scheduledTime),
      );
    if (logs.isEmpty) {
      return const EmptyView(
        icon: Icons.event_available_outlined,
        title: 'No doses scheduled',
        message: 'There are no recorded doses for this day.',
      );
    }

    return Column(
      children: logs.map((log) {
        final medicine = medicines.findById(log.medicineId);
        final time = MaterialLocalizations.of(
          context,
        ).formatTimeOfDay(TimeOfDay.fromDateTime(log.scheduledTime.toLocal()));
        return Card(
          child: ListTile(
            leading: Text(
              time,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            title: Text(medicine?.name ?? 'Medicine'),
            subtitle: medicine == null ? null : Text(medicine.dosage),
            trailing: DoseStatusChip(status: log.status),
          ),
        );
      }).toList(),
    );
  }

  String _selectedDayLabel() {
    if (_sameDay(_selectedDay, _today)) return 'Today';
    return '${_monthName(_selectedDay.month)} ${_selectedDay.day}';
  }

  static Color? _statusColor(DoseDayStatus status) => switch (status) {
    DoseDayStatus.allTaken => Colors.green,
    DoseDayStatus.someMissed => Colors.red,
    DoseDayStatus.someSkipped => Colors.orange,
    DoseDayStatus.upcoming => Colors.grey,
    DoseDayStatus.none => null,
  };

  static bool _sameDay(DateTime first, DateTime second) =>
      first.year == second.year &&
      first.month == second.month &&
      first.day == second.day;

  static String _monthName(int month) => const [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ][month - 1];
}
