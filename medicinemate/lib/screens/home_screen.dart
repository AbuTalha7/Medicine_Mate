import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/dose_log.dart';
import '../models/medicine.dart';
import '../providers/auth_provider.dart';
import '../providers/dose_provider.dart';
import '../providers/medicine_provider.dart';
import '../services/notification_service.dart';
import '../services/preferences_service.dart';
import 'add_medicine_screen.dart';
import 'medicine_detail_screen.dart';
import '../widgets/medicine_card.dart';
import '../widgets/notification_badge_button.dart';
import '../widgets/state_views.dart';
import '../utils/friendly_errors.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  static const List<Medicine> _sampleMedicines = [
    Medicine(
      name: 'Panadol',
      dosage: '500 mg',
      frequency: 'Twice daily',
      time: '8:00 AM',
      foodInstruction: 'After food',
      remainingStock: 12,
      category: 'Tablet',
    ),
    Medicine(
      name: 'Amoxicillin',
      dosage: '250 mg',
      frequency: 'Three times daily',
      time: '9:00 AM',
      foodInstruction: 'After food',
      remainingStock: 20,
      category: 'Capsule',
    ),
    Medicine(
      name: 'Vitamin D',
      dosage: '1000 IU',
      frequency: 'Once daily',
      time: '1:00 PM',
      foodInstruction: 'With food',
      remainingStock: 30,
      category: 'Tablet',
    ),
    Medicine(
      name: 'Cetirizine',
      dosage: '10 mg',
      frequency: 'Once daily',
      time: '8:00 PM',
      foodInstruction: 'After food',
      remainingStock: 14,
      category: 'Tablet',
    ),
    Medicine(
      name: 'Metformin',
      dosage: '500 mg',
      frequency: 'Twice daily',
      time: '8:30 PM',
      foodInstruction: 'After food',
      remainingStock: 18,
      category: 'Tablet',
    ),
  ];

  bool _isAddingSamples = false;
  bool _remindersOff = false;
  bool _reminderBannerDismissed = false;
  final _searchController = TextEditingController();
  final _preferences = PreferencesService();
  Timer? _debounce;
  String _searchQuery = '';
  String _selectedFilter = 'All';
  MedicineSortOption _sortOption = MedicineSortOption.nameAscending;
  bool _filterPreferenceLoaded = false;
  String? _filterUserId;
  String? _reminderUserId;
  int _filterLoadGeneration = 0;
  int _reminderBannerGeneration = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshReminderBanner());
    }
  }

  Future<void> _refreshReminderBanner() async {
    if (kIsWeb) return;
    final userId = context.read<AuthProvider>().currentUserId;
    final generation = ++_reminderBannerGeneration;
    final enabled = await _preferences.loadDoseRemindersEnabled(userId: userId);
    final service = NotificationService.instance;
    final remindersOff =
        userId != null &&
        enabled &&
        service.isSupported &&
        !await service.areNotificationsEnabled();
    if (!mounted ||
        generation != _reminderBannerGeneration ||
        context.read<AuthProvider>().currentUserId != userId) {
      return;
    }
    if (_remindersOff != remindersOff) {
      setState(() {
        _remindersOff = remindersOff;
        if (!remindersOff) _reminderBannerDismissed = false;
      });
    }
  }

  Future<void> _openNotificationSettings() =>
      NotificationService.instance.openNotificationSettings();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final userId = context.watch<AuthProvider>().currentUserId;
    if (!_filterPreferenceLoaded || _filterUserId != userId) {
      if (_filterPreferenceLoaded) {
        _debounce?.cancel();
        _searchController.clear();
        _searchQuery = '';
      }
      _filterPreferenceLoaded = true;
      _filterUserId = userId;
      _selectedFilter = 'All';
      unawaited(_loadFilterPreference(userId));
    }
    if (_reminderUserId != userId) {
      _reminderUserId = userId;
      _remindersOff = false;
      _reminderBannerDismissed = false;
      unawaited(_refreshReminderBanner());
    }
  }

  Future<void> _loadFilterPreference(String? userId) async {
    final generation = ++_filterLoadGeneration;
    final savedFilter = await _preferences.loadLastFilter(userId: userId);
    if (!mounted ||
        generation != _filterLoadGeneration ||
        context.read<AuthProvider>().currentUserId != userId) {
      return;
    }
    setState(() {
      _selectedFilter = savedFilter;
    });
  }

  Future<void> _saveFilterPreference(String filter) async {
    final userId = context.read<AuthProvider>().currentUserId;
    if (userId == null) return;
    try {
      await _preferences.saveLastFilter(filter, userId: userId);
    } catch (error) {
      debugPrint(
        'Could not save medicine filter preference: ${error.runtimeType}',
      );
    }
  }

  void _onSearchChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() => _searchQuery = _searchController.text);
    });
  }

  void _clearFilters() {
    _debounce?.cancel();
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _selectedFilter = 'All';
    });
    unawaited(_saveFilterPreference('All'));
  }

  void _selectFilter(String filter) {
    setState(() => _selectedFilter = filter);
    unawaited(_saveFilterPreference(filter));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _addSampleMedicines() async {
    setState(() => _isAddingSamples = true);
    try {
      final medicineProvider = context.read<MedicineProvider>();
      for (final medicine in _sampleMedicines) {
        await medicineProvider
            .addMedicine(medicine)
            .timeout(const Duration(seconds: 15));
      }
    } catch (exception) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            savingErrorMessage(exception, itemName: 'sample medicines'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isAddingSamples = false);
    }
  }

  Future<void> _openAddMedicine() async {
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

  Future<bool> _confirmDelete(Medicine medicine) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${medicine.name}?'),
        content: const Text('This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<bool> _deleteMedicine(Medicine medicine) async {
    try {
      final medicineProvider = context.read<MedicineProvider>();
      final doseProvider = context.read<DoseProvider>();
      await medicineProvider.deleteMedicine(medicine.id);
      await doseProvider.load();
      if (!mounted) return true;
      _showDeletedSnackBar(medicine);
      return true;
    } catch (_) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not delete the medicine. Try again.'),
        ),
      );
      return false;
    }
  }

  void _showDeletedSnackBar(Medicine medicine) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('${medicine.name} deleted'),
        action: SnackBarAction(
          label: 'UNDO',
          onPressed: () async {
            try {
              await context.read<MedicineProvider>().addMedicine(medicine);
            } catch (_) {
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Could not restore the medicine. Try again.'),
                ),
              );
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refreshReminderBanner());
    });
    final authProvider = context.watch<AuthProvider>();
    final medicineProvider = context.watch<MedicineProvider>();
    final doseProvider = context.watch<DoseProvider>();
    if (!medicineProvider.isLoading && medicineProvider.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(doseProvider.ensureTodayDoses());
      });
    }
    final filterExists = {
      'All',
      'Low stock',
      ...medicineProvider.categories,
    }.contains(_selectedFilter);
    final selectedFilter =
        !medicineProvider.isLoading &&
            medicineProvider.error == null &&
            !filterExists
        ? 'All'
        : _selectedFilter;
    if (!medicineProvider.isLoading &&
        medicineProvider.error == null &&
        !filterExists &&
        _selectedFilter != 'All') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _selectedFilter == 'All') return;
        setState(() => _selectedFilter = 'All');
        unawaited(_saveFilterPreference('All'));
      });
    }
    final userName = authProvider.currentUser?.name.trim();
    final greetingName = userName == null || userName.isEmpty
        ? 'there'
        : userName;
    final medicineCount = medicineProvider.medicines.length;
    final filteredMedicines = medicineProvider.filtered(
      query: _searchQuery,
      filter: selectedFilter,
      sort: _sortOption,
    );
    final filtersActive =
        _searchQuery.trim().isNotEmpty || selectedFilter != 'All';

    return Scaffold(
      appBar: AppBar(
        title: const Text("Today's Medication"),
        actions: const [NotificationBadgeButton()],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Banner image with greeting text on top
          Stack(
            children: [
              Image.asset(
                'assets/images/banner.png',
                width: double.infinity,
                height: 160,
                fit: BoxFit.cover,
              ),
              Positioned(
                left: 20,
                top: 40,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Good Morning, $greetingName',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '$medicineCount ${medicineCount == 1 ? 'medicine' : 'medicines'} scheduled today',
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          if (!kIsWeb && _remindersOff && !_reminderBannerDismissed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text('Reminders are off. Turn on notifications'),
                      ),
                      TextButton(
                        onPressed: _openNotificationSettings,
                        child: const Text('Turn on notifications'),
                      ),
                      IconButton(
                        tooltip: 'Dismiss reminder notice',
                        onPressed: () =>
                            setState(() => _reminderBannerDismissed = true),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // Streak row
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Icon(Icons.local_fire_department, color: Colors.orange),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    doseProvider.currentStreak == 0
                        ? 'Start your dose streak today'
                        : '${doseProvider.currentStreak}-day streak! Keep it going',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Icon(Icons.emoji_events, color: Colors.amber),
              ],
            ),
          ),
          const SizedBox(height: 16),

          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Schedule',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 6),

          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search medicines',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: _searchController.clear,
                        icon: const Icon(Icons.clear),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                for (final filter in [
                  'All',
                  ...medicineProvider.categories,
                  'Low stock',
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(filter),
                      selected: selectedFilter == filter,
                      onSelected: (_) => _selectFilter(filter),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                if (filtersActive)
                  Expanded(
                    child: Text(
                      'Showing ${filteredMedicines.length} of '
                      '${medicineProvider.medicines.length} medicines',
                    ),
                  )
                else
                  const Spacer(),
                PopupMenuButton<MedicineSortOption>(
                  tooltip: 'Sort medicines',
                  onSelected: (option) => setState(() => _sortOption = option),
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: MedicineSortOption.nameAscending,
                      child: Text('Name A-Z'),
                    ),
                    PopupMenuItem(
                      value: MedicineSortOption.nameDescending,
                      child: Text('Name Z-A'),
                    ),
                    PopupMenuItem(
                      value: MedicineSortOption.lowestStock,
                      child: Text('Lowest stock first'),
                    ),
                  ],
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.sort),
                        SizedBox(width: 4),
                        Text('Sort'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),

          Expanded(
            child: _buildMedicineList(
              medicineProvider,
              doseProvider,
              filteredMedicines,
              filtersActive,
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _openAddMedicine,
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _buildMedicineList(
    MedicineProvider medicineProvider,
    DoseProvider doseProvider,
    List<Medicine> filteredMedicines,
    bool filtersActive,
  ) {
    final children = <Widget>[];
    if (doseProvider.error != null) {
      children.add(
        SizedBox(
          height: 190,
          child: ErrorView(
            message: 'Could not load today\'s doses.',
            onRetry: () => unawaited(doseProvider.ensureTodayDoses()),
          ),
        ),
      );
    }
    if (medicineProvider.isLoading) {
      children.add(
        const SizedBox(
          height: 220,
          child: LoadingView(message: 'Loading medicines'),
        ),
      );
    } else if (medicineProvider.error != null) {
      children.add(
        SizedBox(
          height: 260,
          child: ErrorView(
            message: medicineProvider.friendlyError,
            onRetry: () => unawaited(medicineProvider.load()),
          ),
        ),
      );
    } else if (medicineProvider.medicines.isEmpty) {
      children.add(
        SizedBox(
          height: 250,
          child: EmptyView(
            icon: Icons.medication_outlined,
            title: 'No medicines yet',
            message: 'Add a medicine to start tracking your doses.',
            actionLabel: 'Add medicine',
            onAction: _openAddMedicine,
          ),
        ),
      );
      if (kDebugMode) {
        children.add(
          Center(
            child: OutlinedButton(
              onPressed: _isAddingSamples ? null : _addSampleMedicines,
              child: _isAddingSamples
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Add 5 sample medicines'),
            ),
          ),
        );
      }
    } else if (filteredMedicines.isEmpty) {
      children.add(
        SizedBox(
          height: 220,
          child: EmptyView(
            icon: Icons.search_off,
            title: 'No medicines match',
            message: 'Try a different search or filter.',
            actionLabel: 'Clear filters',
            onAction: _clearFilters,
          ),
        ),
      );
    } else {
      children.addAll(
        filteredMedicines.map((medicine) {
          final doses = doseProvider.dosesForMedicineToday(medicine.id);
          final cards = doses.isEmpty
              ? <Widget>[_medicineCard(medicine, doseProvider)]
              : doses
                    .map(
                      (dose) =>
                          _medicineCard(medicine, doseProvider, dose: dose),
                    )
                    .toList();
          return Column(children: cards);
        }),
      );
    }

    return RefreshIndicator(
      onRefresh: medicineProvider.load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 16),
        children: children,
      ),
    );
  }

  Widget _medicineCard(
    Medicine medicine,
    DoseProvider doseProvider, {
    DoseLog? dose,
  }) {
    return Dismissible(
      key: ValueKey(dose?.id ?? medicine.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: Theme.of(context).colorScheme.error,
        child: Icon(Icons.delete, color: Theme.of(context).colorScheme.onError),
      ),
      confirmDismiss: (_) async {
        if (!await _confirmDelete(medicine)) return false;
        return _deleteMedicine(medicine);
      },
      child: MedicineCard(
        medicineId: medicine.id,
        photoBase64: medicine.photoBase64,
        onTap: () async {
          final deletedMedicine = await Navigator.push<Medicine>(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  MedicineDetailScreen(medicine: medicine, doseLogId: dose?.id),
            ),
          );
          if (deletedMedicine != null && mounted) {
            _showDeletedSnackBar(deletedMedicine);
          }
        },
        name: medicine.name,
        dosage: medicine.dosage,
        frequency: medicine.frequency,
        time: dose == null
            ? medicine.time
            : MaterialLocalizations.of(context)
                  .formatTimeOfDay(TimeOfDay.fromDateTime(dose.scheduledTime)),
        foodInstruction: medicine.foodInstruction,
        remainingStock: medicine.remainingStock,
        lowStockThreshold: medicine.lowStockThreshold,
        doseLog: dose,
        onTaken: doseProvider.markTaken,
        onSkipped: doseProvider.markSkipped,
        onSnoozed: doseProvider.snooze,
        onUndo: doseProvider.undo,
      ),
    );
  }
}
