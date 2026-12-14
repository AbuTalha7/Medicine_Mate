import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/interaction_checker_provider.dart';
import '../providers/medicine_provider.dart';
import '../services/interaction_check_service.dart';
import '../widgets/interaction_result_card.dart';
import 'ai_assistant_screen.dart';

class InteractionCheckerScreen extends StatefulWidget {
  final InteractionCheckerProvider? checkerProvider;

  const InteractionCheckerScreen({super.key, this.checkerProvider});

  @override
  State<InteractionCheckerScreen> createState() =>
      _InteractionCheckerScreenState();
}

class _InteractionCheckerScreenState extends State<InteractionCheckerScreen> {
  final Set<String> _selectedMedicineIds = {};
  late final InteractionCheckerProvider _checker =
      widget.checkerProvider ??
      InteractionCheckerProvider(
        service: const UnavailableInteractionService(),
      );

  @override
  void initState() {
    super.initState();
    _checker.addListener(_onCheckerChanged);
  }

  void _onCheckerChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _checker.removeListener(_onCheckerChanged);
    if (widget.checkerProvider == null) _checker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final medicineProvider = context.watch<MedicineProvider>();
    final medicines = medicineProvider.medicines;

    return Scaffold(
      appBar: AppBar(title: const Text('Interaction Checker')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Card(
              child: ListTile(
                leading: Icon(Icons.shield_outlined, color: Colors.teal),
                title: Text('Check medicine interactions'),
                subtitle: Text(
                  'Results are informational and not a substitute for pharmacist or clinician review.',
                ),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Select medicines to check',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (medicines.isEmpty)
              const Text('Add medicines to check interactions.')
            else
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: medicines
                    .map(
                      (medicine) => FilterChip(
                        label: Text(medicine.name),
                        selected: _selectedMedicineIds.contains(medicine.id),
                        onSelected: (selected) {
                          setState(() {
                            if (selected) {
                              _selectedMedicineIds.add(medicine.id);
                            } else {
                              _selectedMedicineIds.remove(medicine.id);
                            }
                          });
                        },
                      ),
                    )
                    .toList(),
              ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _checker.isLoading || _selectedMedicineIds.length < 2
                    ? null
                    : () => _checker.check(
                        medicines
                            .where(
                              (medicine) =>
                                  _selectedMedicineIds.contains(medicine.id),
                            )
                            .map((medicine) => medicine.name)
                            .toList(),
                      ),
                child: _checker.isLoading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Check interactions'),
              ),
            ),
            if (_checker.error != null) ...[
              const SizedBox(height: 20),
              Text(
                _checker.error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (_checker.result != null) ...[
              const SizedBox(height: 20),
              _resultContent(_checker.result!),
              if (_checker.result!.sourceName != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Source: ${_checker.result!.sourceName} '
                    '${_checker.result!.sourceUrl ?? ''}',
                  ),
                ),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const AiAssistantScreen(),
                      ),
                    );
                  },
                  icon: const Icon(Icons.auto_awesome),
                  label: const Text('Ask the AI assistant to explain'),
                ),
              ),
            ],
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, color: Colors.orange),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'This information does not replace professional medical advice. Always consult your doctor or pharmacist.',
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

  Widget _resultContent(InteractionCheckResult result) {
    if (result.status == InteractionLookupStatus.available &&
        result.findings.isEmpty) {
      return const InteractionResultCard(
        title: 'No interaction records returned',
        message: 'The source returned no interaction records. This is not a guarantee that no interaction exists.',
        severity: 'Unknown',
        color: Colors.grey,
        icon: Icons.info_outline,
      );
    }
    if (result.status != InteractionLookupStatus.available) {
      return InteractionResultCard(
        title: switch (result.status) {
          InteractionLookupStatus.unavailable => 'Lookup unavailable',
          InteractionLookupStatus.unknownMedicine => 'Medicine not recognized',
          InteractionLookupStatus.networkFailure => 'Lookup failed',
          InteractionLookupStatus.unsupported => 'Unsupported lookup',
          InteractionLookupStatus.available => 'Lookup result',
        },
        message: result.message,
        severity: 'Unknown',
        color: Colors.amber,
        icon: Icons.info_outline,
      );
    }
    return Column(
      children: result.findings
          .map(
            (finding) => InteractionResultCard(
              title: finding.medicines.join(' + '),
              message: finding.description,
              severity: switch (finding.severity) {
                InteractionSeverity.severe => 'Severe',
                InteractionSeverity.moderate => 'Moderate',
                InteractionSeverity.minor => 'Minor',
                InteractionSeverity.unknown => 'Unknown',
              },
              color: switch (finding.severity) {
                InteractionSeverity.severe => Colors.red,
                InteractionSeverity.moderate => Colors.orange,
                InteractionSeverity.minor => Colors.amber,
                InteractionSeverity.unknown => Colors.grey,
              },
              icon: Icons.warning_amber_outlined,
            ),
          )
          .toList(),
    );
  }
}
