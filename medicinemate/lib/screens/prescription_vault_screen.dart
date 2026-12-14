import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/prescription.dart';
import '../providers/prescription_provider.dart';
import '../widgets/state_views.dart';
import 'add_prescription_screen.dart';
import 'prescription_detail_screen.dart';

class PrescriptionVaultScreen extends StatefulWidget {
  const PrescriptionVaultScreen({super.key});

  @override
  State<PrescriptionVaultScreen> createState() =>
      _PrescriptionVaultScreenState();
}

class _PrescriptionVaultScreenState extends State<PrescriptionVaultScreen> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _addPrescription() async {
    final provider = context.read<PrescriptionProvider>();
    final prescription = await Navigator.push<Prescription>(
      context,
      MaterialPageRoute(
        builder: (_) => AddPrescriptionScreen(
          onSave: (record, photo) => provider.add(
            record,
            fullImageBase64: photo?.fullImageBase64,
            uploadBytes: photo?.bytes,
            contentType: photo?.contentType,
          ),
        ),
      ),
    );
    if (!mounted || prescription == null) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Prescription saved.')));
  }

  Future<void> _editPrescription(Prescription prescription) async {
    final provider = context.read<PrescriptionProvider>();
    final updated = await Navigator.push<Prescription>(
      context,
      MaterialPageRoute(
        builder: (_) => AddPrescriptionScreen(
          prescription: prescription,
          onSave: (record, photo) => provider.update(
            record,
            fullImageBase64: photo?.fullImageBase64,
            uploadBytes: photo?.bytes,
            contentType: photo?.contentType,
          ),
        ),
      ),
    );
    if (!mounted || updated == null) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Prescription updated.')));
  }

  void _openPrescription(Prescription prescription) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => PrescriptionDetailScreen(prescription: prescription),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Prescription Vault')),
      body: Consumer<PrescriptionProvider>(
        builder: (context, provider, _) {
          final records = provider.search(_query);
          Widget content;
          if (provider.isLoading) {
            content = const SizedBox(
              height: 360,
              child: LoadingView(message: 'Loading prescriptions'),
            );
          } else if (provider.error != null) {
            content = SizedBox(
              height: 360,
              child: ErrorView(
                message: provider.friendlyError,
                onRetry: provider.load,
              ),
            );
          } else if (provider.prescriptions.isEmpty) {
            content = const SizedBox(
              height: 360,
              child: EmptyView(
                icon: Icons.description_outlined,
                title: 'No prescriptions yet',
                message: 'Add your first one',
              ),
            );
          } else if (records.isEmpty) {
            content = const SizedBox(
              height: 300,
              child: EmptyView(
                icon: Icons.search_off,
                title: 'No matching prescriptions',
                message: 'Try a different title, doctor or note.',
              ),
            );
          } else {
            content = Column(
              children: records
                  .map(
                    (prescription) => _PrescriptionTile(
                      prescription: prescription,
                      thumbnail: provider.thumbnailBytes(prescription),
                      onTap: () => _openPrescription(prescription),
                      onEdit: () => _editPrescription(prescription),
                    ),
                  )
                  .toList(),
            );
          }

          return RefreshIndicator(
            onRefresh: provider.load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
              children: [
                TextField(
                  controller: _searchController,
                  onChanged: (value) => setState(() => _query = value),
                  decoration: InputDecoration(
                    hintText: 'Search title, doctor or notes',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _query = '');
                            },
                            icon: const Icon(Icons.clear),
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                content,
              ],
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addPrescription,
        icon: const Icon(Icons.add),
        label: const Text('Add Prescription'),
      ),
    );
  }
}

class _PrescriptionTile extends StatelessWidget {
  final Prescription prescription;
  final List<int>? thumbnail;
  final VoidCallback onTap;
  final VoidCallback onEdit;

  const _PrescriptionTile({
    required this.prescription,
    required this.thumbnail,
    required this.onTap,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final date = MaterialLocalizations.of(context)
        .formatMediumDate(prescription.date.toLocal());
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        onTap: onTap,
        leading: SizedBox(
          width: 56,
          height: 64,
          child: thumbnail == null
              ? Icon(
                  Icons.description_outlined,
                  size: 38,
                  color: Theme.of(context).colorScheme.primary,
                )
              : ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.memory(
                    Uint8List.fromList(thumbnail!),
                    fit: BoxFit.cover,
                  ),
                ),
        ),
        title: Text(
          prescription.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          [
            if (prescription.doctorName.trim().isNotEmpty)
              prescription.doctorName.trim(),
            date,
          ].join(' • '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: PopupMenuButton<String>(
          onSelected: (value) {
            if (value == 'edit') onEdit();
            if (value == 'open') onTap();
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'open', child: Text('Open')),
            PopupMenuItem(value: 'edit', child: Text('Edit')),
          ],
        ),
      ),
    );
  }
}
