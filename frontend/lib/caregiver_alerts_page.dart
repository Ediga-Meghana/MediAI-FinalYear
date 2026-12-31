import 'package:flutter/material.dart';
import 'api.dart';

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
          _error = userError(e);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<Map<String, dynamic>> _items(String key) {
    final value = _data?[key];
    return value is List
        ? value
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList()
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
            Text(label,
                style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurface)),
          ],
        ),
      ),
    );
  }

  Widget _heading(String title) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 12),
        child: Text(title,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.onSurface,
            )),
      );

  Widget _alert(
    Map<String, dynamic> item, {
    required String title,
    required String description,
    required String details,
    required IconData icon,
    required Color color,
  }) =>
      Card(
        elevation: 0,
        color: Theme.of(context).colorScheme.surface,
        margin: const EdgeInsets.only(bottom: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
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
                    Text(title,
                        style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        )),
                    const SizedBox(height: 7),
                    Text(item['patientName']?.toString() ?? 'Patient',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontWeight: FontWeight.bold,
                          fontSize: 17,
                        )),
                    const SizedBox(height: 4),
                    Text(item['medicationName']?.toString() ?? 'Medicine',
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurface,
                            fontWeight: FontWeight.w600)),
                    const SizedBox(height: 7),
                    Text(description,
                        style: TextStyle(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                            height: 1.4)),
                    const SizedBox(height: 8),
                    Text(details,
                        style: TextStyle(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                            fontSize: 12)),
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

    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('Caregiver Alerts'),
        backgroundColor: colors.surface,
        foregroundColor: colors.onSurface,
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
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.notifications_active_outlined,
                      color: colors.onPrimaryContainer, size: 35),
                  SizedBox(height: 12),
                  Text('Care Overview',
                      style: TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.bold,
                        color: colors.onPrimaryContainer,
                      )),
                  SizedBox(height: 6),
                  Text(
                      'Medication records and supplies for connected patients.',
                      style: TextStyle(
                          color: colors.onPrimaryContainer
                              .withValues(alpha: 0.8))),
                ],
              ),
            ),
            if (_busy)
              Padding(
                padding: EdgeInsets.only(top: 14),
                child: LinearProgressIndicator(
                    color: Theme.of(context).colorScheme.primary),
              ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(_error!, style: TextStyle(color: Colors.red)),
              TextButton.icon(
                onPressed: _busy ? null : _loadAlerts,
                icon: const Icon(Icons.refresh),
                label: Text('Try again'),
              ),
            ],
            if (_data != null) ...[
              const SizedBox(height: 16),
              Text('Connected patients: ${_data?['connectedPatients'] ?? 0}',
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              Row(
                children: [
                  _summary('Missed', '${missed.length}',
                      Icons.event_busy_outlined, const Color(0xFFB91C1C)),
                  const SizedBox(width: 8),
                  _summary('Unconfirmed', '${unconfirmed.length}',
                      Icons.schedule, const Color(0xFFB45309)),
                  const SizedBox(width: 8),
                  _summary(
                      'Low supply',
                      '${lowStock.length}',
                      Icons.inventory_2_outlined,
                      Theme.of(context).colorScheme.tertiary),
                ],
              ),
              if (missed.isEmpty && unconfirmed.isEmpty && lowStock.isEmpty)
                Padding(
                  padding: EdgeInsets.all(24),
                  child: Column(
                    children: [
                      Icon(Icons.check_circle_outline,
                          color: Theme.of(context).colorScheme.primary,
                          size: 50),
                      SizedBox(height: 10),
                      Text('No matching alerts',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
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
                  _alert(
                    item,
                    title: 'Missed medicine',
                    description: 'This dose was recorded as missed.',
                    details:
                        '${item['doseDate']} at ${item['scheduledTime']} IST',
                    icon: Icons.event_busy_outlined,
                    color: const Color(0xFFB91C1C),
                  ),
              ],
              if (unconfirmed.isNotEmpty) ...[
                _heading('Unconfirmed doses - Today'),
                for (final item in unconfirmed)
                  _alert(
                    item,
                    title: 'Intake not confirmed',
                    description:
                        'The scheduled time has passed, but intake has not been confirmed.',
                    details:
                        '${item['doseDate']} at ${item['scheduledTime']} IST',
                    icon: Icons.schedule,
                    color: const Color(0xFFB45309),
                  ),
              ],
              if (lowStock.isNotEmpty) ...[
                _heading('Low medicine supply'),
                for (final item in lowStock)
                  _alert(
                    item,
                    title: 'Low supply',
                    description:
                        '${_number(item['remainingQuantity'])} ${_unit(item['stockUnit'])} remaining.',
                    details: 'Check the actual medicine supply.',
                    icon: Icons.inventory_2_outlined,
                    color: Theme.of(context).colorScheme.tertiary,
                  ),
              ],
              const SizedBox(height: 16),
              Text(
                'Alerts reflect saved records only. Each category shows up to 100 records. '
                'Unconfirmed does not mean missed. Do not change prescribed treatment '
                'based on these alerts.',
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 12),
              ),
              const SizedBox(height: 16),
            ],
          ],
        ),
      ),
    );
  }
}
