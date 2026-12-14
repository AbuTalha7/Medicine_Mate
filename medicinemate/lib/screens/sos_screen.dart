import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../providers/auth_provider.dart';
import '../services/preferences_service.dart';
import '../utils/emergency_number.dart';
import '../widgets/preview_feature_banner.dart';
import 'sos_sent_screen.dart';

class SosScreen extends StatefulWidget {
  const SosScreen({super.key});

  @override
  State<SosScreen> createState() => _SosScreenState();
}

class _SosScreenState extends State<SosScreen> {
  final _preferences = PreferencesService();
  String _emergencyNumber = PreferencesService.defaultEmergencyNumber;
  String _emergencyContactNumber = '';
  String? _loadedUserId;
  bool _userResolved = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final userId = Provider.of<AuthProvider?>(context)?.currentUserId;
    if (_userResolved && _loadedUserId == userId) return;
    _userResolved = true;
    _loadedUserId = userId;
    _emergencyNumber = PreferencesService.defaultEmergencyNumber;
    _emergencyContactNumber = '';
    unawaited(_loadEmergencyNumbers(userId));
  }

  Future<void> _loadEmergencyNumbers(String? userId) async {
    final values = await Future.wait([
      _preferences.loadEmergencyNumber(),
      _preferences.loadEmergencyContactNumber(userId: userId),
    ]);
    if (!mounted ||
        Provider.of<AuthProvider?>(context, listen: false)?.currentUserId !=
            userId ||
        _loadedUserId != userId) {
      return;
    }
    setState(() {
      _emergencyNumber = values[0];
      _emergencyContactNumber = values[1];
    });
  }

  Future<void> _callEmergencyNumber() async {
    final number = await _preferences.loadEmergencyNumber();
    if (!mounted) return;
    setState(() => _emergencyNumber = number);
    await _openDialer(number);
  }

  Future<void> _callEmergencyContact() async {
    final userId = _loadedUserId;
    if (userId == null) return;
    final number = await _preferences.loadEmergencyContactNumber(
      userId: userId,
    );
    if (!mounted ||
        Provider.of<AuthProvider?>(context, listen: false)?.currentUserId !=
            userId) {
      return;
    }
    setState(() => _emergencyContactNumber = number);
    if (number.isNotEmpty) await _openDialer(number);
  }

  Future<void> _openDialer(String number) async {
    if (validateEmergencyNumber(number) != null ||
        kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      await _showDialerUnavailable(number);
      return;
    }

    try {
      final opened = await launchUrl(
        Uri(scheme: 'tel', path: number),
        mode: LaunchMode.externalApplication,
      );
      if (!opened && mounted) await _showDialerUnavailable(number);
    } catch (error, stackTrace) {
      debugPrint('Opening the phone dialer failed: ${error.runtimeType}');
      debugPrintStack(stackTrace: stackTrace);
      if (mounted) await _showDialerUnavailable(number);
    }
  }

  Future<void> _showDialerUnavailable(String number) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Dialer unavailable'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('You can dial this number from your phone:'),
            const SizedBox(height: 8),
            SelectableText(number),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _confirmSend() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('SOS alerts are coming soon'),
        content: const Text(
          'SOS alerts are coming soon. In an emergency call your local emergency number.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              Navigator.push(
                this.context,
                MaterialPageRoute(builder: (_) => const SosSentScreen()),
              );
            },
            child: const Text('View SOS preview'),
          ),
        ],
      ),
    );
  }

  void _showEmergencyGuidance() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Emergency assistance'),
        content: const Text(
          'Use your phone dialer to call your local emergency number.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Emergency SOS')),
      body: Container(
        color: Colors.red.withValues(alpha: 0.04),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              const PreviewFeatureBanner(sampleData: true),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'No alert will be sent. In an emergency call your local emergency number.',
                  textAlign: TextAlign.center,
                ),
              ),
              const Text(
                "Use this button to open your phone's dialer.",
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _callEmergencyNumber,
                  icon: const Icon(Icons.phone),
                  label: Text('Call emergency number ($_emergencyNumber)'),
                ),
              ),
              if (_emergencyContactNumber.isNotEmpty) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _callEmergencyContact,
                    icon: const Icon(Icons.contact_phone),
                    label: const Text('Call my emergency contact'),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              _sosButton(),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _showEmergencyGuidance,
                icon: const Icon(Icons.phone),
                label: const Text('Emergency number guidance'),
              ),
              const SizedBox(height: 24),
              _alertedCard(),
              Card(
                child: const ListTile(
                  leading: Icon(Icons.location_on_outlined),
                  title: Text('Location sharing is a preview feature.'),
                ),
              ),
              _criticalMedicines(),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sosButton() {
    return GestureDetector(
      onTap: _confirmSend,
      child: SizedBox(
        width: 220,
        height: 220,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CircleAvatar(
              radius: 108,
              backgroundColor: Colors.red.withValues(alpha: 0.10),
            ),
            CircleAvatar(
              radius: 86,
              backgroundColor: Colors.red.withValues(alpha: 0.18),
            ),
            CircleAvatar(
              radius: 68,
              backgroundColor: Colors.red,
              child: const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'SOS',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text('Preview only', style: TextStyle(color: Colors.white)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _alertedCard() {
    return const Card(
      child: Column(
        children: [
          ListTile(
            title: Text(
              'Sample emergency contacts — not notified',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          ListTile(
            leading: CircleAvatar(child: Icon(Icons.person)),
            title: Text('Mother'),
            subtitle: Text('Sample caregiver contact'),
            trailing: Icon(Icons.info_outline),
          ),
          ListTile(
            leading: CircleAvatar(child: Icon(Icons.contact_phone)),
            title: Text('Father'),
            subtitle: Text('Sample emergency contact'),
            trailing: Icon(Icons.info_outline),
          ),
        ],
      ),
    );
  }

  Widget _criticalMedicines() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Critical medicines',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.medication, color: Colors.red),
              title: Text('Insulin'),
              subtitle: Text('10 units'),
            ),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.medication, color: Colors.red),
              title: Text('Metformin'),
              subtitle: Text('500 mg'),
            ),
            const Text(
              'Missed-dose alerts to caregivers are a preview feature.',
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Critical medicine management is coming soon.'),
                ),
              ),
              child: const Text('Edit critical medicines'),
            ),
          ],
        ),
      ),
    );
  }
}
