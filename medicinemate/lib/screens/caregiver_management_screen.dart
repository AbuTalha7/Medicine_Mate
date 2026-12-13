import 'package:flutter/material.dart';

import '../widgets/caregiver_card.dart';
import '../widgets/preview_feature_banner.dart';
import 'family_group_dashboard_screen.dart';
import 'invite_caregiver_screen.dart';

class CaregiverManagementScreen extends StatefulWidget {
  const CaregiverManagementScreen({super.key});

  @override
  State<CaregiverManagementScreen> createState() =>
      _CaregiverManagementScreenState();
}

class _CaregiverManagementScreenState extends State<CaregiverManagementScreen> {
  void _showPreviewMessage() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Caregiver management is a preview; no changes were saved.',
        ),
      ),
    );
  }

  void _showManageSheet(String name) {
    bool schedule = true;
    bool missedDose = true;
    bool lowStock = true;
    bool appointments = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Manage $name',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              SwitchListTile(
                title: const Text('Medication schedule'),
                value: schedule,
                onChanged: (value) => setSheetState(() => schedule = value),
              ),
              SwitchListTile(
                title: const Text('Missed dose alerts'),
                value: missedDose,
                onChanged: (value) => setSheetState(() => missedDose = value),
              ),
              SwitchListTile(
                title: const Text('Low stock alerts'),
                value: lowStock,
                onChanged: (value) => setSheetState(() => lowStock = value),
              ),
              SwitchListTile(
                title: const Text('Appointments'),
                value: appointments,
                onChanged: (value) => setSheetState(() => appointments = value),
              ),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(context);
                    _showPreviewMessage();
                  },
                  child: const Text('Preview only'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openFamilyDashboard() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const FamilyGroupDashboardScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Caregivers'),
        actions: [
          IconButton(
            onPressed: _showPreviewMessage,
            icon: const Icon(Icons.info_outline),
            tooltip: 'About caregiver previews',
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          const PreviewFeatureBanner(sampleData: true),
          const Card(
            margin: EdgeInsets.all(16),
            child: ListTile(
              leading: Icon(Icons.security),
              title: Text(
                'Caregivers can only see what you allow. You can change or remove access at any time.',
              ),
            ),
          ),
          _heading('People who can see my data'),
          CaregiverCard(
            initials: 'M',
            name: 'Mother',
            relation: 'Mother',
            pending: false,
            onManage: () => _showManageSheet('Mother'),
            onRemove: _showPreviewMessage,
          ),
          CaregiverCard(
            initials: 'B',
            name: 'Hamza',
            relation: 'Brother',
            pending: true,
            onManage: () => _showManageSheet('Hamza'),
            onRemove: _showPreviewMessage,
          ),
          _heading('People I look after'),
          _patientCard('Ayesha', 'Daughter', true),
          _patientCard('Ahmed', 'Father', false),
          _heading('Pending invitations'),
          Card(
            child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.mail_outline)),
              title: const Text('Sara wants to join your family group'),
              subtitle: const Text('Sibling'),
              trailing: Wrap(
                spacing: 4,
                children: [
                  TextButton(
                    onPressed: _showPreviewMessage,
                    child: const Text('Decline'),
                  ),
                  ElevatedButton(
                    onPressed: _showPreviewMessage,
                    child: const Text('Accept'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const InviteCaregiverScreen()),
          );
        },
        icon: const Icon(Icons.person_add),
        label: const Text('Invite caregiver'),
      ),
    );
  }

  Widget _heading(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
    );
  }

  Widget _patientCard(String name, String relation, bool onTrack) {
    return Card(
      child: ListTile(
        leading: CircleAvatar(child: Text(name.substring(0, 1))),
        title: Text(name),
        subtitle: Text(relation),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.circle,
              size: 10,
              color: onTrack ? Colors.green : Colors.red,
            ),
            Text(
              onTrack ? 'On track' : 'Missed dose',
              style: const TextStyle(fontSize: 11),
            ),
          ],
        ),
        onTap: _openFamilyDashboard,
      ),
    );
  }
}
