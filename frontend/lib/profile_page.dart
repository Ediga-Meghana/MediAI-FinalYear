import 'package:flutter/material.dart';
import 'api.dart';
import 'phone_validation.dart';

class ProfilePage extends StatefulWidget {
  final Api api;

  const ProfilePage({
    super.key,
    required this.api,
  });

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final form = GlobalKey<FormState>();
  final fields = <String, TextEditingController>{};

  // ================= FIELD DEFINITIONS =================

  static const personalFields = [
    ('ageGroup', 'Age group', 20, 1),
    ('gender', 'Gender', 40, 1),
    ('occupation', 'Occupation', 100, 1),
    ('medicalConditions', 'Known medical conditions', 1000, 4),
    ('medicationAllergies', 'Medication allergies', 1000, 3),
    ('foodAllergies', 'Food allergies', 1000, 3),
    ('medicalHistory', 'Previous medical history', 2000, 4),
    ('doctorInstructions', 'Existing doctor instructions', 2000, 3),
    ('medicationDifficulties', 'Medication difficulties', 1000, 3),
  ];

  static const lifestyleFields = [
    ('activityLevel', 'Physical activity level', 30, 1),
    ('dietaryPreference', 'Dietary preference', 60, 1),
    ('waterIntakeHabit', 'Water intake habits', 120, 1),
    ('smokingStatus', 'Smoking status', 50, 1),
    ('alcoholStatus', 'Alcohol status', 50, 1),
    ('dailyRoutine', 'Daily routine', 1000, 3),
    ('lifestyleNotes', 'Additional lifestyle notes', 1000, 3),
  ];

  static const languages = [
    'English',
    'Telugu',
    'Hindi',
    'Tamil',
    'Kannada',
    'Malayalam',
    'Marathi',
    'Bengali',
    'Urdu',
    'Gujarati',
    'Odia',
    'Punjabi',
  ];

  // ================= SINGLE CHOICE OPTIONS =================

  static const singleOptions = <String, List<String>>{
    'ageGroup': [
      'Below 18',
      '18-25',
      '26-40',
      '41-60',
      'Above 60',
      'Prefer not to say',
    ],
    'gender': [
      'Male',
      'Female',
      'Non-binary',
      'Prefer not to say',
    ],
    'occupation': [
      'Student',
      'Employee',
      'Self-employed',
      'Homemaker',
      'Retired',
      'Not employed',
      'Prefer not to say',
    ],
    'activityLevel': [
      'Sedentary',
      'Lightly active',
      'Moderately active',
      'Highly active',
      'Prefer not to say',
    ],
    'dietaryPreference': [
      'Vegetarian',
      'Non-vegetarian',
      'Vegan',
      'Eggetarian',
      'No preference',
    ],
    'waterIntakeHabit': [
      'Regular water intake',
      'Sometimes forget to drink',
      'Often forget to drink',
      'Following a prescribed plan',
      'Not sure',
    ],
    'smokingStatus': [
      'Never smoked',
      'Former smoker',
      'Occasional smoker',
      'Current smoker',
      'Prefer not to say',
    ],
    'alcoholStatus': [
      'Never',
      'Occasionally',
      'Regularly',
      'Former drinker',
      'Prefer not to say',
    ],
    'preferredLanguage': languages,
    'reminderLanguage': languages,
  };

  // ================= MULTIPLE CHOICE OPTIONS =================

  static const multipleOptions = <String, List<String>>{
    'medicalConditions': [
      'None known',
      'Diabetes',
      'High blood pressure',
      'Low blood pressure',
      'Asthma',
      'Thyroid disorder',
      'Heart disease',
      'Kidney disease',
      'Arthritis',
      'Migraine',
      'Epilepsy',
      'Anemia',
      'High cholesterol',
    ],
    'medicationAllergies': [
      'None known',
      'Penicillin',
      'Aspirin',
      'Ibuprofen',
      'Sulfonamide antibiotics',
    ],
    'foodAllergies': [
      'None known',
      'Peanuts',
      'Tree nuts',
      'Milk',
      'Eggs',
      'Wheat',
      'Soy',
      'Fish',
      'Shellfish',
      'Sesame',
    ],
    'medicalHistory': [
      'None known',
      'Previous surgery',
      'Previous hospitalization',
      'Previous major illness',
      'Previous injury',
      'Ongoing medical treatment',
    ],
    'medicationDifficulties': [
      'None',
      'Forgetting medication',
      'Difficulty swallowing tablets',
      'Difficulty reading labels',
      'Understanding instructions',
      'Managing multiple medicines',
      'Remembering medication timings',
      'Medication availability',
      'Medication cost',
      'Physical accessibility difficulties',
    ],
    'dailyRoutine': [
      'Student routine',
      'Office work',
      'Work from home',
      'Night shifts',
      'Rotating shifts',
      'Household work',
      'Regular exercise',
      'Irregular schedule',
      'Retired lifestyle',
    ],
  };

  String name = '';
  String email = '';

  bool busy = false;
  bool loaded = false;
  bool editing = false;

  String? error;

  Map<String, dynamic> savedProfile = <String, dynamic>{};

  bool reminderSound = true;
  bool reminderVibration = true;
  bool largeTextMode = false;
  bool simpleInterfaceMode = false;

  String timeFormat = '24H';

  List<Map<String, dynamic>> contacts = [];

  // ================= INITIALIZATION =================

  @override
  void initState() {
    super.initState();

    for (final field in personalFields) {
      fields[field.$1] = TextEditingController();
    }

    for (final field in lifestyleFields) {
      fields[field.$1] = TextEditingController();
    }

    for (final key in [
      'sleepHours',
      'wakeUpTime',
      'bedtime',
      'preferredLanguage',
      'reminderLanguage',
    ]) {
      fields[key] = TextEditingController();
    }

    loadProfile();
  }

  @override
  void dispose() {
    for (final controller in fields.values) {
      controller.dispose();
    }

    super.dispose();
  }

  void message(String text) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  String? optionalValue(String key) {
    final value = fields[key]!.text.trim();
    return value.isEmpty ? null : value;
  }

  bool readBoolean(dynamic value, bool fallback) {
    if (value == null) return fallback;

    return value == true ||
        value == 1 ||
        value == '1' ||
        value.toString().toLowerCase() == 'true';
  }

  Map<String, dynamic> asMap(dynamic data) {
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  List<Map<String, dynamic>> readContacts(dynamic data) {
    return (data as List? ?? [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  // ================= LOAD PROFILE =================

  void applyProfile(Map<String, dynamic> response) {
    savedProfile = Map<String, dynamic>.from(response);
    final personal = asMap(response['personal']);
    final lifestyle = asMap(response['lifestyle']);
    final preferences = asMap(response['preferences']);

    name = response['name']?.toString() ?? '';
    email = response['email']?.toString() ?? '';

    for (final field in personalFields) {
      fields[field.$1]!.text = personal[field.$1]?.toString() ?? '';
    }

    for (final field in lifestyleFields) {
      fields[field.$1]!.text = lifestyle[field.$1]?.toString() ?? '';
    }

    for (final key in [
      'sleepHours',
      'wakeUpTime',
      'bedtime',
    ]) {
      fields[key]!.text = lifestyle[key]?.toString() ?? '';
    }

    fields['preferredLanguage']!.text =
        preferences['preferredLanguage']?.toString() ?? 'English';

    fields['reminderLanguage']!.text =
        preferences['reminderLanguage']?.toString() ?? 'English';

    reminderSound = readBoolean(
      preferences['reminderSound'],
      true,
    );

    reminderVibration = readBoolean(
      preferences['reminderVibration'],
      true,
    );

    largeTextMode = readBoolean(
      preferences['largeTextMode'],
      false,
    );

    simpleInterfaceMode = readBoolean(
      preferences['simpleInterfaceMode'],
      false,
    );

    timeFormat = preferences['timeFormat'] == '12H' ? '12H' : '24H';

    contacts = readContacts(
      response['emergencyContacts'],
    );
  }

  Future<void> loadProfile() async {
    if (busy) return;

    setState(() {
      busy = true;
      error = null;
    });

    try {
      final response = await widget.api.request(
        'GET',
        '/profile',
      );

      if (!mounted) return;

      setState(() {
        applyProfile(asMap(response));
        loaded = true;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          error = userError(e);
          loaded = false;
        });
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  // ================= VALIDATION =================

  bool validateAllFields() {
    for (final field in [
      ...personalFields,
      ...lifestyleFields,
    ]) {
      final value = fields[field.$1]!.text.trim();

      if (value.length > field.$3) {
        message(
          '${field.$2} must contain no more than '
          '${field.$3} characters.',
        );
        return false;
      }

      final options = multipleOptions[field.$1];

      final exclusive = options?.contains('None known') == true
          ? 'None known'
          : options?.contains('None') == true
              ? 'None'
              : null;

      final entries = value
          .split('\n')
          .map((item) => item.trim().toLowerCase())
          .where((item) => item.isNotEmpty)
          .toSet();

      if (exclusive != null &&
          entries.contains(exclusive.toLowerCase()) &&
          entries.length > 1) {
        message(
          'Please check ${field.$2}. '
          '$exclusive cannot be combined with other entries.',
        );
        return false;
      }
    }

    for (final key in [
      'preferredLanguage',
      'reminderLanguage',
    ]) {
      if (fields[key]!.text.trim().length > 40) {
        message('Language must not exceed 40 characters.');
        return false;
      }
    }

    return true;
  }

  // ================= SAVE PROFILE =================

  Future<void> saveProfile() async {
    if (busy || !loaded) return;

    FocusScope.of(context).unfocus();

    if (form.currentState?.validate() != true || !validateAllFields()) {
      return;
    }

    final sleepText = optionalValue('sleepHours');
    double? sleepHours;

    if (sleepText != null) {
      sleepHours = double.tryParse(sleepText);

      if (sleepHours == null ||
          !sleepHours.isFinite ||
          sleepHours < 0 ||
          sleepHours > 24 ||
          !RegExp(r'^\d{1,2}(\.\d)?$').hasMatch(sleepText)) {
        message(
          'Enter sleep hours between 0 and 24, '
          'using at most one decimal place.',
        );
        return;
      }
    }

    final personal = <String, dynamic>{
      for (final field in personalFields) field.$1: optionalValue(field.$1),
    };

    final lifestyle = <String, dynamic>{
      for (final field in lifestyleFields) field.$1: optionalValue(field.$1),
      'sleepHours': sleepHours,
      'wakeUpTime': optionalValue('wakeUpTime'),
      'bedtime': optionalValue('bedtime'),
    };

    final preferences = <String, dynamic>{
      'preferredLanguage': optionalValue('preferredLanguage') ?? 'English',
      'reminderLanguage': optionalValue('reminderLanguage') ?? 'English',
      'reminderSound': reminderSound,
      'reminderVibration': reminderVibration,
      'largeTextMode': largeTextMode,
      'simpleInterfaceMode': simpleInterfaceMode,
      'timeFormat': timeFormat,
    };

    setState(() {
      busy = true;
      error = null;
    });

    try {
      final response = await widget.api.request(
        'PUT',
        '/profile',
        {
          'personal': personal,
          'lifestyle': lifestyle,
          'preferences': preferences,
        },
      );

      if (!mounted) return;

      setState(() {
        applyProfile(asMap(response));
        editing = false;
      });

      message('Health profile saved successfully.');
    } catch (e) {
      message('Profile save failed: ${userError(e)}');
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  // ================= REUSABLE INPUT FIELD =================

  Widget inputField(
    String key,
    String label, {
    int maxLength = 100,
    int lines = 1,
    TextInputType? keyboardType,
  }) {
    final choices = singleOptions[key] ?? multipleOptions[key];

    if (choices != null) {
      return ProfileChoiceField(
        key: ValueKey(key),
        controller: fields[key]!,
        label: label,
        options: choices,
        maxLength: maxLength,
        enabled: !busy,
        multiple: multipleOptions.containsKey(key),
        useChips: [
          'gender',
          'activityLevel',
          'smokingStatus',
          'alcoholStatus',
        ].contains(key),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        controller: fields[key],
        enabled: !busy,
        maxLength: maxLength,
        maxLines: lines,
        keyboardType: keyboardType,
        decoration: InputDecoration(
          labelText: label,
          alignLabelWithHint: lines > 1,
          counterText: '',
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  // ================= TIME PICKER =================

  Future<void> pickTime(String key) async {
    final existing = fields[key]!.text.split(':');

    TimeOfDay initialTime = TimeOfDay.now();

    if (existing.length >= 2) {
      final hour = int.tryParse(existing[0]);
      final minute = int.tryParse(existing[1]);

      if (hour != null &&
          minute != null &&
          hour >= 0 &&
          hour <= 23 &&
          minute >= 0 &&
          minute <= 59) {
        initialTime = TimeOfDay(
          hour: hour,
          minute: minute,
        );
      }
    }

    final selected = await showTimePicker(
      context: context,
      initialTime: initialTime,
    );

    if (selected == null || !mounted) return;

    final hour = selected.hour.toString().padLeft(2, '0');

    final minute = selected.minute.toString().padLeft(2, '0');

    setState(() {
      fields[key]!.text = '$hour:$minute';
    });
  }

  Widget timeField(String key, String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        controller: fields[key],
        enabled: !busy,
        readOnly: true,
        onTap: () => pickTime(key),
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          prefixIcon: const Icon(Icons.schedule),
          suffixIcon: IconButton(
            tooltip: 'Clear time',
            onPressed: busy
                ? null
                : () {
                    fields[key]!.clear();
                  },
            icon: const Icon(Icons.clear),
          ),
        ),
      ),
    );
  }

  // ================= PROFILE SECTION =================

  Widget section(
    String title,
    IconData icon,
    List<Widget> children,
  ) {
    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.surface,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: ExpansionTile(
        maintainState: true,
        tilePadding: const EdgeInsets.symmetric(horizontal: 14),
        leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
        title: Text(
          title,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
        children: children,
      ),
    );
  }

  // ================= EMERGENCY CONTACTS =================

  Future<void> refreshContacts() async {
    final response = await widget.api.request(
      'GET',
      '/profile',
    );

    if (!mounted) return;

    setState(() {
      contacts = readContacts(
        asMap(response)['emergencyContacts'],
      );
      savedProfile['emergencyContacts'] = contacts
          .map((contact) => Map<String, dynamic>.from(contact))
          .toList();
    });
  }

  Future<void> editContact([
    Map<String, dynamic>? contact,
  ]) async {
    if (busy) return;

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => EmergencyContactDialog(
        contact: contact,
      ),
    );

    if (result == null || !mounted) return;

    setState(() => busy = true);

    try {
      await widget.api.request(
        contact == null ? 'POST' : 'PUT',
        contact == null
            ? '/profile/emergency-contacts'
            : '/profile/emergency-contacts/${contact['id']}',
        result,
      );

      await refreshContacts();

      message('Emergency contact saved.');
    } catch (e) {
      message('Contact update failed: ${userError(e)}');
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> removeContact(
    Map<String, dynamic> contact,
  ) async {
    if (busy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Remove contact?'),
        content: Text(
          'Remove ${contact['contactName']} '
          'from your emergency contacts?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text('Remove'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => busy = true);

    try {
      await widget.api.request(
        'DELETE',
        '/profile/emergency-contacts/${contact['id']}',
      );

      await refreshContacts();

      message('Emergency contact removed.');
    } catch (e) {
      message('Unable to remove contact: ${userError(e)}');
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Widget contactCard(Map<String, dynamic> contact) {
    final primary = readBoolean(
      contact['primaryContact'],
      false,
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor:
                    Theme.of(context).colorScheme.secondaryContainer,
                child: Icon(
                  Icons.person_outline,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  contact['contactName'].toString(),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Edit contact',
                onPressed: busy ? null : () => editContact(contact),
                icon: const Icon(Icons.edit_outlined),
              ),
              IconButton(
                tooltip: 'Delete contact',
                onPressed: busy ? null : () => removeContact(contact),
                icon: const Icon(
                  Icons.delete_outline,
                  color: Colors.red,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(contact['relationship']?.toString() ?? ''),
          Text(contact['phoneNumber'].toString()),
          if (primary)
            Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Primary contact',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget summaryField(String label, String value) {
    final trimmed = value.trim();
    final lowerLabel = label.toLowerCase();
    final icon = lowerLabel.contains('sleep')
        ? Icons.bedtime_outlined
        : lowerLabel.contains('wake') || lowerLabel.contains('bedtime')
            ? Icons.schedule_outlined
            : lowerLabel.contains('language')
                ? Icons.translate_outlined
                : lowerLabel.contains('allerg')
                    ? Icons.warning_amber_outlined
                    : lowerLabel.contains('medicine')
                        ? Icons.medication_outlined
                        : lowerLabel.contains('activity') ||
                                lowerLabel.contains('routine')
                            ? Icons.directions_walk_outlined
                            : lowerLabel.contains('water')
                                ? Icons.water_drop_outlined
                                : lowerLabel.contains('diet') ||
                                        lowerLabel.contains('food')
                                    ? Icons.restaurant_outlined
                                    : lowerLabel.contains('smok') ||
                                            lowerLabel.contains('alcohol')
                                        ? Icons.health_and_safety_outlined
                                        : Icons.info_outline;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
            child: Icon(
              icon,
              size: 17,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  softWrap: true,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  trimmed.isEmpty ? 'Not added' : trimmed,
                  softWrap: true,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget lifestyleGrid() {
    final fieldsToShow = <(String, String)>[
      ('Typical sleep hours', fields['sleepHours']!.text),
      ('Wake-up time', fields['wakeUpTime']!.text),
      ('Bedtime', fields['bedtime']!.text),
      for (final field in lifestyleFields) (field.$2, fields[field.$1]!.text),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 600
            ? 3
            : constraints.maxWidth >= 360
                ? 2
                : 1;
        const gap = 8.0;
        final itemWidth =
            (constraints.maxWidth - gap * (columns - 1)) / columns;

        return Wrap(
          spacing: gap,
          runSpacing: 2,
          children: [
            for (final field in fieldsToShow)
              SizedBox(
                width: itemWidth,
                child: summaryField(field.$1, field.$2),
              ),
          ],
        );
      },
    );
  }

  Widget buildSummary() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'My Health Profile',
          style: TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 6),
        const Text('Review your saved profile information.'),
        const SizedBox(height: 16),
        if (busy) const LinearProgressIndicator(),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: busy ? null : () => setState(() => editing = true),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Edit profile'),
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 25,
                backgroundColor: Theme.of(context)
                    .colorScheme
                    .onPrimary
                    .withValues(alpha: 0.24),
                child: Icon(
                  Icons.person_outline,
                  size: 29,
                  color: Theme.of(context).colorScheme.onPrimary,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isEmpty ? 'Patient account' : name,
                      softWrap: true,
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onPrimary,
                      ),
                    ),
                    if (email.isNotEmpty)
                      Text(
                        email,
                        softWrap: true,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onPrimary,
                        ),
                      ),
                    const SizedBox(height: 4),
                    Text(
                      'Patient account',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        section(
          'Personal information',
          Icons.person_outline,
          [
            for (final field in personalFields.take(3))
              summaryField(field.$2, fields[field.$1]!.text),
          ],
        ),
        section(
          'Medical information',
          Icons.medical_services_outlined,
          [
            for (final field in personalFields.skip(3))
              summaryField(field.$2, fields[field.$1]!.text),
            const Text(
              'This is information you have saved. It is not a diagnosis.',
            ),
          ],
        ),
        section(
          'Lifestyle information',
          Icons.self_improvement,
          [lifestyleGrid()],
        ),
        section(
          'Language and accessibility',
          Icons.accessibility_new,
          [
            summaryField(
                'Preferred language', fields['preferredLanguage']!.text),
            summaryField('Reminder language', fields['reminderLanguage']!.text),
            summaryField('Reminder sound', reminderSound ? 'On' : 'Off'),
            summaryField(
                'Reminder vibration', reminderVibration ? 'On' : 'Off'),
            summaryField('Large text mode', largeTextMode ? 'On' : 'Off'),
            summaryField(
                'Simple interface mode', simpleInterfaceMode ? 'On' : 'Off'),
            summaryField('Preferred time format',
                timeFormat == '12H' ? '12-hour' : '24-hour'),
          ],
        ),
        section(
          'Emergency contacts',
          Icons.contact_phone_outlined,
          [
            const Text(
              'MediAI does not automatically call or message these contacts.',
            ),
            const SizedBox(height: 12),
            for (final contact in contacts) contactCard(contact),
            if (contacts.isEmpty)
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text('No emergency contacts added.'),
              ),
            OutlinedButton.icon(
              onPressed: busy ? null : () => editContact(),
              icon: const Icon(Icons.person_add_alt),
              label: const Text('Add emergency contact'),
            ),
          ],
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  void cancelEditing() {
    FocusScope.of(context).unfocus();
    setState(() {
      applyProfile(savedProfile);
      editing = false;
    });
  }

  // ================= MAIN PROFILE INTERFACE =================

  @override
  Widget build(BuildContext context) {
    if (!loaded) {
      return Center(
        child: busy
            ? const CircularProgressIndicator()
            : Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      error ?? 'Unable to load profile.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: loadProfile,
                      child: Text('Retry'),
                    ),
                  ],
                ),
              ),
      );
    }

    if (!editing) return buildSummary();

    return Form(
      key: form,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'My Health Profile',
            style: TextStyle(
              fontSize: 27,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),

          const SizedBox(height: 6),

          Text(
            'Manage your personal information, '
            'health and lifestyle preferences.',
          ),

          const SizedBox(height: 16),

          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: busy ? null : cancelEditing,
              icon: const Icon(Icons.arrow_back),
              label: const Text('Cancel editing'),
            ),
          ),

          if (busy) const LinearProgressIndicator(),

          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              children: [
                CircleAvatar(
                  radius: 30,
                  backgroundColor: Theme.of(context)
                      .colorScheme
                      .onPrimary
                      .withValues(alpha: 0.24),
                  child: Icon(
                    Icons.person_outline,
                    size: 33,
                    color: Theme.of(context).colorScheme.onPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  name,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.onPrimary,
                  ),
                ),
                Text(
                  email,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Patient account',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onPrimary,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),

          Text(
            'All health details are optional. '
            'Choose an option or enter your own information.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),

          const SizedBox(height: 16),

          // PERSONAL INFORMATION

          section(
            'Personal information',
            Icons.person_outline,
            [
              for (final field in personalFields.take(3))
                inputField(
                  field.$1,
                  field.$2,
                  maxLength: field.$3,
                  lines: field.$4,
                ),
            ],
          ),

          // MEDICAL INFORMATION

          section(
            'Medical information',
            Icons.medical_services_outlined,
            [
              for (final field in personalFields.skip(3))
                inputField(
                  field.$1,
                  field.$2,
                  maxLength: field.$3,
                  lines: field.$4,
                ),
              Text(
                'Only enter medical information already '
                'known to you. These options do not '
                'provide a medical diagnosis.',
              ),
            ],
          ),

          // LIFESTYLE INFORMATION

          section(
            'Lifestyle information',
            Icons.self_improvement,
            [
              inputField(
                'sleepHours',
                'Typical sleep hours',
                maxLength: 4,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
              ),
              timeField(
                'wakeUpTime',
                'Wake-up time',
              ),
              timeField(
                'bedtime',
                'Bedtime',
              ),
              for (final field in lifestyleFields)
                inputField(
                  field.$1,
                  field.$2,
                  maxLength: field.$3,
                  lines: field.$4,
                ),
            ],
          ),

          // LANGUAGE AND ACCESSIBILITY

          section(
            'Language and accessibility',
            Icons.accessibility_new,
            [
              inputField(
                'preferredLanguage',
                'Preferred language',
                maxLength: 40,
              ),
              inputField(
                'reminderLanguage',
                'Reminder language',
                maxLength: 40,
              ),
              SwitchListTile(
                title: Text('Reminder sound'),
                secondary: const Icon(Icons.volume_up_outlined),
                value: reminderSound,
                onChanged: busy
                    ? null
                    : (value) {
                        setState(
                          () => reminderSound = value,
                        );
                      },
              ),
              SwitchListTile(
                title: Text('Reminder vibration'),
                secondary: const Icon(Icons.vibration),
                value: reminderVibration,
                onChanged: busy
                    ? null
                    : (value) {
                        setState(
                          () => reminderVibration = value,
                        );
                      },
              ),
              SwitchListTile(
                title: Text('Large text mode'),
                secondary: const Icon(Icons.text_increase),
                value: largeTextMode,
                onChanged: busy
                    ? null
                    : (value) {
                        setState(
                          () => largeTextMode = value,
                        );
                      },
              ),
              SwitchListTile(
                title: Text('Simple interface mode'),
                value: simpleInterfaceMode,
                onChanged: busy
                    ? null
                    : (value) {
                        setState(
                          () => simpleInterfaceMode = value,
                        );
                      },
              ),
              const SizedBox(height: 12),
              Text(
                'Preferred time format',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: '12H',
                    label: Text('12-hour'),
                  ),
                  ButtonSegment(
                    value: '24H',
                    label: Text('24-hour'),
                  ),
                ],
                selected: {timeFormat},
                onSelectionChanged: busy
                    ? null
                    : (value) {
                        setState(
                          () => timeFormat = value.first,
                        );
                      },
              ),
              const SizedBox(height: 12),
              Text(
                'Preferences are saved for future '
                'application-wide integration.',
              ),
            ],
          ),

          FilledButton.icon(
            onPressed: busy ? null : saveProfile,
            icon: const Icon(Icons.save_outlined),
            label: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                busy ? 'Please wait...' : 'Save health profile',
              ),
            ),
          ),

          const SizedBox(height: 20),

          // EMERGENCY CONTACTS

          section(
            'Emergency contacts',
            Icons.contact_phone_outlined,
            [
              Text(
                'Add a trusted contact who has agreed '
                'to have their information stored. '
                'MediAI does not automatically call '
                'or message emergency contacts.',
              ),
              const SizedBox(height: 12),
              for (final contact in contacts) contactCard(contact),
              if (contacts.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text(
                    'No emergency contacts added.',
                  ),
                ),
              OutlinedButton.icon(
                onPressed: busy ? null : () => editContact(),
                icon: const Icon(Icons.person_add_alt),
                label: Text('Add emergency contact'),
              ),
            ],
          ),

          Text(
            'Your health profile is private to your '
            'patient account. Use fictional information '
            'during prototype testing.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: Color(0xFF526B73),
            ),
          ),

          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

// ================= REUSABLE SMART CHOICE FIELD =================

class ProfileChoiceField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final List<String> options;
  final int maxLength;
  final bool enabled;
  final bool multiple;
  final bool useChips;

  const ProfileChoiceField({
    super.key,
    required this.controller,
    required this.label,
    required this.options,
    required this.maxLength,
    this.enabled = true,
    this.multiple = false,
    this.useChips = false,
  });

  @override
  State<ProfileChoiceField> createState() => _ProfileChoiceFieldState();
}

class _ProfileChoiceFieldState extends State<ProfileChoiceField> {
  final customFocus = FocusNode();

  static const otherValue = '__other__';

  @override
  void dispose() {
    customFocus.dispose();
    super.dispose();
  }

  List<String> entries(String text) {
    return text
        .split('\n')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }

  bool sameValue(String first, String second) {
    return first.trim().toLowerCase() == second.trim().toLowerCase();
  }

  String? matchingOption(String text) {
    for (final option in widget.options) {
      if (sameValue(option, text)) {
        return option;
      }
    }

    return null;
  }

  void updateText(String text) {
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(
        offset: text.length,
      ),
    );
  }

  void selectSingle(String? value) {
    if (value == null || !widget.enabled) return;

    if (value == otherValue) {
      if (matchingOption(widget.controller.text) != null) {
        updateText('');
      }

      customFocus.requestFocus();
      return;
    }

    updateText(value);
  }

  void toggleOption(String option, bool selected) {
    if (!widget.enabled) return;

    final values = entries(widget.controller.text);

    final isExclusive = option == 'None known' || option == 'None';

    if (selected) {
      if (isExclusive) {
        // Selecting None replaces all other entries.
        values
          ..clear()
          ..add(option);
      } else {
        values.removeWhere(
          (item) => sameValue(item, 'None known') || sameValue(item, 'None'),
        );

        if (!values.any(
          (item) => sameValue(item, option),
        )) {
          values.add(option);
        }
      }
    } else {
      values.removeWhere(
        (item) => sameValue(item, option),
      );
    }

    final result = values.join('\n');

    if (result.length > widget.maxLength) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Maximum field length reached.'),
        ),
      );
      return;
    }

    updateText(result);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: widget.controller,
      builder: (context, value, child) {
        final currentText = value.text.trim();
        final selectedEntries = entries(currentText);

        final currentOption = matchingOption(currentText);

        final dropdownValue =
            currentText.isEmpty ? null : currentOption ?? otherValue;

        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 18),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 15,
                  color: Theme.of(context).colorScheme.onSurface,
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 10),

              if (widget.multiple) ...[
                Text(
                  'Select all that apply',
                  style: TextStyle(
                    fontSize: 12,
                    color: Color(0xFF526B73),
                  ),
                ),
                for (final option in widget.options)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: Theme.of(context).colorScheme.primary,
                    title: Text(option),
                    value: selectedEntries.any(
                      (item) => sameValue(item, option),
                    ),
                    onChanged: !widget.enabled
                        ? null
                        : (checked) {
                            toggleOption(
                              option,
                              checked ?? false,
                            );
                          },
                  ),
              ] else if (widget.useChips) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final option in widget.options)
                      ChoiceChip(
                        label: Text(option),
                        selected: currentOption == option,
                        selectedColor:
                            Theme.of(context).colorScheme.secondaryContainer,
                        onSelected: !widget.enabled
                            ? null
                            : (selected) {
                                if (selected) {
                                  selectSingle(option);
                                } else {
                                  updateText('');
                                }
                              },
                      ),
                    ChoiceChip(
                      label: Text('Other'),
                      selected: currentText.isNotEmpty && currentOption == null,
                      onSelected: !widget.enabled
                          ? null
                          : (_) {
                              selectSingle(otherValue);
                            },
                    ),
                  ],
                ),
              ] else ...[
                InputDecorator(
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: dropdownValue,
                      hint: Text('Select an option'),
                      items: [
                        for (final option in widget.options)
                          DropdownMenuItem<String>(
                            value: option,
                            child: Text(
                              option,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        const DropdownMenuItem<String>(
                          value: otherValue,
                          child: Text('Other / Specify'),
                        ),
                      ],
                      onChanged: widget.enabled ? selectSingle : null,
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 14),

              // Editable text also contains selected values.
              TextFormField(
                controller: widget.controller,
                focusNode: customFocus,
                enabled: widget.enabled,
                maxLength: widget.maxLength,
                minLines: widget.multiple ? 2 : 1,
                maxLines: widget.multiple ? 5 : 1,
                decoration: InputDecoration(
                  labelText: widget.multiple
                      ? 'Selected values / Other details'
                      : 'Selected value / Custom answer',
                  hintText: widget.multiple
                      ? 'Add other details on separate lines'
                      : 'Enter your own answer',
                  alignLabelWithHint: widget.multiple,
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: 'Clear field',
                    onPressed: widget.enabled ? () => updateText('') : null,
                    icon: const Icon(Icons.clear),
                  ),
                ),
                validator: (text) {
                  if ((text?.trim().length ?? 0) > widget.maxLength) {
                    return 'Maximum length exceeded.';
                  }

                  return null;
                },
              ),

              if (widget.multiple)
                Text(
                  'Add each custom item on a new line. '
                  'Selecting None clears other entries.',
                  style: TextStyle(
                    color: Color(0xFF526B73),
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ================= EMERGENCY CONTACT DIALOG =================

class EmergencyContactDialog extends StatefulWidget {
  final Map<String, dynamic>? contact;

  const EmergencyContactDialog({
    super.key,
    this.contact,
  });

  @override
  State<EmergencyContactDialog> createState() => _EmergencyContactDialogState();
}

class _EmergencyContactDialogState extends State<EmergencyContactDialog> {
  final form = GlobalKey<FormState>();

  late final TextEditingController contactName;
  late final TextEditingController relationship;
  late final TextEditingController phone;
  late final TextEditingController alternatePhone;

  bool primaryContact = false;

  @override
  void initState() {
    super.initState();

    final contact = widget.contact;

    contactName = TextEditingController(
      text: contact?['contactName']?.toString() ?? '',
    );

    relationship = TextEditingController(
      text: contact?['relationship']?.toString() ?? '',
    );

    phone = TextEditingController(
      text: contact?['phoneNumber']?.toString() ?? '',
    );

    alternatePhone = TextEditingController(
      text: contact?['alternatePhone']?.toString() ?? '',
    );

    final primary = contact?['primaryContact'];

    primaryContact = primary == true ||
        primary == 1 ||
        primary == '1' ||
        primary.toString().toLowerCase() == 'true';
  }

  @override
  void dispose() {
    contactName.dispose();
    relationship.dispose();
    phone.dispose();
    alternatePhone.dispose();

    super.dispose();
  }

  void submit() {
    if (form.currentState?.validate() != true) return;

    final normalizedPhone = normalizeEmergencyPhone(phone.text);
    final normalizedAlternate = alternatePhone.text.trim().isEmpty
        ? null
        : normalizeEmergencyPhone(alternatePhone.text);
    if (normalizedPhone == null ||
        (alternatePhone.text.trim().isNotEmpty &&
            normalizedAlternate == null)) {
      return;
    }

    Navigator.pop(context, {
      'contactName': contactName.text.trim(),
      'relationship': relationship.text.trim(),
      'phoneNumber': normalizedPhone,
      'alternatePhone': normalizedAlternate,
      'primaryContact': primaryContact,
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(
        widget.contact == null
            ? 'Add emergency contact'
            : 'Edit emergency contact',
      ),
      content: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: contactName,
              maxLength: 100,
              decoration: const InputDecoration(
                labelText: 'Contact name',
                border: OutlineInputBorder(),
              ),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Contact name is required'
                  : null,
            ),
            const SizedBox(height: 8),
            ProfileChoiceField(
              controller: relationship,
              label: 'Relationship',
              maxLength: 60,
              options: const [
                'Mother',
                'Father',
                'Brother',
                'Sister',
                'Spouse',
                'Son',
                'Daughter',
                'Guardian',
                'Friend',
                'Relative',
                'Caregiver',
              ],
            ),
            TextFormField(
              controller: phone,
              maxLength: 32,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Phone number',
                border: OutlineInputBorder(),
              ),
              validator: emergencyPhoneError,
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: alternatePhone,
              maxLength: 32,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Alternate phone (optional)',
                border: OutlineInputBorder(),
              ),
              validator: (value) => emergencyPhoneError(value, optional: true),
            ),
            SwitchListTile(
              title: Text('Primary contact'),
              value: primaryContact,
              onChanged: (value) {
                setState(() => primaryContact = value);
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Cancel'),
        ),
        FilledButton(
          onPressed: submit,
          child: Text('Save contact'),
        ),
      ],
    );
  }
}
