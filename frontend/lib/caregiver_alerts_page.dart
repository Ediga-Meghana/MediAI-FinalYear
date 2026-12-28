import 'package:flutter/material.dart';
import 'api.dart';

const _teal = Color(0xFF087F84);
const _ink = Color(0xFF163A48);
const _muted = Color(0xFF526B73);

class CaregiverAlertsPage extends StatefulWidget {
  final Api api;

  const CaregiverAlertsPage({super.key, required this.api});

  @override
  State<CaregiverAlertsPage> createState() => _CaregiverAlertsPageState();
}

class _CaregiverAlertsPageState extends State<CaregiverAlertsPage> {
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _data;

  @override
  void initState() {
    super.initState();
    _loadAlerts();
  }

  Future<void> _loadAlerts() async {
    if (_busy || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final result = await widget.api.request('GET', '/caregiver/alerts');
      if (result is! Map ||
          result['missedDoses'] is! List ||
          result['unconfirmedDoses'] is! List ||
          result['lowStockMedicines'] is! List) {
        throw const ApiException(
          'Unexpected caregiver alerts response. Check the updated backend.',
        );
      }

      if (mounted) {
        setState(() => _data = Map<String, dynamic>.from(result));
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _data = null;
          _error = e.toString();
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<Map<String, dynamic>> _items(String key) {
    final value = _data?[key];
    return value is List
        ? value.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList()
        : [];
  }

  String _number(dynamic value) {
    if (value == null) return 'Not recorded';
    final number = num.tryParse(value.toString());
    if (number == null || !number.isFinite) return value.toString();
    return number.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
  }

  String _unit(dynamic value) => switch (value?.toString().toUpperCase()) {
    'TABLET' => 'tablets',
    'CAPSULE' => 'capsules',
    'ML' => 'mL',
    'DROP' => 'drops',
    'PUFF' => 'puffs',
    _ => 'units',
  };

  Widget _summary(String label, String count, IconData icon, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.09),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color),
            const SizedBox(height: 10),
            Text(count,
                style: TextStyle(
                    fontSize: 25, fontWeight: FontWeight.bold, color: color)),
            Text(label, style: const TextStyle(fontSize: 12, color: _ink)),
          ],
        ),
      ),
    );
  }

  Widget _heading(String title) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 12),
    child: Text(title, style: const TextStyle(
      fontSize: 19, fontWeight: FontWeight.bold, color: _ink,
    )),
  );

  Widget _alert(
    Map<String, dynamic> item, {
    required String title,
    required String description,
    required String details,
    required IconData icon,
    required Color color,
  }) => Card(
    elevation: 0,
    color: Colors.white,
    margin: const EdgeInsets.only(bottom: 12),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: const BorderSide(color: Color(0xFFD9E7E9)),
    ),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(
                  color: color, fontWeight: FontWeight.bold, fontSize: 15,
                )),
                const SizedBox(height: 7),
                Text(item['patientName']?.toString() ?? 'Patient',
                    style: const TextStyle(
                      color: _ink, fontWeight: FontWeight.bold, fontSize: 17,
                    )),
                const SizedBox(height: 4),
                Text(item['medicationName']?.toString() ?? 'Medicine',
                    style: const TextStyle(
                        color: _ink, fontWeight: FontWeight.w600)),
                const SizedBox(height: 7),
                Text(description, style: const TextStyle(color: _muted, height: 1.4)),
                const SizedBox(height: 8),
                Text(details, style: const TextStyle(color: _muted, fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final missed = _items('missedDoses');
    final unconfirmed = _items('unconfirmedDoses');
    final lowStock = _items('lowStockMedicines');

    return Scaffold(
      backgroundColor: const Color(0xFFF1F7F7),
      appBar: AppBar(
        title: const Text('Caregiver Alerts'),
        backgroundColor: _teal,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Refresh alerts',
            onPressed: _busy ? null : _loadAlerts,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadAlerts,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [_teal, Color(0xFF075A67)],
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.notifications_active_outlined,
                      color: Colors.white, size: 35),
                  SizedBox(height: 12),
                  Text('Care Overview', style: TextStyle(
                    fontSize: 25, fontWeight: FontWeight.bold, color: Colors.white,
                  )),
                  SizedBox(height: 6),
                  Text('Medication records and supplies for connected patients.',
                      style: TextStyle(color: Colors.white70)),
                ],
              ),
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: 14),
                child: LinearProgressIndicator(color: _teal),
              ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(_error!, style: const TextStyle(color: Colors.red)),
              TextButton.icon(
                onPressed: _busy ? null : _loadAlerts,
                icon: const Icon(Icons.refresh),
                label: const Text('Try again'),
              ),
            ],
            if (_data != null) ...[
              const SizedBox(height: 16),
              Text('Connected patients: ${_data?['connectedPatients'] ?? 0}',
                  style: const TextStyle(color: _ink, fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              Row(
                children: [
                  _summary('Missed', '${missed.length}',
                      Icons.event_busy_outlined, const Color(0xFFB91C1C)),
                  const SizedBox(width: 8),
                  _summary('Unconfirmed', '${unconfirmed.length}',
                      Icons.schedule, const Color(0xFFB45309)),
                  const SizedBox(width: 8),
                  _summary('Low supply', '${lowStock.length}',
                      Icons.inventory_2_outlined, const Color(0xFF2563EB)),
                ],
              ),
              if (missed.isEmpty && unconfirmed.isEmpty && lowStock.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Column(
                    children: [
                      Icon(Icons.check_circle_outline, color: _teal, size: 50),
                      SizedBox(height: 10),
                      Text('No matching alerts', style: TextStyle(
                        fontSize: 20, fontWeight: FontWeight.bold,
                      )),
                      SizedBox(height: 6),
                      Text('No matching alerts found in the available records.',
                           textAlign: TextAlign.center),
                    ],
                  ),
                ),
              if (missed.isNotEmpty) ...[
                _heading('Reported missed doses - 7 days'),
                for (final item in missed)
                  _alert(item,
                    title: 'Missed medicine',
                    description: 'This dose was recorded as missed.',
                    details: '${item['doseDate']} at ${item['scheduledTime']} IST',
                    icon: Icons.event_busy_outlined,
                    color: const Color(0xFFB91C1C),
                  ),
              ],
              if (unconfirmed.isNotEmpty) ...[
                _heading('Unconfirmed doses - Today'),
                for (final item in unconfirmed)
                  _alert(item,
                    title: 'Intake not confirmed',
                    description: 'The scheduled time has passed, but intake has not been confirmed.',
                    details: '${item['doseDate']} at ${item['scheduledTime']} IST',
                    icon: Icons.schedule,
                    color: const Color(0xFFB45309),
                  ),
              ],
              if (lowStock.isNotEmpty) ...[
                _heading('Low medicine supply'),
                for (final item in lowStock)
                  _alert(item,
                    title: 'Low supply',
                    description: '${_number(item['remainingQuantity'])} ${_unit(item['stockUnit'])} remaining.',
                    details: 'Check the actual medicine supply.',
                    icon: Icons.inventory_2_outlined,
                    color: const Color(0xFF2563EB),
                  ),
              ],
              const SizedBox(height: 16),
              const Text(
                'Alerts reflect saved records only. Each category shows up to 100 records. '
                'Unconfirmed does not mean missed. Do not change prescribed treatment '
                'based on these alerts.',
                textAlign: TextAlign.center,
                style: TextStyle(color: _muted, fontSize: 12),
              ),
              const SizedBox(height: 16),
            ],
          ],
        ),
      ),
    );
  }
}
