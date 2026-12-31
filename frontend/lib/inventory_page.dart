import 'package:flutter/material.dart';
import 'api.dart';

const _units = <String, String>{
  'TABLET': 'Tablets',
  'CAPSULE': 'Capsules',
  'ML': 'mL',
  'PUFF': 'Puffs',
  'DROP': 'Drops',
  'UNIT': 'Units',
  'OTHER': 'Other',
};

enum _EditMode { setup, settings, refill, adjustment }

String _text(dynamic value) => value?.toString() ?? '';

bool _flag(dynamic value) =>
    value == true ||
    value == 1 ||
    value == '1' ||
    value.toString().toLowerCase() == 'true';

num? _numberValue(dynamic value) {
  if (value is num) return value;
  return num.tryParse(_text(value));
}

String _quantity(dynamic value) {
  final n = _numberValue(value);
  if (n == null || !n.isFinite) return '—';
  return n.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
}

String _editableQuantity(dynamic value) =>
    value == null ? '' : _quantity(value);

String _unitLabel(dynamic value) => _units[_text(value)] ?? _text(value);

List<Map<String, dynamic>> _rows(dynamic data) {
  if (data is! List) {
    throw const FormatException('Could not read medicine supply information.');
  }
  return data.map((item) => Map<String, dynamic>.from(item as Map)).toList();
}

class InventoryPage extends StatefulWidget {
  final Api api;
  const InventoryPage({super.key, required this.api});

  @override
  State<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends State<InventoryPage> {
  final search = TextEditingController();
  List<Map<String, dynamic>> items = [];
  bool busy = false;
  bool loaded = false;
  String? error;
  String filter = 'all';

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void notify(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(text)),
      );
    }
  }

  Future<void> fetch() async {
    final data = _rows(await widget.api.request('GET', '/inventory'));
    if (!mounted) return;
    setState(() {
      items = data;
      loaded = true;
      error = null;
    });
  }

  Future<void> load() async {
    if (busy || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await fetch();
    } catch (e) {
      if (mounted) setState(() => error = userError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit(
    Map<String, dynamic> item,
    _EditMode mode,
  ) async {
    if (busy || !loaded || error != null) return;
    final id = _text(item['medicationId']);
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _InventoryEditor(item: item, mode: mode),
    );
    if (payload == null || !mounted) return;

    final (method, suffix, message) = switch (mode) {
      _EditMode.setup => ('POST', 'setup', 'Medicine count saved.'),
      _EditMode.settings => (
          'PUT',
          'settings',
          'Medicine count settings saved.'
        ),
      _EditMode.refill => ('POST', 'refills', 'More medicine added.'),
      _EditMode.adjustment => ('PUT', 'stock', 'Medicine count updated.'),
    };

    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.api.request(
        method,
        '/inventory/$id/$suffix',
        payload,
      );
      notify(message);
      try {
        await fetch();
      } catch (e) {
        if (mounted) {
          setState(() =>
              error = 'Change saved, but refresh failed: ${userError(e)}');
        }
      }
    } catch (e) {
      notify('Unable to save: ${userError(e)}');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void showHistory(Map<String, dynamic> item) {
    if (busy) return;
    showDialog<void>(
      context: context,
      builder: (_) => _InventoryHistoryDialog(api: widget.api, item: item),
    );
  }

  List<Map<String, dynamic>> get filtered {
    final q = search.text.trim().toLowerCase();
    return items.where((item) {
      if (q.isNotEmpty &&
          !_text(item['name']).toLowerCase().contains(q) &&
          !_text(item['doseLabel']).toLowerCase().contains(q)) {
        return false;
      }
      if (filter == 'low') {
        return _flag(item['configured']) && _flag(item['lowStock']);
      }
      if (filter == 'setup') return !_flag(item['configured']);
      return true;
    }).toList();
  }

  Widget summaryTile(String label, int count, Color color) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 14),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.09),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              Text(
                '$count',
                style: TextStyle(
                  color: color,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurface)),
            ],
          ),
        ),
      );

  Widget smallMetric(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
                child: Text(label,
                    style: TextStyle(
                        color:
                            Theme.of(context).colorScheme.onSurfaceVariant))),
            const SizedBox(width: 10),
            Flexible(
              child: Text(value,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.onSurface)),
            ),
          ],
        ),
      );

  Widget badge(String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(30),
        ),
        child: Text(label,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            )),
      );

  Widget itemCard(Map<String, dynamic> item) {
    final configured = _flag(item['configured']);
    final low = _flag(item['lowStock']);
    final stock = _numberValue(item['stockQuantity']);
    final empty = configured && stock != null && stock == 0;
    final unit = _unitLabel(item['stockUnit']);
    final canEdit = !busy && error == null;
    final Color stockColor = empty
        ? const Color(0xFFB91C1C)
        : low
            ? const Color(0xFFB45309)
            : Theme.of(context).colorScheme.primary;

    return Card(
      color: Theme.of(context).colorScheme.surface,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 13),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(Icons.medication_outlined,
                      color: Theme.of(context).colorScheme.primary),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_text(item['name']),
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).colorScheme.onSurface,
                          )),
                      if (_text(item['doseLabel']).isNotEmpty)
                        Text(_text(item['doseLabel']),
                            style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant)),
                    ],
                  ),
                ),
                if (configured)
                  PopupMenuButton<_EditMode>(
                    enabled: canEdit,
                    onSelected: (mode) => edit(item, mode),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: _EditMode.settings,
                        child: Text('Edit medicine count settings'),
                      ),
                      PopupMenuItem(
                        value: _EditMode.adjustment,
                        child: Text('Update medicine count'),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 14),
            if (!configured) ...[
              badge('Not set up', const Color(0xFFB45309)),
              const SizedBox(height: 9),
              Text(
                  'Tell us how much medicine you have and how much you use each time.'),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: canEdit ? () => edit(item, _EditMode.setup) : null,
                icon: const Icon(Icons.inventory_2_outlined),
                label: Text('Set medicine count'),
              ),
            ] else ...[
              badge(
                empty
                    ? 'None left (recorded)'
                    : low
                        ? 'Running low'
                        : 'Medicine available',
                stockColor,
              ),
              const SizedBox(height: 10),
              Text(
                '${_quantity(item['stockQuantity'])} $unit',
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                  color: stockColor,
                ),
              ),
              Text('Medicine left (estimated)',
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 8),
              smallMetric(
                'Amount used each time',
                '${_quantity(item['doseQuantity'])} $unit',
              ),
              smallMetric(
                'Alert when this much is left',
                '${_quantity(item['lowStockThreshold'])} $unit',
              ),
              if (low)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.tertiaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Check how much medicine you actually have. '
                    'Buy more if needed. Do not change your prescribed medicine schedule.',
                    style: TextStyle(
                        fontSize: 12,
                        color:
                            Theme.of(context).colorScheme.onTertiaryContainer),
                  ),
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  FilledButton.icon(
                    onPressed:
                        canEdit ? () => edit(item, _EditMode.refill) : null,
                    icon: const Icon(Icons.add),
                    label: Text('Add more medicine'),
                  ),
                  OutlinedButton.icon(
                    onPressed: busy ? null : () => showHistory(item),
                    icon: const Icon(Icons.history),
                    label: Text('Supply history'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final configured = items.where((i) => _flag(i['configured'])).length;
    final low = items
        .where((i) => _flag(i['configured']) && _flag(i['lowStock']))
        .length;
    final visible = filtered;
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'Medicine supply',
            style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontSize: 26,
                fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text('See how much medicine you have left and when to buy more.',
              style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
          const SizedBox(height: 14),
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            Container(
              padding: const EdgeInsets.all(13),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(error!,
                      style: TextStyle(
                          color:
                              Theme.of(context).colorScheme.onErrorContainer)),
                  TextButton.icon(
                    onPressed: busy ? null : load,
                    icon: const Icon(Icons.refresh),
                    label: Text('Retry'),
                  ),
                ],
              ),
            ),
          if (loaded) ...[
            Row(
              children: [
                summaryTile('Being tracked', configured,
                    Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                summaryTile('Running low', low, const Color(0xFFB45309)),
                const SizedBox(width: 8),
                summaryTile('Not set up', items.length - configured,
                    const Color(0xFF526B73)),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: search,
              decoration: const InputDecoration(
                labelText: 'Search medicine',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 7,
              runSpacing: 6,
              children: [
                for (final item in const [
                  ('all', 'All medicines'),
                  ('low', 'Running low'),
                  ('setup', 'Not set up'),
                ])
                  ChoiceChip(
                    label: Text(item.$2),
                    selected: filter == item.$1,
                    onSelected: (_) => setState(() => filter = item.$1),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Text('Add a medicine in My medicines first.'),
              )
            else if (visible.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Text('No matching medicines found.'),
              ),
            for (final item in visible) itemCard(item),
            const SizedBox(height: 8),
            Text(
              'The amount left is estimated from the doses you mark as taken. '
              'Check your actual medicine count if it is different. '
              'Alerts appear here in the app.',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

class _InventoryEditor extends StatefulWidget {
  const _InventoryEditor({required this.item, required this.mode});
  final Map<String, dynamic> item;
  final _EditMode mode;

  @override
  State<_InventoryEditor> createState() => _InventoryEditorState();
}

class _InventoryEditorState extends State<_InventoryEditor> {
  final form = GlobalKey<FormState>();
  final stock = TextEditingController();
  final dose = TextEditingController();
  final threshold = TextEditingController();
  final refill = TextEditingController();
  final notes = TextEditingController();
  String unit = 'TABLET';

  @override
  void initState() {
    super.initState();
    stock.text = _editableQuantity(widget.item['stockQuantity']);
    dose.text = _editableQuantity(widget.item['doseQuantity']);
    threshold.text = _editableQuantity(widget.item['lowStockThreshold']);
    final existingUnit = _text(widget.item['stockUnit']);
    if (_units.containsKey(existingUnit)) unit = existingUnit;
  }

  @override
  void dispose() {
    stock.dispose();
    dose.dispose();
    threshold.dispose();
    refill.dispose();
    notes.dispose();
    super.dispose();
  }

  String? validateQuantity(String? input, {required bool positive}) {
    final text = input?.trim() ?? '';
    final n = double.tryParse(text);
    if (!RegExp(r'^\d{1,9}(\.\d{1,3})?$').hasMatch(text) ||
        n == null ||
        !n.isFinite ||
        n < 0 ||
        (positive && n <= 0)) {
      return positive
          ? 'Enter an amount greater than zero (up to 3 decimal places).'
          : 'Enter zero or a larger amount (up to 3 decimal places).';
    }
    return null;
  }

  Widget quantityField(
    TextEditingController controller,
    String label, {
    bool positive = false,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontWeight: FontWeight.w600,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 7),
            TextFormField(
              controller: controller,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                hintText: 'Enter amount',
                suffixText: _unitLabel(unit),
              ),
              validator: (value) => validateQuantity(value, positive: positive),
            ),
          ],
        ),
      );

  String get title => switch (widget.mode) {
        _EditMode.setup => 'How much medicine do you have?',
        _EditMode.settings => 'Edit medicine count settings',
        _EditMode.refill => 'Add more medicine',
        _EditMode.adjustment => 'Update medicine count',
      };

  void submit() {
    if (form.currentState?.validate() != true) return;
    final Map<String, dynamic> payload = switch (widget.mode) {
      _EditMode.setup => {
          'initialStock': double.parse(stock.text.trim()),
          'doseQuantity': double.parse(dose.text.trim()),
          'stockUnit': unit,
          'lowStockThreshold': double.parse(threshold.text.trim()),
        },
      _EditMode.settings => {
          'doseQuantity': double.parse(dose.text.trim()),
          'lowStockThreshold': double.parse(threshold.text.trim()),
        },
      _EditMode.refill => {
          'quantity': double.parse(refill.text.trim()),
          'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
        },
      _EditMode.adjustment => {
          'stockQuantity': double.parse(stock.text.trim()),
          'notes': notes.text.trim(),
        },
    };
    Navigator.pop(context, payload);
  }

  @override
  Widget build(BuildContext context) {
    final mode = widget.mode;
    final config = mode == _EditMode.setup || mode == _EditMode.settings;
    return AlertDialog(
      scrollable: true,
      title: Text(title),
      content: SizedBox(
        width: 340,
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_text(widget.item['name']),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.onSurface,
                  )),
              if (_text(widget.item['doseLabel']).isNotEmpty)
                Text('Saved dose: ${widget.item['doseLabel']}'),
              const SizedBox(height: 12),
              if (mode == _EditMode.setup) ...[
                Text(
                  'How do you count your medicine?',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 7),
                DropdownButtonFormField<String>(
                  initialValue: unit,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Select type'),
                  items: [
                    for (final entry in _units.entries)
                      DropdownMenuItem(
                          value: entry.key, child: Text(entry.value)),
                  ],
                  onChanged: (value) {
                    if (value == null || value == unit) return;
                    setState(() {
                      unit = value;
                      stock.clear();
                      dose.clear();
                      threshold.clear();
                    });
                  },
                ),
                const SizedBox(height: 12),
                quantityField(stock, 'How much medicine is left?'),
              ],
              if (config) ...[
                quantityField(dose, 'How much do you use each time?',
                    positive: true),
                Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    'Use the amount in your existing medicine instructions. '
                    'This setting only tracks the amount left; it does not change your dose.',
                    style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
                quantityField(threshold,
                    'Show a low-medicine alert when this much is left'),
                Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    'The alert will appear on your Medicine supply screen.',
                    style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
                if (mode == _EditMode.settings)
                  Text(
                      'The way this medicine is counted stays the same after setup.',
                      style: TextStyle(
                          fontSize: 12,
                          color:
                              Theme.of(context).colorScheme.onSurfaceVariant)),
              ],
              if (mode == _EditMode.refill) ...[
                quantityField(refill, 'How much more did you get?',
                    positive: true),
                TextFormField(
                  controller: notes,
                  maxLength: 500,
                  maxLines: 2,
                  decoration:
                      const InputDecoration(labelText: 'Notes (optional)'),
                ),
              ],
              if (mode == _EditMode.adjustment) ...[
                Text(
                    'Check your medicine and enter the total amount you have now.'),
                const SizedBox(height: 12),
                quantityField(stock, 'How much medicine do you have now?'),
                TextFormField(
                  controller: notes,
                  maxLength: 500,
                  maxLines: 2,
                  decoration: const InputDecoration(
                      labelText: 'Why are you changing the count?'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Please tell us why the count changed.'
                      : null,
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: Text('Cancel')),
        FilledButton(
          onPressed: submit,
          child:
              Text(mode == _EditMode.refill ? 'Save added medicine' : 'Save'),
        ),
      ],
    );
  }
}

class _InventoryHistoryDialog extends StatefulWidget {
  const _InventoryHistoryDialog({required this.api, required this.item});
  final Api api;
  final Map<String, dynamic> item;

  @override
  State<_InventoryHistoryDialog> createState() =>
      _InventoryHistoryDialogState();
}

class _InventoryHistoryDialogState extends State<_InventoryHistoryDialog> {
  late Future<List<Map<String, dynamic>>> history;

  static const labels = <String, String>{
    'INITIAL': 'Starting count',
    'REFILL': 'More medicine added',
    'ADJUSTMENT': 'Count updated',
    'DOSE_TAKEN': 'Dose marked taken',
    'DOSE_REVERSED': 'Dose confirmation corrected',
  };

  @override
  void initState() {
    super.initState();
    history = fetch();
  }

  Future<List<Map<String, dynamic>>> fetch() async => _rows(
        await widget.api.request(
          'GET',
          '/inventory/${widget.item['medicationId']}/history',
        ),
      );

  Widget historyItem(Map<String, dynamic> row) {
    final change = _numberValue(row['quantityChange']) ?? 0;
    final expected = _numberValue(row['expectedDoseQuantity']);
    final movementType = _text(row['movementType']);
    final discrepancy = movementType == 'DOSE_TAKEN' &&
        expected != null &&
        change.abs() < expected;
    final changeColor = change < 0
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.primary;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF2F7F8),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                  child: Text(labels[movementType] ?? movementType,
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.onSurface))),
              Text(
                '${change > 0 ? '+' : ''}${_quantity(change)}',
                style:
                    TextStyle(color: changeColor, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
              'Medicine left after this: ${_quantity(row['stockAfter'])} ${_unitLabel(widget.item['stockUnit'])}'),
          if (_text(row['createdAt']).isNotEmpty)
            Text(_text(row['createdAt']),
                style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          if (_text(row['doseDate']).isNotEmpty)
            Text('Scheduled date: ${row['doseDate']}',
                style: TextStyle(fontSize: 12)),
          if (discrepancy)
            Text(
                'Amount not accounted for: ${_quantity(expected - change.abs())} units. Please check your actual supply.',
                style: TextStyle(
                    color: Color(0xFFB45309), fontWeight: FontWeight.bold)),
          if (_text(row['notes']).isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(_text(row['notes']))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Medicine supply history'),
        content: SizedBox(
          width: 360,
          height: 400,
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: history,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                    child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(userError(snapshot.error),
                        textAlign: TextAlign.center),
                    TextButton(
                        onPressed: () => setState(() => history = fetch()),
                        child: Text('Retry')),
                  ],
                ));
              }
              final records = snapshot.data ?? [];
              if (records.isEmpty)
                return const Center(
                    child: Text('No supply changes recorded yet.'));
              return ListView(
                children: [
                  Text(_text(widget.item['name']),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onSurface,
                      )),
                  const SizedBox(height: 10),
                  for (final row in records) historyItem(row),
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: Text('Close')),
        ],
      );
}
