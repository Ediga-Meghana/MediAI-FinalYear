import 'package:flutter/material.dart';
import 'phone_validation.dart';
import 'package:url_launcher/url_launcher.dart';
import 'api.dart';

const _emergencyRed = Color(0xFFB91C1C);

class EmergencyPage extends StatefulWidget {
  final Api api;
  final VoidCallback onOpenProfile;

  const EmergencyPage({
    super.key,
    required this.api,
    required this.onOpenProfile,
  });

  @override
  State<EmergencyPage> createState() => _EmergencyPageState();
}

class _EmergencyPageState extends State<EmergencyPage> {
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _data;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_busy || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _data = null;
    });

    try {
      final result = await widget.api.request('GET', '/profile');
      if (result is! Map || result['emergencyContacts'] is! List) {
        throw const ApiException('Unexpected emergency contact response.');
      }
      if (mounted) {
        setState(() => _data = Map<String, dynamic>.from(result));
      }
    } catch (e) {
      if (mounted) setState(() => _error = userError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<Map<String, dynamic>> get _contacts {
    final value = _data?['emergencyContacts'];
    return value is List
        ? value
            .whereType<Map>()
            .map((entry) => Map<String, dynamic>.from(entry))
            .toList()
        : [];
  }

  Map<String, dynamic> get _profile {
    final root = _data;
    if (root == null) return {};
    for (final key in [
      'profile',
      'healthProfile',
      'medicalProfile',
      'personal'
    ]) {
      final value = root[key];
      if (value is Map) return Map<String, dynamic>.from(value);
    }
    return root;
  }

  String _text(dynamic value, {String fallback = 'Not recorded'}) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? fallback : text;
  }

  bool _primary(dynamic value) =>
      value == true || value == 1 || value == '1' || value == 'true';

  void _notice(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  // Opens the system phone app; does not initiate a call.
  Future<void> _openDialer(String raw) async {
    final phone = raw == '112' ? '112' : normalizeEmergencyPhone(raw);
    if (phone == null) {
      _notice(
          'Invalid saved phone number. Please update it in Health Profile.');
      return;
    }

    try {
      final opened = await launchUrl(
        Uri(scheme: 'tel', path: phone),
        mode: LaunchMode.externalApplication,
      );
      if (!opened) {
        _notice('Unable to open the phone dialer. Dial $phone manually.');
      }
    } catch (_) {
      _notice('Unable to open the phone dialer. Dial $phone manually.');
    }
  }

  Widget _panel(Widget child) => Card(
        elevation: 0,
        color: Theme.of(context).colorScheme.surface,
        margin: const EdgeInsets.only(bottom: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        child: Padding(padding: const EdgeInsets.all(16), child: child),
      );

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 10),
        child: Text(text,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            )),
      );

  Widget _contact(Map<String, dynamic> contact) {
    final name = _text(contact['contactName'], fallback: 'Emergency contact');
    final relationship = _text(contact['relationship'], fallback: '');
    final phone = _text(contact['phoneNumber'], fallback: '');
    final alternate = _text(contact['alternatePhone'], fallback: '');

    return _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor:
                    Theme.of(context).colorScheme.secondaryContainer,
                child: Icon(Icons.person_outline,
                    color: Theme.of(context).colorScheme.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        )),
                    if (relationship.isNotEmpty) Text(relationship),
                    if (_primary(contact['primaryContact']))
                      Text('Primary contact',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          )),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (phone.isNotEmpty)
            OutlinedButton.icon(
              onPressed: () => _openDialer(phone),
              icon: const Icon(Icons.phone_outlined),
              label: Text('Open dialer: $phone'),
            )
          else
            Text('No phone number recorded.'),
          if (alternate.isNotEmpty)
            TextButton.icon(
              onPressed: () => _openDialer(alternate),
              icon: const Icon(Icons.phone_android),
              label: Text('Alternate: $alternate'),
            ),
        ],
      ),
    );
  }

  Widget _fact(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontWeight: FontWeight.bold,
                )),
            const SizedBox(height: 4),
            Text(value),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final contacts = _contacts;
    final profile = _profile;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0xFFFFE4E6),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.emergency_outlined,
                    color: _emergencyRed, size: 42),
                const SizedBox(height: 10),
                Text('Emergency assistance',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: _emergencyRed,
                        fontSize: 24,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text(
                  'In an emergency in India, call 112 directly. '
                  'Do not wait for MediAI, AI responses or caregiver acknowledgement.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () => _openDialer('112'),
                  style: FilledButton.styleFrom(backgroundColor: _emergencyRed),
                  icon: const Icon(Icons.phone),
                  label: Text('Open emergency dialer (112)'),
                ),
                const SizedBox(height: 8),
                Text(
                  'Opens your phone dialer. You must place the call yourself. '
                  'MediAI does not dispatch ambulances.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          _heading('Saved emergency contacts'),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) ...[
            Text(_error!, style: TextStyle(color: _emergencyRed)),
            TextButton.icon(
              onPressed: _busy ? null : _load,
              icon: const Icon(Icons.refresh),
              label: Text('Reload profile'),
            ),
          ],
          if (_data != null && contacts.isEmpty)
            _panel(Text(
                'No emergency contacts saved. Add one in Health Profile.')),
          for (final contact in contacts) _contact(contact),
          OutlinedButton.icon(
            onPressed: widget.onOpenProfile,
            icon: const Icon(Icons.manage_accounts_outlined),
            label: Text('Manage contacts in Health Profile'),
          ),
          if (_data != null) ...[
            _heading('Recorded medical information'),
            _panel(Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _fact('Self-reported conditions',
                    _text(profile['medicalConditions'])),
                _fact('Medication allergies',
                    _text(profile['medicationAllergies'])),
                _fact('Food allergies', _text(profile['foodAllergies'])),
                Text(
                    'Saved patient-reported information, not a clinical assessment.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF526B73))),
              ],
            )),
          ],
          const SizedBox(height: 10),
        ],
      ),
    );
  }
}
