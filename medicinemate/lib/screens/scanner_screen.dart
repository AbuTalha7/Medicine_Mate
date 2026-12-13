import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/medicine_provider.dart';
import '../widgets/scan_frame.dart';
import '../widgets/preview_feature_banner.dart';
import 'add_medicine_screen.dart';
import 'scan_result_screen.dart';

enum ScanMode { medicine, prescription }

class ScannerScreen extends StatefulWidget {
  final ScanMode initialMode;

  const ScannerScreen({super.key, this.initialMode = ScanMode.medicine});

  @override
  State<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends State<ScannerScreen> {
  late ScanMode _mode = widget.initialMode;

  void _openResult() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ScanResultScreen(mode: _mode)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMedicine = _mode == ScanMode.medicine;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Scanner'),
        actions: [
          if (!kIsWeb)
            IconButton(
              onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Scanner controls are a preview feature.'),
                ),
              ),
              icon: const Icon(Icons.flash_on),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            const PreviewFeatureBanner(sampleData: true),
            if (kIsWeb)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'Camera scanning is available in the Android app.',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            Expanded(
              child: Container(
                color: const Color(0xFF252525),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const ScanFrame(),
                    const SizedBox(height: 20),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        isMedicine
                            ? 'Point the camera at the medicine barcode or QR code'
                            : 'Place the prescription inside the frame',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (!kIsWeb)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                child: SegmentedButton<ScanMode>(
                  segments: const [
                    ButtonSegment(
                      value: ScanMode.medicine,
                      label: Text('Medicine Barcode'),
                    ),
                    ButtonSegment(
                      value: ScanMode.prescription,
                      label: Text('Prescription (OCR)'),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (selection) {
                    setState(() => _mode = selection.first);
                  },
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (!kIsWeb)
                    IconButton(
                      onPressed: _openResult,
                      color: Colors.white,
                      icon: const Icon(Icons.photo_library_outlined),
                      iconSize: 30,
                    )
                  else
                    const SizedBox(width: 48),
                  if (!kIsWeb)
                    GestureDetector(
                      onTap: _openResult,
                      child: const CircleAvatar(
                        radius: 34,
                        backgroundColor: Colors.white,
                        child: CircleAvatar(
                          radius: 27,
                          backgroundColor: Colors.black,
                        ),
                      ),
                    )
                  else
                    const SizedBox(
                      width: 68,
                      child: Icon(
                        Icons.camera_alt_outlined,
                        color: Colors.white54,
                      ),
                    ),
                  TextButton(
                    onPressed: () {
                      final medicineProvider = context.read<MedicineProvider>();
                      Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => AddMedicineScreen(
                            onSave: medicineProvider.addMedicine,
                          ),
                        ),
                      );
                    },
                    child: const Text(
                      'Type manually',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
