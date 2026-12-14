import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/medicine.dart';
import '../providers/medicine_provider.dart';
import '../widgets/stock_card.dart';
import '../widgets/state_views.dart';
import 'add_medicine_screen.dart';
import 'medicine_detail_screen.dart';
import 'refill_history_screen.dart';

class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  String _searchQuery = '';
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refill(Medicine medicine) async {
    final quantityController = TextEditingController();
    final pharmacyController = TextEditingController();
    final refill = await showDialog<(int, String)>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Refill ${medicine.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: quantityController,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Quantity to add'),
            ),
            TextField(
              controller: pharmacyController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Pharmacy (optional)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final quantity = int.tryParse(quantityController.text.trim());
              if (quantity != null && quantity > 0) {
                Navigator.pop(context, (
                  quantity,
                  pharmacyController.text.trim(),
                ));
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    quantityController.dispose();
    pharmacyController.dispose();
    if (refill == null || !mounted) return;

    final provider = context.read<MedicineProvider>();
    final refillId = provider.newRefillId();
    await _saveRefill(
      provider: provider,
      medicine: medicine,
      quantity: refill.$1,
      pharmacy: refill.$2,
      refillId: refillId,
    );
  }

  Future<void> _saveRefill({
    required MedicineProvider provider,
    required Medicine medicine,
    required int quantity,
    required String pharmacy,
    required String refillId,
  }) async {
    try {
      await provider.refill(
        medicineId: medicine.id,
        quantity: quantity,
        pharmacy: pharmacy,
        refillId: refillId,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Refill recorded.')));
    } on FirebaseException catch (exception) {
      if (!mounted) return;
      _showRefillFailure(
        provider: provider,
        medicine: medicine,
        quantity: quantity,
        pharmacy: pharmacy,
        refillId: refillId,
        message: exception.message ?? 'Could not save this refill.',
        canRetry: true,
      );
    } on StateError {
      if (!mounted) return;
      _showRefillFailure(
        provider: provider,
        medicine: medicine,
        quantity: quantity,
        pharmacy: pharmacy,
        refillId: refillId,
        message: 'This medicine is no longer available. Refresh inventory.',
        canRetry: false,
      );
    } on ArgumentError catch (error) {
      if (!mounted) return;
      _showRefillFailure(
        provider: provider,
        medicine: medicine,
        quantity: quantity,
        pharmacy: pharmacy,
        refillId: refillId,
        message: error.message?.toString() ?? 'Check the refill details.',
        canRetry: false,
      );
    } catch (error) {
      debugPrint('Saving refill failed: ${error.runtimeType}');
      if (!mounted) return;
      _showRefillFailure(
        provider: provider,
        medicine: medicine,
        quantity: quantity,
        pharmacy: pharmacy,
        refillId: refillId,
        message: 'Could not save this refill. Please try again.',
        canRetry: true,
      );
    }
  }

  void _showRefillFailure({
    required MedicineProvider provider,
    required Medicine medicine,
    required int quantity,
    required String pharmacy,
    required String refillId,
    required String message,
    required bool canRetry,
  }) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action: canRetry
            ? SnackBarAction(
                label: 'RETRY',
                onPressed: () => unawaited(
                  _saveRefill(
                    provider: provider,
                    medicine: medicine,
                    quantity: quantity,
                    pharmacy: pharmacy,
                    refillId: refillId,
                  ),
                ),
              )
            : null,
      ),
    );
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

  Future<void> _deleteMedicine(Medicine medicine) async {
    if (!await _confirmDelete(medicine) || !mounted) return;

    try {
      await context.read<MedicineProvider>().deleteMedicine(medicine.id);
      if (!mounted) return;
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
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not delete the medicine. Try again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Inventory'),
        actions: [
          IconButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const RefillHistoryScreen()),
              );
            },
            icon: const Icon(Icons.history),
            tooltip: 'Refill History',
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: TextField(
              controller: _searchController,
              onChanged: (value) => setState(() => _searchQuery = value.trim()),
              decoration: InputDecoration(
                hintText: 'Search medicines',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                        icon: const Icon(Icons.clear),
                      ),
                filled: true,
                fillColor: Theme.of(context).colorScheme.surface,
              ),
            ),
          ),
          Expanded(
            child: Consumer<MedicineProvider>(
              builder: (context, provider, _) {
                final medicines = provider.filtered(query: _searchQuery);
                final lowStockCount = provider.lowStockMedicines.length;
                final outOfStockCount = provider.medicines
                    .where((medicine) => medicine.remainingStock == 0)
                    .length;
                final children = <Widget>[
                  Row(
                    children: [
                      Expanded(
                        child: _SummaryCard(
                          value: '${provider.medicines.length}',
                          label: 'Total medicines',
                        ),
                      ),
                      Expanded(
                        child: _SummaryCard(
                          value: '$lowStockCount',
                          label: 'Low stock',
                        ),
                      ),
                      Expanded(
                        child: _SummaryCard(
                          value: '$outOfStockCount',
                          label: 'Out of stock',
                        ),
                      ),
                    ],
                  ),
                ];

                if (provider.isLoading) {
                  children.add(
                    const SizedBox(
                      height: 240,
                      child: LoadingView(message: 'Loading medicines'),
                    ),
                  );
                } else if (provider.error != null) {
                  children.add(
                    SizedBox(
                      height: 250,
                      child: ErrorView(
                        message: provider.friendlyError,
                        onRetry: () => provider.load(),
                      ),
                    ),
                  );
                } else if (provider.medicines.isEmpty) {
                  children.add(
                    SizedBox(
                      height: 270,
                      child: EmptyView(
                        icon: Icons.medication_outlined,
                        title: 'No medicines yet',
                        message: 'Add a medicine to see your stock and refill status.',
                        actionLabel: 'Add medicine',
                        onAction: _openAddMedicine,
                      ),
                    ),
                  );
                } else if (medicines.isEmpty) {
                  children.add(
                    SizedBox(
                      height: 220,
                      child: EmptyView(
                        icon: Icons.search_off,
                        title: 'No medicines match',
                        message: 'Try a different search.',
                        actionLabel: 'Clear search',
                        onAction: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      ),
                    ),
                  );
                } else {
                  children.addAll(
                    medicines.map(
                      (medicine) => StockCard(
                        onTap: () async {
                          final provider = context.read<MedicineProvider>();
                          final messenger = ScaffoldMessenger.of(context);
                          final deletedMedicine =
                              await Navigator.push<Medicine>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      MedicineDetailScreen(medicine: medicine),
                                ),
                              );
                          if (deletedMedicine != null && mounted) {
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  '${deletedMedicine.name} deleted',
                                ),
                                action: SnackBarAction(
                                  label: 'UNDO',
                                  onPressed: () async {
                                    try {
                                      await provider.addMedicine(
                                        deletedMedicine,
                                      );
                                    } catch (_) {
                                      if (!mounted) return;
                                      messenger.showSnackBar(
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
                          }
                        },
                        name: medicine.name,
                        dosage: medicine.dosage,
                        tabletsLeft: medicine.remainingStock,
                        daysLeft:
                            '${medicine.remainingStock} of ${medicine.totalStock} units',
                        stockLevel: medicine.totalStock == 0
                            ? 0
                            : (medicine.remainingStock / medicine.totalStock)
                                  .clamp(0, 1)
                                  .toDouble(),
                        lowStock:
                            medicine.remainingStock <=
                            medicine.lowStockThreshold,
                        onRefill: () => _refill(medicine),
                        onDelete: () => _deleteMedicine(medicine),
                        photoBase64: medicine.photoBase64,
                      ),
                    ),
                  );
                }
                return RefreshIndicator(
                  onRefresh: provider.load,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.only(top: 8, bottom: 88),
                    children: children,
                  ),
                );
              },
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
}

class _SummaryCard extends StatelessWidget {
  final String value;
  final String label;

  const _SummaryCard({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 3),
        child: Column(
          children: [
            Text(
              value,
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
