import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/medicine.dart';
import '../models/prescription.dart';
import '../providers/medicine_provider.dart';
import '../providers/prescription_provider.dart';
import '../utils/friendly_errors.dart';
import '../utils/medicine_photo_utils.dart';
import 'add_prescription_screen.dart';
import 'medicine_detail_screen.dart';

class PrescriptionDetailScreen extends StatefulWidget {
  final Prescription prescription;

  const PrescriptionDetailScreen({super.key, required this.prescription});

  @override
  State<PrescriptionDetailScreen> createState() =>
      _PrescriptionDetailScreenState();
}

class _PrescriptionDetailScreenState extends State<PrescriptionDetailScreen> {
  late Prescription _prescription;
  Future<String?>? _imageFuture;

  @override
  void initState() {
    super.initState();
    _prescription = widget.prescription;
  }

  Future<String?> _loadImage() {
    final existing = _imageFuture;
    if (existing != null) return existing;
    final provider = context.read<PrescriptionProvider>();
    final future = () async {
      try {
        await provider.migrateLegacyImage(_prescription);
      } catch (_) {
        debugPrint('Legacy prescription migration failed.');
      }
      return provider.loadImage(_prescription.id);
    }();
    _imageFuture = future;
    return future;
  }

  Future<void> _edit() async {
    final provider = context.read<PrescriptionProvider>();
    final updated = await Navigator.push<Prescription>(
      context,
      MaterialPageRoute(
        builder: (_) => AddPrescriptionScreen(
          prescription: _prescription,
          onSave: (record, photo) => provider.update(
            record,
            fullImageBase64: photo?.fullImageBase64,
            uploadBytes: photo?.bytes,
            contentType: photo?.contentType,
          ),
        ),
      ),
    );
    if (updated != null && mounted) {
      final imageChanged = updated.thumbBase64 != _prescription.thumbBase64;
      setState(() {
        _prescription = updated;
        if (imageChanged) _imageFuture = provider.loadImage(updated.id);
      });
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete prescription?'),
        content: const Text(
          'This removes the prescription and its full-size photo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final provider = context.read<PrescriptionProvider>();
    final messenger = ScaffoldMessenger.of(context);
    String? fullImage;
    try {
      fullImage = await _loadImage();
      await provider.delete(_prescription.id);
      if (!mounted) return;
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(
          content: const Text('Prescription deleted.'),
          action: SnackBarAction(
            label: 'UNDO',
            onPressed: () async {
              try {
                await provider.add(_prescription, fullImageBase64: fullImage);
              } catch (error, stackTrace) {
                debugPrint(
                  'Restoring prescription failed: ${error.runtimeType}',
                );
                debugPrintStack(stackTrace: stackTrace);
                messenger.showSnackBar(
                  const SnackBar(
                    content: Text('Could not restore the prescription.'),
                  ),
                );
              }
            },
          ),
        ),
      );
    } catch (error, stackTrace) {
      debugPrint('Deleting prescription failed: ${error.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not delete the prescription.')),
      );
    }
  }

  void _viewFullImage(String base64Image) {
    final bytes = decodePhotoBase64(base64Image);
    if (bytes == null) return;
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
          ),
          body: Center(
            child: InteractiveViewer(
              minScale: 0.5,
              maxScale: 5,
              child: Image.memory(bytes, fit: BoxFit.contain),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final medicines = context.watch<MedicineProvider>();
    final linked = _prescription.medicineIds
        .map(medicines.findById)
        .whereType<Medicine>()
        .toList();
    final date = MaterialLocalizations.of(context)
        .formatMediumDate(_prescription.date.toLocal());

    return Scaffold(
      appBar: AppBar(
        title: const Text('Prescription Details'),
        actions: [
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'edit') unawaited(_edit());
              if (value == 'delete') unawaited(_delete());
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FutureBuilder<String?>(
            future: _loadImage(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const SizedBox(
                  height: 260,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError) {
                return const SizedBox(
                  height: 180,
                  child: Center(
                    child: Text('Could not load the prescription photo.'),
                  ),
                );
              }
              final image = snapshot.data;
              final bytes = decodePhotoBase64(image);
              return InkWell(
                onTap: image == null ? null : () => _viewFullImage(image),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  height: 260,
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: bytes == null
                      ? Icon(
                          Icons.description_outlined,
                          size: 96,
                          color: Theme.of(context).colorScheme.primary,
                        )
                      : Image.memory(bytes, fit: BoxFit.contain),
                ),
              );
            },
          ),
          const SizedBox(height: 18),
          Text(
            _prescription.title,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          if (_prescription.doctorName.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              _prescription.doctorName,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ],
          const SizedBox(height: 4),
          Text(date),
          const SizedBox(height: 16),
          if (_prescription.notes.trim().isNotEmpty)
            Card(
              child: ListTile(
                leading: const Icon(Icons.notes_outlined),
                title: const Text('Notes'),
                subtitle: Text(_prescription.notes),
              ),
            ),
          const SizedBox(height: 12),
          Text(
            'Linked medicines',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (linked.isEmpty)
            const ListTile(
              leading: Icon(Icons.medication_outlined),
              title: Text('No linked medicines'),
            )
          else
            ...linked.map(
              (medicine) => Card(
                child: ListTile(
                  leading: const Icon(Icons.medication_outlined),
                  title: Text('${medicine.name} ${medicine.dosage}'),
                  subtitle: Text(medicine.frequency),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => MedicineDetailScreen(medicine: medicine),
                    ),
                  ),
                ),
              ),
            ),
          if (medicines.error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                loadingErrorMessage(medicines.error, itemName: 'medicines'),
              ),
            ),
        ],
      ),
    );
  }
}
