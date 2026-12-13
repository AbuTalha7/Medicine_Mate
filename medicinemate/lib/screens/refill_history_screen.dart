import 'package:flutter/material.dart';

class RefillHistoryScreen extends StatelessWidget {
  const RefillHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Refill History')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Card(
            margin: const EdgeInsets.all(16),
            child: const ListTile(
              leading: Icon(Icons.inventory_2),
              title: Text('Refills this month: 3'),
              subtitle: Text('Last refill: 5 Nov'),
            ),
          ),
          _monthHeading('November 2026'),
          const _RefillRecord(
            medicine: 'Panadol 500 mg',
            date: '5 Nov 2026',
            pharmacy: 'City Care Pharmacy',
          ),
          const _RefillRecord(
            medicine: 'Insulin 10 units',
            date: '3 Nov 2026',
            pharmacy: 'HealthPlus Pharmacy',
          ),
          const _RefillRecord(
            medicine: 'Vitamin D 1000 IU',
            date: '1 Nov 2026',
            pharmacy: 'City Care Pharmacy',
          ),
          _monthHeading('October 2026'),
          const _RefillRecord(
            medicine: 'Metformin 500 mg',
            date: '24 Oct 2026',
            pharmacy: 'Wellness Pharmacy',
          ),
          const _RefillRecord(
            medicine: 'Panadol 500 mg',
            date: '15 Oct 2026',
            pharmacy: 'City Care Pharmacy',
          ),
          const _RefillRecord(
            medicine: 'Insulin 10 units',
            date: '7 Oct 2026',
            pharmacy: 'HealthPlus Pharmacy',
          ),
        ],
      ),
    );
  }

  Widget _monthHeading(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
    );
  }
}

class _RefillRecord extends StatelessWidget {
  final String medicine;
  final String date;
  final String pharmacy;

  const _RefillRecord({
    required this.medicine,
    required this.date,
    required this.pharmacy,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.check_circle, color: Colors.green),
        title: Text(medicine),
        subtitle: Text('30 tablets added\n$date • $pharmacy'),
        isThreeLine: true,
      ),
    );
  }
}
