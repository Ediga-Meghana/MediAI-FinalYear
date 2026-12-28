import 'activity_page.dart';
import 'offline_service.dart';
import 'dart:io';
import 'symptom_page.dart';
import 'medicine_scanner_page.dart';
import 'caregiver_alerts_page.dart';
import 'emergency_page.dart';
import 'health_reports_page.dart';
import 'appointments_page.dart';
import 'medical_documents_page.dart';
import 'profile_page.dart';
import 'health_monitoring_page.dart';
import 'inventory_page.dart';
import 'assistant_page.dart';
import 'dart:async';
import 'notification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';

const teal = Color(0xFF087F84);
const ink = Color(0xFF163A48);

void main() => runApp(const MediAI());

// ==================== DEVICE DISPLAY PREFERENCES ====================

// Only two non-sensitive display preferences are stored on this device.
// The bit mask makes saving both settings a single operation.
class _DisplayPreferences extends ValueNotifier<int> {
  _DisplayPreferences() : super(0);

  static const largeBit = 1;
  static const simpleBit = 2;
  static const _key = 'mediai_display_preferences_v1';
  final _store = SharedPreferencesAsync();
  bool _active = true;
  bool _edited = false;

  bool get large => (value & largeBit) != 0;
  bool get simple => (value & simpleBit) != 0;

  Future<void> restore() async {
    try {
      final saved = await _store.getInt(_key);
      if (_active && !_edited) value = (saved ?? 0) & 3;
    } catch (_) {
      // Preferences are optional. A storage problem must not block login.
    }
  }

  Future<void> save(int newValue) async {
    _edited = true;
    await _store.setInt(_key, newValue & 3);
    if (_active) value = newValue & 3;
  }

  @override
  void dispose() {
    _active = false;
    super.dispose();
  }
}

class _AccessibilitySettings extends StatefulWidget {
  final _DisplayPreferences display;
  const _AccessibilitySettings({required this.display});

  @override
  State<_AccessibilitySettings> createState() => _AccessibilitySettingsState();
}

class _AccessibilitySettingsState extends State<_AccessibilitySettings> {
  bool _saving = false;
  String? _error;

  Future<void> _update(int bit, bool enabled) async {
    if (_saving) return;
    final display = widget.display;
    final next = enabled ? display.value | bit : display.value & ~bit;
    setState(() { _saving = true; _error = null; });
    try {
      await display.save(next);
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to save display settings. Please try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: widget.display,
      builder: (context, value, _) => Scaffold(
        appBar: AppBar(title: const Text('Display settings')),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            heading('Make MediAI easier to use', 'Choose the text size and dashboard layout you prefer.'),
            Card(
              child: SwitchListTile(
                title: const Text('Larger text'),
                subtitle: const Text('Increase app text while respecting your phone’s accessibility settings.'),
                value: widget.display.large,
                onChanged: _saving ? null : (v) => _update(_DisplayPreferences.largeBit, v),
              ),
            ),
            Card(
              child: SwitchListTile(
                title: const Text('Simple dashboard'),
                subtitle: const Text('Show health services as a single list with large touch targets.'),
                value: widget.display.simple,
                onChanged: _saving ? null : (v) => _update(_DisplayPreferences.simpleBit, v),
              ),
            ),
            if (_saving) const LinearProgressIndicator(),
            if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
            const SizedBox(height: 16),
            panel(Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Text preview', style: TextStyle(fontWeight: FontWeight.bold, color: ink, fontSize: 19)),
                const SizedBox(height: 8),
                const Text('Your medicine schedule', style: TextStyle(fontSize: 17)),
                const SizedBox(height: 4),
                const Text('You can review your saved medication reminders.'),
                const SizedBox(height: 10),
                Row(children: const [
                  Icon(Icons.calendar_today_outlined, color: teal),
                  SizedBox(width: 12),
                  Expanded(child: Text('Today’s schedule')),
                ]),
              ],
            )),
            const Text('These settings are saved on this phone for both patient and caregiver accounts. '
                'They do not change your medication records, reminders or account settings.'),
          ],
        ),
      ),
    );
  }
}

void _openDisplay(BuildContext context, _DisplayPreferences display) {
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => _AccessibilitySettings(display: display),
  ));
}


// ==================== MAIN APPLICATION ====================

class MediAI extends StatefulWidget {
  const MediAI({super.key});

  @override
  State<MediAI> createState() => _MediAIState();
}

class _MediAIState extends State<MediAI> {
  final api = Api();
  final _DisplayPreferences display = _DisplayPreferences();
  Map<String, dynamic>? user;

  @override
  void initState() {
    super.initState();
    display.restore();
  }

  @override
  void dispose() {
    display.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
      valueListenable: display,
      builder: (context, value, _) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'MediAI',
        builder: (context, child) {
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: display.large
                ? media.copyWith(textScaler: media.textScaler.clamp(minScaleFactor: 1.25))
                : media,
            child: child ?? const SizedBox.shrink(),
          );
        },
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: teal),
          scaffoldBackgroundColor: const Color(0xFFF1F7F8),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 52),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
          appBarTheme: const AppBarTheme(
            backgroundColor: Color(0xFFF1F7F8),
            foregroundColor: ink,
          ),
        ),
        home: user == null
            ? LoginPage(
                api: api,
                display: display,
                onLogin: (value) => setState(() => user = value),
              )
            : HomePage(
                api: api,
                display: display,
                user: user!,
                onLogout: () {
                  OfflineService.clearSession(api);
                  api.logout();
                  setState(() => user = null);
                },
              ),
      ),
    );
}

// ==================== REUSABLE UI ====================

Widget panel(Widget child) => Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Color(0xFFD9E7E9)),
      ),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: child,
      ),
    );

Widget heading(String title, String subtitle) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.w700,
            color: ink,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          style: const TextStyle(
            fontSize: 15,
            color: Color(0xFF526B73),
          ),
        ),
        const SizedBox(height: 18),
      ],
    );

void notice(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message)),
  );
}

List<Map<String, dynamic>> rows(dynamic data) {
  return (data as List)
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();
}

// ==================== LOGIN AND REGISTRATION ====================

class LoginPage extends StatefulWidget {
  final Api api;
  final _DisplayPreferences display;
  final ValueChanged<Map<String, dynamic>> onLogin;

  const LoginPage({
    super.key,
    required this.api,
    required this.display,
    required this.onLogin,
  });

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final form = GlobalKey<FormState>();

  final name = TextEditingController();
  final email = TextEditingController();
  final pass = TextEditingController();

  bool signup = false;
  bool busy = false;
  bool hidden = true;

  String role = 'PATIENT';
  String error = '';

  @override
  void dispose() {
    name.dispose();
    email.dispose();
    pass.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;

    setState(() {
      busy = true;
      error = '';
    });

    try {
      final data = await widget.api.authenticate(
        signup ? '/auth/register' : '/auth/login',
        {
          'email': email.text.trim(),
          'password': pass.text,
          if (signup) 'name': name.text.trim(),
          if (signup) 'role': role,
        },
      );

      if (mounted) widget.onLogin(data);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Form(
                  key: form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: CircleAvatar(
                          radius: 29,
                          backgroundColor: teal,
                          child: Icon(
                            Icons.medical_services_outlined,
                            color: Colors.white,
                            size: 30,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      heading(
                        'MediAI',
                        signup
                            ? 'Create your patient or caregiver account.'
                            : 'Your medication schedule, in one place.',
                      ),
                      TextButton.icon(
                        onPressed: busy ? null : () => _openDisplay(context, widget.display),
                        icon: const Icon(Icons.accessibility_new),
                        label: const Text('Display settings'),
                      ),
                      panel(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              signup ? 'Create account' : 'Welcome back',
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                            const SizedBox(height: 18),
                            if (signup) ...[
                              TextFormField(
                                controller: name,
                                decoration: const InputDecoration(
                                  labelText: 'Full name',
                                  prefixIcon: Icon(Icons.person_outline),
                                ),
                                validator: (v) =>
                                    v == null || v.trim().isEmpty
                                        ? 'Enter your name'
                                        : null,
                              ),
                              const SizedBox(height: 12),
                              DropdownButtonFormField<String>(
                                initialValue: role,
                                decoration: const InputDecoration(
                                  labelText: 'Account type',
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'PATIENT',
                                    child: Text('Patient'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'CAREGIVER',
                                    child: Text('Caregiver'),
                                  ),
                                ],
                                onChanged:
                                    busy ? null : (v) => setState(() => role = v!),
                              ),
                              const SizedBox(height: 12),
                            ],
                            TextFormField(
                              controller: email,
                              keyboardType: TextInputType.emailAddress,
                              decoration: const InputDecoration(
                                labelText: 'Email',
                                prefixIcon: Icon(Icons.mail_outline),
                              ),
                              validator: (v) => v == null || !v.contains('@')
                                  ? 'Enter a valid email'
                                  : null,
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: pass,
                              obscureText: hidden,
                              decoration: InputDecoration(
                                labelText: 'Password',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  onPressed: () =>
                                      setState(() => hidden = !hidden),
                                  icon: Icon(
                                    hidden
                                        ? Icons.visibility
                                        : Icons.visibility_off,
                                  ),
                                ),
                              ),
                              validator: (v) => v == null ||
                                      v.isEmpty ||
                                      (signup && v.length < 8)
                                  ? 'Enter a password (8+ for new accounts)'
                                  : null,
                            ),
                            if (error.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: Text(
                                  error,
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                              ),
                            const SizedBox(height: 16),
                            FilledButton(
                              onPressed: busy ? null : submit,
                              child: busy
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Text(
                                      signup ? 'Create account' : 'Sign in',
                                    ),
                            ),
                            TextButton(
                              onPressed: busy
                                  ? null
                                  : () => setState(() {
                                        signup = !signup;
                                        error = '';
                                      }),
                              child: Text(
                                signup
                                    ? 'Already registered? Sign in'
                                    : 'New to MediAI? Create an account',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Text(
                        'Academic prototype · Use fictional accounts and medication records only.',
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

// ==================== HOME DASHBOARD ====================

class HomePage extends StatefulWidget {
  final Api api;
  final _DisplayPreferences display;
  final Map<String, dynamic> user;
  final VoidCallback onLogout;

  const HomePage({
    super.key,
    required this.api,
    required this.display,
    required this.user,
    required this.onLogout,
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int index = -1;
  int refresh = 0;

  bool testingNotification = false;

  bool get patient => widget.user['role'] == 'PATIENT';
  @override
void initState() {
  super.initState();

  if (patient) {
    NotificationService.instance.beginPatientSession();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        testNotification(askPermission: false);
      }
    });
  }
}

  // Synchronize actual medication reminders with Android.

  /*Future<void> testNotification() async {
    if (testingNotification || !patient) return;

    setState(() => testingNotification = true);

    try {
      final medications = rows(
        await widget.api.request('GET', '/medications'),
      );

      if (!mounted) return;

      final message = await NotificationService.instance.syncSchedules(
        medications,
        askPermission: true,
      );

      if (mounted) {
        notice(context, message);
      }
    } catch (e) {
      if (mounted) {
        notice(context, 'Reminder setup failed: $e');
      }
    } finally {
      if (mounted) {
        setState(() => testingNotification = false);
      }
    }
  }*/
  Future<void> testNotification({
  bool askPermission = true,
}) async {
  if (testingNotification || !patient) return;

  setState(() => testingNotification = true);

  try {
    final medications = rows(
      await widget.api.request('GET', '/medications'),
    );

    if (!mounted) return;

    final message =
        await NotificationService.instance.syncSchedules(
      medications,
      askPermission: askPermission,
    );

    if (mounted && message.isNotEmpty) {
      notice(context, message);
    }
  } catch (e) {
    if (mounted) {
      notice(context, 'Reminder setup failed: $e');
    }
  } finally {
    if (mounted) {
      setState(() => testingNotification = false);
    }
  }
}

  // Clear scheduled reminders before signing out.

  Future<void> signOut() async {
    if (testingNotification) return;
    final token = widget.api.token;
    if (patient && token != null && token.isNotEmpty) {
      final cache = OfflineService.forSession(widget.api);
      if (cache.syncing || cache.hasPending) {
        notice(context,
            'Open Today’s Schedule to sync or remove pending confirmations before signing out.');
        return;
      }
    }
    setState(() => testingNotification = true);

    try {
      await NotificationService.instance.clearReminders();

      if (mounted) {
        widget.onLogout();
      }
    } catch (e) {
      if (mounted) {
        notice(context, 'Unable to clear reminders: $e. Please retry.');
      }
    } finally {
      if (mounted) {
        setState(() => testingNotification = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = patient
        ? [
            TodayPage(
              key: ValueKey('today$refresh'),
              api: widget.api,
            ),
            MedicinesPage(
              key: ValueKey('meds$refresh'),
              api: widget.api,
            ),
            HistoryPage(
            key: ValueKey('history$refresh'),
            api: widget.api,
           ),
            ConnectionsPage(
              key: ValueKey('care$refresh'),
              api: widget.api,
              patient: true,
            ),
            ProfilePage(
              key: ValueKey('profile$refresh'),
              api: widget.api,
              ),
            HealthMonitoringPage(
              key: ValueKey('health$refresh'),
              api: widget.api,
            ),
            InventoryPage(
              key: ValueKey('inventory$refresh'),
              api: widget.api,
            ),
            AssistantPage(
              key: ValueKey('assistant$refresh'),
              api: widget.api,
            ),
            EmergencyPage(
              key: ValueKey('emergency$refresh'),
              api: widget.api,
              onOpenProfile: () => setState(() => index = 4),
            ),
            HealthReportsPage(
              key: ValueKey('reports$refresh'),
              api: widget.api,
              patientName: widget.user['name']?.toString() ?? 'Patient',
            ),
            AppointmentsPage(
              key: ValueKey('appointments$refresh'),
              api: widget.api,
            ),
            MedicalDocumentsPage(
              key: ValueKey('documents$refresh'),
              api: widget.api,
            ),
            SymptomPage(
              key: ValueKey('symptoms$refresh'),
              api: widget.api,
            ),
            ActivityPage(
              key: ValueKey('activity$refresh'),
              api: widget.api,
            ),
          ]
        : [
            ConnectionsPage(
              key: ValueKey('care$refresh'),
              api: widget.api,
              patient: false,
            ),
            ActivityPage(
              key: ValueKey('careActivity$refresh'),
              api: widget.api,
            ),
          ];

    return PopScope(
      canPop: index < 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop &&
            index >= 0 &&
            !testingNotification) {
          setState(() => index = -1);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: index >= 0
              ? IconButton(
                  tooltip: 'Back to dashboard',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: testingNotification
                      ? null
                      : () => setState(() => index = -1),
                )
              : null,
          title: const Text(
            'MediAI',
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          actions: [
            if (patient)
              IconButton(
                tooltip: 'Enable or update reminders',
                icon: const Icon(
                  Icons.notifications_active_outlined,
                ),
                onPressed:
                    testingNotification ? null : testNotification,
              ),
            IconButton(
              tooltip: 'Display settings',
              onPressed: testingNotification ? null : () => _openDisplay(context, widget.display),
              icon: const Icon(Icons.accessibility_new),
            ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: testingNotification
                  ? null
                  : () => setState(() => refresh++),
              icon: const Icon(Icons.refresh),
            ),
            IconButton(
              tooltip: 'Sign out',
              onPressed: testingNotification ? null : signOut,
              icon: const Icon(Icons.logout),
            ),
          ],
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!patient || index >= 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  'Hello, ${widget.user['name']}  ·  '
                  '${patient ? 'Patient' : 'Caregiver'}',
                  style: const TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (!patient && index < 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: OutlinedButton.icon(
                  onPressed: testingNotification
                      ? null
                      : () => setState(() => index = 1),
                  icon: const Icon(Icons.history),
                  label: const Text('Activity History'),
                ),
              ),
            if (testingNotification)
              const LinearProgressIndicator(),
            Expanded(
              child: AbsorbPointer(
                absorbing: testingNotification,
                child: patient && index < 0
                    ? _PatientDashboard(
                        name: widget.user['name']?.toString() ?? 'Patient',
                        simple: widget.display.simple,
                        onOpen: (value) => setState(() => index = value),
                      )
                    : pages[patient ? index : (index == 1 ? 1 : 0)],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ==================== PATIENT DASHBOARD CARDS ====================

class _PatientDashboard extends StatelessWidget {
  const _PatientDashboard({
    required this.name,
    required this.onOpen,
    required this.simple,
  });

  final String name;
  final ValueChanged<int> onOpen;
  final bool simple;

  static const features = [
    (
      'Today’s schedule',
      'View your daily doses',
      Icons.calendar_today_outlined,
      Color(0xFF087F84),
      0,
    ),
    (
      'My medicines',
      'Manage your medications',
      Icons.medication_outlined,
      Color(0xFF2563EB),
      1,
    ),
    (
      'Medication history',
      'Review previous doses',
      Icons.history,
      Color(0xFF7C3AED),
      2,
    ),
    (
      'Caregiver',
      'Manage trusted connections',
      Icons.people_outline,
      Color(0xFFD97706),
      3,
    ),
    (
      'Health profile',
      'Personal and medical information',
      Icons.person_outline,
      Color(0xFF087F84),
      4,
    ),
    (
      'Health monitoring',
      'Record health readings and daily habits',
      Icons.monitor_heart_outlined,
      Color(0xFFDC2626),
      5,
    ),
    (
      'Medicine supply',
      'Check how much medicine is left',
      Icons.inventory_2_outlined,
      Color(0xFF0F766E),
      6,
    ),
    (
      'MediAI Assistant',
      'Understand your health records',
      Icons.lightbulb_outline,
      Color(0xFF7C3AED),
      7,
    ),
    (
      'Health reports',
      'Review and share a PDF summary',
      Icons.description_outlined,
      Color(0xFF087F84),
      9,
    ),
    (
      'Doctor appointments',
      'Plan visits and follow-ups',
      Icons.event_available_outlined,
      Color(0xFF2563EB),
      10,
    ),
    (
      'Medical documents',
      'View prescriptions, reports and photos',
      Icons.folder_open_outlined,
      Color(0xFF0F766E),
      11,
    ),
    (
      'Symptom tracker',
      'Record how you are feeling',
      Icons.monitor_heart_outlined,
      Color(0xFFB45309),
      12,
    ),
    (
      'Activity History',
      'View recent account activity',
      Icons.history,
      Color(0xFF087F84),
      13,
    ),
  ];

  Widget featureCard(
    String title,
    String description,
    IconData icon,
    Color color,
    int destination,
  ) {
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFFD9E7E9)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onOpen(destination),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: color, size: 25),
              ),
              const SizedBox(height: 10),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: ink,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 5),
              Expanded(
                child: Text(
                  description,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF526B73),
                    fontSize: 13,
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Icon(
                  Icons.arrow_forward_rounded,
                  color: color,
                  size: 20,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget simpleCard(String title, String description, IconData icon, Color color, int destination) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => onOpen(destination),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 28),
              const SizedBox(width: 14),
              Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 18, color: ink, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(description, style: const TextStyle(fontSize: 14, color: Color(0xFF526B73))),
                ],
              )),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right, color: ink),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF087F84), Color(0xFF075A67)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.health_and_safety_outlined,
                color: Colors.white,
                size: 38,
              ),
              const SizedBox(height: 12),
              Text(
                'Welcome, $name!',
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Manage your medications, health and care in one place.',
                style: TextStyle(
                  color: Color(0xFFE4F5F5),
                  fontSize: 14,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: () => onOpen(8),
          icon: const Icon(Icons.emergency_outlined),
          label: const Text('Emergency Assistance'),
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFB91C1C),
            foregroundColor: Colors.white,
          ),
        ),
        const SizedBox(height: 22),
        const Text(
          'Your health services',
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.bold,
            color: ink,
          ),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
            // Large system text and the user-selected simple mode use
            // naturally sized rows rather than fixed-height grid cards.
            if (simple || scale >= 1.2 || constraints.maxWidth < 300) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final feature in features)
                    simpleCard(feature.$1, feature.$2, feature.$3, feature.$4, feature.$5),
                ],
              );
            }
            final columns = constraints.maxWidth >= 650 ? 3 : 2;
            return GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: columns,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              mainAxisExtent: 190.0 + (scale > 1 ? (scale - 1) * 115.0 : 0.0),
              children: [
                for (final feature in features)
                  featureCard(
                    feature.$1,
                    feature.$2,
                    feature.$3,
                    feature.$4,
                    feature.$5,
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

// ==================== DOSE STATUS ====================

/*String statusLabel(String status) => switch (status) {
      'TAKEN' => 'Reported taken',
      'MISSED' => 'Reported missed',
      _ => 'Pending confirmation',
    };

Color statusColor(String status) => switch (status) {
      'TAKEN' => const Color(0xFF137C52),
      'MISSED' => const Color(0xFFB45309),
      _ => const Color(0xFF526B73),
    };

// ==================== TODAY PAGE ====================

class TodayPage extends StatefulWidget {
  final Api api;
  final String? patientId;

  const TodayPage({
    super.key,
    required this.api,
    this.patientId,
  });

  @override
  State<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends State<TodayPage> {
  Map<String, dynamic>? data;
  String? error;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (!mounted) return;

    setState(() {
      error = null;
      busy = true;
    });

    try {
      final result = await widget.api.request(
        'GET',
        widget.patientId == null
            ? '/today'
            : '/caregiver/patients/${widget.patientId}/today',
      );

      if (mounted) {
        setState(() => data = Map<String, dynamic>.from(result));
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          data = null;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> record(
    Map<String, dynamic> dose,
    String status,
  ) async {
    setState(() => busy = true);

    try {
      await widget.api.request(
        'PUT',
        '/doses/${dose['scheduleId']}',
        {
          'date': data!['date'],
          'status': status,
        },
      );

      if (mounted) await load();
    } catch (e) {
      if (mounted) notice(context, e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = data == null
        ? <Map<String, dynamic>>[]
        : rows(data!['doses']);

    final taken =
        list.where((d) => d['status'] == 'TAKEN').length;

    final missed =
        list.where((d) => d['status'] == 'MISSED').length;

    final pending = list.length - taken - missed;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        heading(
          widget.patientId == null
              ? 'Today’s schedule'
              : 'Patient schedule',
          data == null
              ? 'Daily medication overview (IST)'
              : '${data!['date']} · India time',
        ),
        if (busy) const LinearProgressIndicator(),
        if (error != null)
          panel(
            Column(
              children: [
                Text(error!),
                TextButton(
                  onPressed: load,
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        if (data != null) ...[
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: teal,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Daily check-in',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '$taken / ${list.length} reported taken',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 25,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: list.isEmpty ? 0 : taken / list.length,
                  backgroundColor: Colors.white24,
                  color: Colors.white,
                ),
                const SizedBox(height: 12),
                Text(
                  '$pending pending  ·  $missed reported missed',
                  style: const TextStyle(color: Colors.white),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          if (list.isEmpty)
            panel(
              const Text(
                'No medications scheduled. Patients can add a saved prescription schedule in Medicines.',
              ),
            ),
          for (final dose in list)
            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const CircleAvatar(
                        backgroundColor: Color(0xFFE2F2F1),
                        child: Icon(
                          Icons.medication_outlined,
                          color: teal,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          dose['name'].toString(),
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Text(
                        dose['time'].toString(),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(dose['doseLabel'].toString()),
                  if (dose['instructions'].toString().isNotEmpty)
                    Text(dose['instructions'].toString()),
                  const SizedBox(height: 12),
                  Text(
                    statusLabel(dose['status'].toString()),
                    style: TextStyle(
                      color: statusColor(dose['status'].toString()),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (dose['recordedAt'] != null)
                    Text(
                      'Recorded: ${DateTime.parse(dose['recordedAt']).toLocal()}'
                          .split('.')
                          .first,
                      style: const TextStyle(fontSize: 12),
                    ),
                  if (widget.patientId == null) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton(
                          onPressed:
                              busy ? null : () => record(dose, 'TAKEN'),
                          child: const Text('Report taken'),
                        ),
                        OutlinedButton(
                          onPressed:
                              busy ? null : () => record(dose, 'MISSED'),
                          child: const Text('Report missed'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          const Text(
            'A confirmation is self-reported and does not prove ingestion. Do not change medicines based on this app.',
          ),
        ],
      ],
    );
  }
}
*/

// ==================== DOSE STATUS ====================

String statusLabel(String status) => switch (status) {
      'TAKEN' => 'Reported taken',
      'MISSED' => 'Reported missed',
      'OVERDUE' => 'Overdue confirmation',
      _ => 'Pending confirmation',
    };

Color statusColor(String status) => switch (status) {
      'TAKEN' => const Color(0xFF137C52),
      'MISSED' => const Color(0xFFB91C1C),
      'OVERDUE' => const Color(0xFFB45309),
      _ => const Color(0xFF526B73),
    };

// ==================== TODAY PAGE ====================

class TodayPage extends StatefulWidget {
  final Api api;
  final String? patientId;

  const TodayPage({
    super.key,
    required this.api,
    this.patientId,
  });

  @override
  State<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends State<TodayPage> {
  Map<String, dynamic>? data;

  String? error;
  bool busy = false;
  bool offline = false;
  String? lastSync;

  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();

    load();

    // Automatically refresh the schedule every 30 seconds.

    _refreshTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) {
        if (mounted && !busy) {
          load();
        }
      },
    );
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  // Retrieve schedule and overdue status from Spring Boot.

  bool isConnectionFailure(Object e) {
    if (e is SocketException || e is TimeoutException) return true;
    if (e is HttpException) {
      return e.message.contains('Connection closed before full header');
    }
    if (e is ApiException) {
      return e.message == 'Cannot reach the backend. Check Maven and adb reverse.' ||
          e.message == 'Connection timed out. Check the backend and try again.';
    }
    return false;
  }

  void showLoadFailure(Object e) {
    if (!mounted) return;
    final token = widget.api.token;
    final cache = widget.patientId == null && token != null && token.isNotEmpty
        ? OfflineService.forSession(widget.api)
        : null;
    final saved = isConnectionFailure(e) ? cache?.getSchedule() : null;
    if (!isConnectionFailure(e)) cache?.clear();

    setState(() {
      data = saved;
      offline = saved != null;
      lastSync = saved == null ? null : cache?.lastSyncedText;
      error = saved == null ? e.toString() : null;
    });
  }

  Future<void> fetchSchedule() async {
    final token = widget.api.token;
    final result = await widget.api.request(
      'GET',
      widget.patientId == null
          ? '/today'
          : '/caregiver/patients/${widget.patientId}/today',
    );

    if (!mounted || token != widget.api.token) return;
    final schedule = Map<String, dynamic>.from(result);
    if (widget.patientId == null && token != null && token.isNotEmpty) {
      OfflineService.forSession(widget.api).saveSchedule(schedule);
    }

    setState(() {
      data = schedule;
      error = null;
      offline = false;
      lastSync = null;
    });
  }

  Future<void> load() async {
    if (!mounted || busy) return;
    final token = widget.api.token;
    setState(() {
      busy = true;
      error = null;
      if (offline && (token == null || token.isEmpty ||
          OfflineService.forSession(widget.api).getSchedule() == null)) {
        data = null;
        offline = false;
        lastSync = null;
      }
    });

    try {
      await fetchSchedule();
    } catch (e) {
      if (mounted && token == widget.api.token) showLoadFailure(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  OfflineService? get offlineCache {
    final token = widget.api.token;
    if (widget.patientId != null || token == null || token.isEmpty) return null;
    return OfflineService.forSession(widget.api);
  }

  bool canReport(Map<String, dynamic> dose) {
    final cache = offlineCache;
    if (busy || cache == null || cache.syncing || data == null) return false;
    if (cache.pendingForSchedule(dose['scheduleId'].toString()) != null) return false;
    if (!offline) return true;
    return cache.getSchedule() != null &&
        (dose['status'] == 'PENDING' || dose['status'] == 'OVERDUE');
  }

  Future<void> syncPendingDose(PendingDose dose) async {
    final cache = offlineCache;
    if (busy || offline || data == null || cache == null ||
        cache.syncing || dose.date != cache.today) return;
    final token = widget.api.token;
    setState(() => busy = true);
    try {
      await cache.syncDose(widget.api, dose);
      if (!mounted || token != widget.api.token) return;
      notice(context, 'Confirmation synchronized.');
      try {
        await fetchSchedule();
      } catch (e) {
        if (mounted && token == widget.api.token) showLoadFailure(e);
      }
    } catch (e) {
      if (mounted && token == widget.api.token) {
        if (isConnectionFailure(e)) showLoadFailure(e);
        notice(context,
            'Not synchronized. Pending confirmation remains saved for this session. $e');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> removePendingDose(PendingDose dose) async {
    final cache = offlineCache;
    if (busy || cache == null || cache.syncing) return;
    setState(() => busy = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Remove pending confirmation?'),
          content: Text(
            '${dose.medicineName}: ${dose.status}. '
            'This only removes the temporary record. It does not change '
            'any confirmation already saved on the server. Refresh and review when connected.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Keep'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Remove'),
            ),
          ],
        ),
      );
      if (mounted && confirmed == true && offlineCache == cache) {
        cache.removePending(dose);
        notice(context, 'Pending confirmation removed.');
      }
    } catch (e) {
      if (mounted) notice(context, e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget pendingConfirmationPanel(OfflineService cache) {
    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Pending confirmations (${cache.pendingCount})',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'These are not confirmed by the server. Keep the app open until they sync; '
            'closing the app can lose these records.',
          ),
          if (offline || data == null)
            const Text('Reconnect and refresh to sync.'),
          for (final dose in cache.pendingDoses) ...[
            const Divider(),
            Text(dose.medicineName,
                style: const TextStyle(fontWeight: FontWeight.bold)),
            Text('${dose.date} · ${dose.status == "TAKEN" ? "Reported taken" : "Reported missed"}'),
            if (dose.date != cache.today)
              const Text('Previous day: cannot sync. Review before removing.'),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.tonal(
                  onPressed: busy || offline || data == null ||
                          cache.syncing || dose.date != cache.today
                      ? null : () => syncPendingDose(dose),
                  child: const Text('Sync now'),
                ),
                TextButton(
                  onPressed: busy || cache.syncing
                      ? null : () => removePendingDose(dose),
                  child: const Text('Remove'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // Record a self-reported medication confirmation.

  Future<void> record(
    Map<String, dynamic> dose,
    String status,
  ) async {
    if (!canReport(dose)) return;
    final cache = offlineCache!;
    if (offline) {
      try {
        cache.queueDose(dose['scheduleId'].toString(), status);
        setState(() {});
        notice(context,
            'Saved temporarily on this device. Sync after reconnecting; keep the app open.');
      } catch (e) {
        notice(context, e.toString());
      }
      return;
    }
    final token = widget.api.token;
    setState(() => busy = true);

    try {
      await widget.api.request(
        'PUT',
        '/doses/${dose['scheduleId']}',
        {
          'date': data!['date'],
          'status': status,
        },
      );

      if (!mounted || token != widget.api.token) return;

      await fetchSchedule();

      if (mounted) {
        notice(
          context,
          status == 'TAKEN'
              ? 'Taken confirmation saved.'
              : 'Missed confirmation saved.',
        );
      }
    } catch (e) {
      if (mounted && token == widget.api.token) {
        showLoadFailure(e);
        notice(context, isConnectionFailure(e)
            ? 'Could not confirm the latest record. Refresh after reconnecting before making another change.'
            : e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  // Reusable dashboard statistic card.

  Widget statisticCard(
    String label,
    int count,
    IconData icon,
    Color color,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: color.withValues(alpha: 0.20),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 25),
          const SizedBox(height: 10),
          Text(
            count.toString(),
            style: TextStyle(
              color: color,
              fontSize: 28,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cache = offlineCache;
    final list = data == null
        ? <Map<String, dynamic>>[]
        : rows(data!['doses']);

    final taken = list
        .where((d) => d['status'] == 'TAKEN')
        .length;

    final missed = list
        .where((d) => d['status'] == 'MISSED')
        .length;

    final overdue = list
        .where((d) => d['status'] == 'OVERDUE')
        .length;

    final pending =
        list.length - taken - missed - overdue;

    return RefreshIndicator(
      onRefresh: load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        children: [
          heading(
            widget.patientId == null
                ? 'Today’s schedule'
                : 'Patient schedule',
            data == null
                ? 'Daily medication overview (IST)'
                : '${data!['date']} · India time',
          ),

          if (offline)
            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Offline mode · Saved schedule',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text('Last synced: ${lastSync ?? "Unknown"}'),
                  const Text(
                    'Saved schedule may be out of date. You can temporarily report an unconfirmed dose, then sync after reconnecting.',
                  ),
                  TextButton.icon(
                    onPressed: busy ? null : load,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Reconnect and refresh'),
                  ),
                ],
              ),
            ),

          if (cache != null && cache.hasPending)
            pendingConfirmationPanel(cache),

          if (busy)
            const LinearProgressIndicator(),

          if (error != null)
            panel(
              Column(
                children: [
                  Text(error!),
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: busy ? null : load,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),

          if (data != null) ...[

            // Daily check-in overview.

            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: teal,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Daily check-in',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '$taken / ${list.length} reported taken',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 25,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: list.isEmpty
                        ? 0
                        : taken / list.length,
                    backgroundColor: Colors.white24,
                    color: Colors.white,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '$pending pending · $overdue overdue',
                    style: const TextStyle(
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 18),

            // Four different medication statuses.

            Row(
              children: [
                Expanded(
                  child: statisticCard(
                    'Taken',
                    taken,
                    Icons.check_circle_outline,
                    const Color(0xFF137C52),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: statisticCard(
                    'Pending',
                    pending,
                    Icons.schedule,
                    const Color(0xFF526B73),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 10),

            Row(
              children: [
                Expanded(
                  child: statisticCard(
                    'Overdue',
                    overdue,
                    Icons.warning_amber_rounded,
                    const Color(0xFFB45309),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: statisticCard(
                    'Reported missed',
                    missed,
                    Icons.cancel_outlined,
                    const Color(0xFFB91C1C),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 18),

            // Display overdue confirmation information.

            if (overdue > 0 && !offline)
              Container(
                padding: const EdgeInsets.all(16),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF1DB),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      color: Color(0xFFB45309),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '$overdue scheduled dose(s) have '
                        'not been confirmed.',
                        style: const TextStyle(
                          color: Color(0xFFB45309),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            if (list.isEmpty)
              panel(
                const Text(
                  'No medications scheduled. '
                  'Patients can add a saved schedule '
                  'in Medicines.',
                ),
              ),

            // Display individual medication records.

            for (final dose in list)
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const CircleAvatar(
                          backgroundColor: Color(0xFFE2F2F1),
                          child: Icon(
                            Icons.medication_outlined,
                            color: teal,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            dose['name'].toString(),
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Text(
                          dose['time'].toString(),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 8),

                    Text(
                      dose['doseLabel'].toString(),
                    ),

                    if ((dose['instructions'] ?? '')
                        .toString()
                        .isNotEmpty)
                      Text(
                        dose['instructions'].toString(),
                      ),

                    const SizedBox(height: 12),

                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor(
                          dose['status'].toString(),
                        ).withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        statusLabel(
                          dose['status'].toString(),
                        ),
                        style: TextStyle(
                          color: statusColor(
                            dose['status'].toString(),
                          ),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),

                    if (dose['recordedAt'] != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Recorded: '
                        '${DateTime.parse(dose['recordedAt']).toLocal()}'
                            .split('.')
                            .first,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ],

                    // Only patients can report their own doses.

                    if (widget.patientId == null) ...[
                      const SizedBox(height: 12),
                      if (cache?.pendingForSchedule(dose['scheduleId'].toString()) != null)
                        const Text('Confirmation pending sync',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFB45309),
                          ),
                        ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton(
                            onPressed: !canReport(dose)
                                ? null
                                : () => record(
                                      dose,
                                      'TAKEN',
                                    ),
                            child: Text(offline ? 'Save taken offline' : 'Report taken'),
                          ),
                          OutlinedButton(
                            onPressed: !canReport(dose)
                                ? null
                                : () => record(
                                      dose,
                                      'MISSED',
                                    ),
                            child: Text(offline ? 'Save missed offline' : 'Report missed'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),

            const SizedBox(height: 8),

            const Text(
              'An overdue confirmation does not prove '
              'that a medication was missed. '
              'Confirmations are self-reported. '
              'Do not change medicines based on this app.',
              style: TextStyle(
                color: Color(0xFF526B73),
                fontSize: 13,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ==================== MEDICATION MANAGEMENT ====================

// ==================== MEDICATION MANAGEMENT ====================

// ==================== SCHEDULE REVIEW ====================
// This is a reminder-time comparison, not a clinical drug-interaction check.

bool _reviewActive(dynamic value) =>
    value == true || value == 1 || value == '1' ||
    value?.toString().toLowerCase() == 'true';

String _reviewName(dynamic name) =>
    (name?.toString() ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

String? _reviewTime(dynamic value) {
  final source = value?.toString().trim() ?? '';
  final match = RegExp(r'^(\d{1,2}):(\d{2})(?::\d{2}(?:\.\d+)?)?$').firstMatch(source);
  if (match == null) return null;
  final hour = int.parse(match.group(1)!);
  final minute = int.parse(match.group(2)!);
  if (hour > 23 || minute > 59) return null;
  return '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
}

class _ReminderEntry {
  final String medicationId;
  final String name;
  final String dose;
  final String time;

  const _ReminderEntry(this.medicationId, this.name, this.dose, this.time);

  String get normalizedName => _reviewName(name);
  String get desc => '$name — $dose at $time IST';
}

List<_ReminderEntry> _reviewEntries(List<Map<String, dynamic>> items) {
  final result = <_ReminderEntry>[];
  final seen = <String>{};
  for (final row in items) {
    if (!_reviewActive(row['active'])) continue;
    final time = _reviewTime(row['time']);
    final medicationId = row['id']?.toString() ?? '';
    final name = row['name']?.toString().trim() ?? '';
    if (time == null || medicationId.isEmpty || name.isEmpty) {
      throw const FormatException('Unable to review an invalid saved schedule.');
    }
    final key = '${row['scheduleId'] ?? medicationId}:$time';
    if (!seen.add(key)) continue;
    result.add(_ReminderEntry(
      medicationId, name, row['doseLabel']?.toString() ?? 'Dose not recorded', time,
    ));
  }
  result.sort((a, b) => a.time != b.time ? a.time.compareTo(b.time) : a.name.compareTo(b.name));
  return result;
}

const _reviewDisclaimer =
    'More than one medicine can be scheduled at the same time. These are '
    'reminder comparisons only, not drug-interaction or medical safety checks. '
    'Follow your prescribed directions; do not skip or change a dose based on this review.';

Future<bool> _confirmScheduleReview(
  BuildContext context,
  List<_ReminderEntry> saved,
  String proposedName,
  Set<String> proposedTimes,
) async {
  final normalized = _reviewName(proposedName);
  final sameName = saved.where((e) => e.normalizedName == normalized).toList();
  final sameTime = saved.where((e) => e.normalizedName != normalized && proposedTimes.contains(e.time)).toList();
  if (sameName.isEmpty && sameTime.isEmpty) return true;

  final overlappingName = sameName.any((e) => proposedTimes.contains(e.time));
  return await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Review your schedule'),
      scrollable: true,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (sameName.isNotEmpty) ...[
            Text(overlappingName ? 'Possible duplicate reminder' : 'Medicine name already exists',
              style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFB45309))),
            const SizedBox(height: 5),
            const Text('Check that this is not an accidental duplicate entry.'),
            for (final entry in sameName.take(10)) Text(entry.desc),
            if (sameName.length > 10) Text('and ${sameName.length - 10} more matching reminders.'),
            const SizedBox(height: 12),
          ],
          if (sameTime.isNotEmpty) ...[
            const Text('Shared reminder times', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 5),
            for (final entry in sameTime.take(10)) Text(entry.desc),
            if (sameTime.length > 10) Text('and ${sameTime.length - 10} more shared-time reminders.'),
            const SizedBox(height: 12),
          ],
          const Text(_reviewDisclaimer),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Review my entry')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save anyway')),
      ],
    ),
  ) ?? false;
}

class _ScheduleReviewPage extends StatelessWidget {
  final List<_ReminderEntry> entries;
  const _ScheduleReviewPage({required this.entries});

  @override
  Widget build(BuildContext context) {
    final byName = <String, List<_ReminderEntry>>{};
    final byTime = <String, List<_ReminderEntry>>{};
    for (final entry in entries) {
      byName.putIfAbsent(entry.normalizedName, () => []).add(entry);
      byTime.putIfAbsent(entry.time, () => []).add(entry);
    }
    final nameGroups = byName.values.where(
      (group) => group.map((entry) => entry.medicationId).toSet().length > 1,
    ).toList();
    final timeGroups = byTime.values.where(
      (group) => group.map((entry) => entry.medicationId).toSet().length > 1,
    ).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Schedule review')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          heading('Check your reminders', 'Review active medication schedules saved in MediAI.'),
          panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${entries.length} active reminder(s)',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: ink)),
            const SizedBox(height: 8),
            Text('${nameGroups.length} repeated medicine name group(s)'),
            Text('${timeGroups.length} shared reminder time(s)'),
            if (nameGroups.isEmpty && timeGroups.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text('No matching names or shared times found in these records.'),
              ),
          ])),
          if (nameGroups.isNotEmpty) const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('Possible duplicate entries', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: ink)),
          ),
          for (final group in nameGroups)
            panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(group.first.name, style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFB45309))),
              const SizedBox(height: 6),
              for (final e in group) Text(e.desc),
            ])),
          if (timeGroups.isNotEmpty) const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('Shared reminder times', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: ink)),
          ),
          for (final group in timeGroups)
            panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${group.first.time} IST', style: const TextStyle(fontWeight: FontWeight.bold, color: teal)),
              const SizedBox(height: 6),
              for (final e in group) Text('${e.name} — ${e.dose}'),
            ])),
          const SizedBox(height: 10),
          const Text(_reviewDisclaimer, style: TextStyle(fontSize: 14, color: ink)),
        ],
      ),
    );
  }
}

class MedicinesPage extends StatefulWidget {
  final Api api;

  const MedicinesPage({
    super.key,
    required this.api,
  });

  @override
  State<MedicinesPage> createState() => _MedicinesPageState();
}

class _MedicinesPageState extends State<MedicinesPage> {
  List<Map<String, dynamic>> items = [];

  bool busy = true;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  // Load database records and synchronize enabled reminders.

  /*Future<void> load() async {
    if (!mounted) return;

    setState(() {
      busy = true;
      error = null;
    });

    try {
      final result = rows(
        await widget.api.request('GET', '/medications'),
      );

      if (!mounted) return;

      setState(() => items = result);

      try {
        await NotificationService.instance.syncSchedules(result);
      } catch (e) {
        if (mounted) {
          notice(
            context,
            'Reminder update failed. Tap the bell to retry: $e',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }*/

Future<void> load({
  bool askPermission = false,
}) async {
  if (!mounted) return;

  setState(() {
    busy = true;
    error = null;
  });

  try {
    final result = rows(
      await widget.api.request('GET', '/medications'),
    );

    if (!mounted) return;

    setState(() => items = result);

    try {
      final message =
          await NotificationService.instance.syncSchedules(
        result,
        askPermission: askPermission,
      );

      if (mounted &&
          askPermission &&
          message.isNotEmpty) {
        notice(context, message);
      }
    } catch (e) {
      if (mounted) {
        notice(
          context,
          'Reminder scheduling failed: $e',
        );
      }
    }
  } catch (e) {
    if (mounted) {
      setState(() => error = e.toString());
    }
  } finally {
    if (mounted) {
      setState(() => busy = false);
    }
  }
}


  // Add a medication and update reminders.

  /*Future<void> add() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => MedicineForm(api: widget.api),
      ),
    );

    if (saved == true && mounted) {
      await load();
    }
  }*/

Future<void> add() async {
  final saved = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => MedicineForm(api: widget.api),
    ),
  );

  if (saved == true && mounted) {
    await load(askPermission: true);
  }
}


  // Archive medication and update scheduled notifications.

  Future<void> archive(String id) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Archive schedule?'),
        content: const Text(
          'Future entries will stop appearing. Existing dose logs remain. This is not medical advice.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Archive'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    setState(() => busy = true);

    try {
      await widget.api.request(
        'DELETE',
        '/medications/$id',
      );

      if (mounted) await load();
    } catch (e) {
      if (mounted) notice(context, e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final grouped = <String, List<Map<String, dynamic>>>{};

    for (final item in items) {
      grouped
          .putIfAbsent(item['id'].toString(), () => [])
          .add(item);
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        heading(
          'Medicines',
          'Save the schedule from an existing prescription.',
        ),
        FilledButton.icon(
          onPressed: busy ? null : add,
          icon: const Icon(Icons.add),
          label: const Text('Add medication'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: busy || error != null ? null : () {
            try {
              final entries = _reviewEntries(items);
              Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => _ScheduleReviewPage(entries: entries),
              ));
            } catch (e) {
              notice(context, 'Could not review schedules: $e');
            }
          },
          icon: const Icon(Icons.fact_check_outlined),
          label: const Text('Review schedules'),
        ),
        const SizedBox(height: 16),
        if (busy) const LinearProgressIndicator(),
        if (error != null)
          panel(
            Column(
              children: [
                Text(error!),
                TextButton(
                  onPressed: busy ? null : load,
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        if (!busy && error == null && grouped.isEmpty)
          panel(
            const Text(
              'No medication records yet. Add a fictional prescription for testing.',
            ),
          ),
        for (final entry in grouped.entries)
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        entry.value.first['name'].toString(),
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (entry.value.first['active'] == true)
                      IconButton(
                        tooltip: 'Archive',
                        onPressed:
                            busy ? null : () => archive(entry.key),
                        icon: const Icon(Icons.archive_outlined),
                      ),
                  ],
                ),
                Text(
                  entry.value.first['doseLabel'].toString(),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final item in entry.value)
                      Chip(
                        label: Text(item['time'].toString()),
                      ),
                  ],
                ),
                if (entry.value.first['active'] != true)
                  const Text('Archived'),
              ],
            ),
          ),
      ],
    );
  }
}

// ==================== ADD MEDICATION FORM ====================

class MedicineForm extends StatefulWidget {
  final Api api;

  const MedicineForm({
    super.key,
    required this.api,
  });

  @override
  State<MedicineForm> createState() => _MedicineFormState();
}

class _MedicineFormState extends State<MedicineForm> {
  final form = GlobalKey<FormState>();

  final name = TextEditingController();
  final dose = TextEditingController();
  final instructions = TextEditingController();

  final times = <TimeOfDay>[];

  bool busy = false;
  String? error;

  @override
  void dispose() {
    name.dispose();
    dose.dispose();
    instructions.dispose();
    super.dispose();
  }

  String clock(TimeOfDay t) {
    return '${t.hour.toString().padLeft(2, '0')}:'
        '${t.minute.toString().padLeft(2, '0')}';
  }

  Future<void> scanMedicine() async {
    if (busy) return;
    final selected = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => const MedicineScannerPage(),
      ),
    );
    if (!mounted || selected == null || selected.trim().isEmpty) return;
    if (selected.length > 120) {
      setState(() => error = 'Medicine name is too long.');
      return;
    }

    // Do not transfer an old medicine's dose or times to a new medicine.
    if (name.text.isNotEmpty || dose.text.isNotEmpty ||
        instructions.text.isNotEmpty || times.isNotEmpty) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Use scanned medicine?'),
          content: const Text(
            'This replaces the current medicine name and clears the '
            'dose, instructions and reminder times. Enter the '
            'prescribed details for the scanned medicine.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Use scanned medicine'),
            ),
          ],
        ),
      );
      if (!mounted || replace != true) return;
    }

    setState(() {
      name.text = selected.trim();
      dose.clear();
      instructions.clear();
      times.clear();
      error = null;
    });
  }

  Future<void> pick() async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
    );

    if (time != null && mounted && !busy) {
      if (times.contains(time)) {
        setState(() => error = 'This reminder time is already added.');
        return;
      }
      setState(() {
        error = null;
        times.add(time);
        times.sort(
          (a, b) => (a.hour * 60 + a.minute)
              .compareTo(b.hour * 60 + b.minute),
        );
      });
    }
  }

  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;

    if (times.isEmpty) {
      setState(() => error = 'Select at least one time.');
      return;
    }

    final proposedName = name.text.trim();
    final proposedTimes = times.map(clock).toSet();
    final payload = <String, dynamic>{
      'name': proposedName,
      'doseLabel': dose.text.trim(),
      'instructions': instructions.text.trim(),
      'times': proposedTimes.map((t) => '$t:00').toList(),
    };

    setState(() {
      busy = true;
      error = null;
    });

    try {
      // Check current patient-owned records before writing. If the check
      // fails, show an error rather than silently bypassing the review.
      final existing = _reviewEntries(rows(
        await widget.api.request('GET', '/medications'),
      ));
      if (!mounted) return;
      final approved = await _confirmScheduleReview(
        context, existing, proposedName, proposedTimes,
      );
      if (!mounted || !approved) return;
      await widget.api.request('POST', '/medications', payload);

      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => error = e.toString());
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Add medication'),
        ),
        body: Form(
          key: form,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              heading(
                'Prescription details',
                'Enter existing directions; the app does not prescribe.',
              ),
              OutlinedButton.icon(
                onPressed: busy ? null : scanMedicine,
                icon: const Icon(Icons.document_scanner_outlined),
                label: const Text('Scan medicine'),
              ),
              const SizedBox(height: 8),
              const Text(
                'Scan a medicine package or enter its details manually. '
                'Always confirm the prescribed dose and reminder times.',
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: name,
                enabled: !busy,
                maxLength: 120,
                decoration: const InputDecoration(
                  labelText: 'Medication name and strength',
                ),
                validator: (v) =>
                    v == null || v.trim().isEmpty
                        ? 'Required'
                        : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: dose,
                enabled: !busy,
                maxLength: 120,
                decoration: const InputDecoration(
                  labelText: 'Prescribed dose label',
                ),
                validator: (v) =>
                    v == null || v.trim().isEmpty
                        ? 'Required'
                        : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: instructions,
                enabled: !busy,
                maxLength: 500,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Prescription instructions (optional)',
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Daily schedule times (IST)',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final t in times)
                    InputChip(
                      label: Text(clock(t)),
                      onDeleted: busy
                          ? null
                          : () => setState(() => times.remove(t)),
                    ),
                ],
              ),
              OutlinedButton.icon(
                onPressed: busy || times.length >= 8
                    ? null
                    : pick,
                icon: const Icon(Icons.schedule),
                label: const Text('Add time'),
              ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: busy ? null : save,
                child: Text(
                  busy ? 'Saving…' : 'Save schedule',
                ),
              ),
            ],
          ),
        ),
      );
}

// ==================== CAREGIVER MANAGEMENT ====================


// ==================== CAREGIVER MANAGEMENT ====================

class ConnectionsPage extends StatefulWidget {
  final Api api;
  final bool patient;

  const ConnectionsPage({
    super.key,
    required this.api,
    required this.patient,
  });

  @override
  State<ConnectionsPage> createState() =>
      _ConnectionsPageState();
}

class _ConnectionsPageState extends State<ConnectionsPage> {
  final code = TextEditingController();

  List<Map<String, dynamic>> connections = [];
  List<Map<String, dynamic>> alerts = [];

  String? invite;
  String? error;
  String? alertError;

  bool busy = false;

  Timer? _alertTimer;

  @override
  void initState() {
    super.initState();

    load();

    // Automatically refresh the caregiver dashboard.

    if (!widget.patient) {
      _alertTimer = Timer.periodic(
        const Duration(seconds: 30),
        (_) {
          if (mounted &&
              !busy &&
              (ModalRoute.of(context)?.isCurrent ?? true)) {
            load();
          }
        },
      );
    }
  }

  @override
  void dispose() {
    _alertTimer?.cancel();
    code.dispose();
    super.dispose();
  }

  // ================= FETCH CONNECTIONS AND ALERTS =================

  Future<void> fetchData() async {
    final result = rows(
      await widget.api.request(
        'GET',
        '/caregiver/connections',
      ),
    );

    if (!mounted) return;

    final authorizedIds = result
        .map((item) => item['id'].toString())
        .toSet();

    setState(() {
      connections = result;

      alerts = alerts
          .where(
            (item) => authorizedIds.contains(
              item['patientId'].toString(),
            ),
          )
          .toList();
    });

    // Only caregiver accounts fetch caregiver alerts.

    if (!widget.patient) {
      try {
        final response = await widget.api.request(
          'GET',
          '/caregiver/alerts',
        );

        final resultAlerts = rows(response['alerts']);

        if (mounted) {
          setState(() {
            alerts = resultAlerts;
            alertError = null;
          });
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            alerts = [];
            alertError = e.toString();
          });
        }
      }
    }
  }

  // ================= REFRESH DASHBOARD =================

  Future<void> load() async {
    if (!mounted || busy) return;

    setState(() {
      busy = true;
      error = null;
    });

    try {
      await fetchData();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          connections = [];
          alerts = [];
        });
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  // ================= CAREGIVER ACTIONS =================

  Future<void> action(
    String type, [
    String? id,
  ]) async {
    if (busy) return;

    if (type == 'claim' && code.text.trim().isEmpty) {
      notice(context, 'Enter the patient invitation code.');
      return;
    }

    setState(() {
      busy = true;
      error = null;
    });

    try {
      if (type == 'invite') {
        final result = await widget.api.request(
          'POST',
          '/caregiver/invites',
        );

        if (mounted) {
          setState(() {
            invite = result['code'].toString();
          });
        }
      } else if (type == 'claim') {
        await widget.api.request(
          'POST',
          '/caregiver/claim',
          {
            'code': code.text.trim(),
          },
        );

        if (mounted) {
          code.clear();

          await fetchData();

          if (mounted) {
            notice(
              context,
              'Patient connected successfully.',
            );
          }
        }
      } else if (type == 'revoke' && id != null) {
        await widget.api.request(
          'DELETE',
          '/caregiver/connections/$id',
        );

        if (mounted) {
          await fetchData();
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  // ================= OPEN PATIENT SCHEDULE =================

  Future<void> openPatient(
    String patientId,
    String patientName,
  ) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: Text(patientName),
          ),
          body: TodayPage(
            api: widget.api,
            patientId: patientId,
          ),
        ),
      ),
    );

    if (mounted) {
      await load();
    }
  }

  // ================= OPEN CAREGIVER ALERTS =================

  Future<void> openCaregiverAlerts() async {
    if (widget.patient) return;

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CaregiverAlertsPage(api: widget.api),
      ),
    );

    if (mounted) {
      await load();
    }
  }

  // ================= DASHBOARD STATISTICS =================

  Widget statCard(
    String label,
    int count,
    IconData icon,
    Color color,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: color.withValues(alpha: 0.20),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 27),
          const SizedBox(height: 10),
          Text(
            count.toString(),
            style: TextStyle(
              fontSize: 30,
              color: color,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  // ================= INDIVIDUAL ALERT CARD =================

  Widget alertCard(Map<String, dynamic> alert) {
    final missed = alert['status'] == 'MISSED';

    final color = missed
        ? const Color(0xFFB91C1C)
        : const Color(0xFFB45309);

    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor:
                    color.withValues(alpha: 0.10),
                child: Icon(
                  Icons.warning_amber_rounded,
                  color: color,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  missed
                      ? 'Reported missed'
                      : 'Overdue confirmation',
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          Text(
            alert['patientName'].toString(),
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 20,
              color: ink,
            ),
          ),

          const SizedBox(height: 6),

          Text(
            'Medication: ${alert['medicationName']}',
            style: const TextStyle(fontSize: 15),
          ),

          const SizedBox(height: 6),

          Text(
            'Scheduled: ${alert['scheduledTime']} IST',
            style: const TextStyle(fontSize: 14),
          ),

          Text(
            'Date: ${alert['date']}',
            style: const TextStyle(
              fontSize: 13,
              color: Color(0xFF526B73),
            ),
          ),

          const SizedBox(height: 12),

          Text(
            alert['message'].toString(),
            style: const TextStyle(
              color: Color(0xFF526B73),
            ),
          ),

          const SizedBox(height: 10),

          OutlinedButton.icon(
            onPressed: () => openPatient(
              alert['patientId'].toString(),
              alert['patientName'].toString(),
            ),
            icon: const Icon(Icons.visibility_outlined),
            label: const Text('View patient schedule'),
          ),
        ],
      ),
    );
  }

  // ================= MAIN USER INTERFACE =================

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        children: [
          heading(
            widget.patient
                ? 'Caregiver access'
                : 'Caregiver dashboard',
            widget.patient
                ? 'Choose who can view your daily schedule.'
                : 'Monitor your authorized patients.',
          ),

          if (busy)
            const LinearProgressIndicator(),

          if (error != null)
            panel(
              Column(
                children: [
                  Text(error!),
                  TextButton(
                    onPressed: busy ? null : load,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),

          // ================= PATIENT INTERFACE =================

          if (widget.patient)
            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Allow a trusted caregiver to view '
                    'today’s medication schedule, unconfirmed doses, '
                    'reported missed doses from the last seven days, '
                    'and low medicine supply alerts. '
                    'The invitation code expires after '
                    '15 minutes and can be used once.',
                  ),

                  const SizedBox(height: 12),

                  FilledButton.icon(
                    onPressed: busy
                        ? null
                        : () => action('invite'),
                    icon: const Icon(Icons.person_add_alt),
                    label: const Text('Create invitation'),
                  ),

                  if (invite != null) ...[
                    const SizedBox(height: 10),

                    SelectableText(
                      invite!,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    TextButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: invite!),
                        );

                        if (context.mounted) {
                          notice(
                            context,
                            'Invitation copied',
                          );
                        }
                      },
                      icon: const Icon(Icons.copy),
                      label: const Text('Copy code'),
                    ),
                  ],
                ],
              ),
            ),

          // ================= CAREGIVER DASHBOARD =================

          if (!widget.patient) ...[
            if (error == null && alertError == null)
              Row(
                children: [
                  Expanded(
                    child: statCard(
                      'Connected patients',
                      connections.length,
                      Icons.people_outline,
                      teal,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: statCard(
                      'Active alerts',
                      alerts.length,
                      Icons.notifications_active_outlined,
                      const Color(0xFFB45309),
                    ),
                  ),
                ],
              ),

            const SizedBox(height: 12),

            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: busy ? null : openCaregiverAlerts,
                icon: const Icon(Icons.notifications_active_outlined),
                label: const Text('View All Caregiver Alerts'),
              ),
            ),

            const SizedBox(height: 18),

            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Today’s medication alerts',
                    style: TextStyle(
                      color: ink,
                      fontSize: 21,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh alerts',
                  onPressed: busy ? null : load,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),

            const SizedBox(height: 8),

            if (alertError != null)
              panel(
                Column(
                  children: [
                    const Text(
                      'Unable to load caregiver alerts.',
                    ),
                    const SizedBox(height: 6),
                    Text(alertError!),
                    TextButton(
                      onPressed: busy ? null : load,
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),

            if (!busy &&
                error == null &&
                alertError == null &&
                alerts.isEmpty)
              panel(
                const Column(
                  children: [
                    Icon(
                      Icons.check_circle_outline,
                      color: Color(0xFF137C52),
                      size: 36,
                    ),
                    SizedBox(height: 10),
                    Text(
                      'No active alerts',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'No overdue confirmations or reported '
                      'missed doses for connected patients.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),

            for (final alert in alerts)
              alertCard(alert),

            const SizedBox(height: 12),

            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Connect a patient',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                    ),
                  ),

                  const SizedBox(height: 12),

                  TextField(
                    controller: code,
                    decoration: const InputDecoration(
                      labelText: 'Patient invitation code',
                      prefixIcon: Icon(Icons.key_outlined),
                    ),
                  ),

                  const SizedBox(height: 12),

                  FilledButton(
                    onPressed: busy
                        ? null
                        : () => action('claim'),
                    child: const Text('Connect'),
                  ),
                ],
              ),
            ),
          ],

          // ================= CONNECTION LIST =================

          const SizedBox(height: 8),

          Text(
            widget.patient
                ? 'Authorized caregivers'
                : 'Connected patients',
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.bold,
              color: ink,
            ),
          ),

          const SizedBox(height: 12),

          if (connections.isEmpty &&
              !busy &&
              error == null)
            panel(
              const Text(
                'No connections yet.',
              ),
            ),

          for (final item in connections)
            panel(
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFE2F2F1),
                  child: Icon(
                    Icons.person_outline,
                    color: teal,
                  ),
                ),

                title: Text(
                  item['name'].toString(),
                ),

                trailing: widget.patient
                    ? TextButton(
                        onPressed: busy
                            ? null
                            : () => action(
                                  'revoke',
                                  item['id'].toString(),
                                ),
                        child: const Text('Revoke'),
                      )
                    : const Icon(Icons.chevron_right),

                onTap: widget.patient
                    ? null
                    : () => openPatient(
                          item['id'].toString(),
                          item['name'].toString(),
                        ),
              ),
            ),

          if (!widget.patient)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                'Alerts are refreshed while this dashboard '
                'is open. An overdue confirmation does not '
                'prove a medication was missed.',
                style: TextStyle(
                  color: Color(0xFF526B73),
                  fontSize: 13,
                ),
                textAlign: TextAlign.center,
              ),
            ),
        ],
      ),
    );
  }
}

// ==================== MEDICATION HISTORY ====================

class HistoryPage extends StatefulWidget {
  final Api api;

  const HistoryPage({
    super.key,
    required this.api,
  });

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  int days = 7;

  bool busy = false;

  String? error;

  Map<String, dynamic>? data;

  @override
  void initState() {
    super.initState();
    load();
  }

  // Retrieve real medication history from the backend.

  Future<void> load([int? selectedDays]) async {
    if (!mounted || busy) return;

    setState(() {
      if (selectedDays != null) {
        days = selectedDays;
      }

      busy = true;
      error = null;
      data = null;
    });

    try {
      final result = await widget.api.request(
        'GET',
        '/history?days=$days',
      );

      if (mounted) {
        setState(() {
          data = Map<String, dynamic>.from(result);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          data = null;
        });
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  int number(dynamic value) {
    return value is num ? value.toInt() : 0;
  }

  // ================= STATISTICS CARD =================

  Widget summaryCard(
    String label,
    int count,
    IconData icon,
    Color color,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: color.withValues(alpha: 0.20),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon,
            color: color,
            size: 26,
          ),
          const SizedBox(height: 12),
          Text(
            count.toString(),
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  // ================= DAILY HISTORY CHART =================

  Widget dailyChart(
    List<Map<String, dynamic>> summary,
  ) {
    int maximum = 1;

    for (final day in summary) {
      final total =
          number(day['taken']) + number(day['missed']);

      if (total > maximum) {
        maximum = total;
      }
    }

    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Daily confirmation history',
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.bold,
              color: ink,
            ),
          ),

          const SizedBox(height: 12),

          const Wrap(
            spacing: 16,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.circle,
                    color: Color(0xFF137C52),
                    size: 12,
                  ),
                  SizedBox(width: 6),
                  Text('Taken'),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.circle,
                    color: Color(0xFFB91C1C),
                    size: 12,
                  ),
                  SizedBox(width: 6),
                  Text('Missed'),
                ],
              ),
            ],
          ),

          const SizedBox(height: 16),

          for (final day in summary)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  SizedBox(
                    width: 52,
                    child: Text(
                      day['date'].toString().substring(5),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),

                  Expanded(
                    child: SizedBox(
                      height: 20,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final takenWidth =
                              constraints.maxWidth *
                              number(day['taken']) /
                              maximum;

                          final missedWidth =
                              constraints.maxWidth *
                              number(day['missed']) /
                              maximum;

                          return Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFFE9EFF0),
                              borderRadius:
                                  BorderRadius.circular(5),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Row(
                              children: [
                                Container(
                                  width: takenWidth,
                                  color: const Color(
                                    0xFF137C52,
                                  ),
                                ),
                                Container(
                                  width: missedWidth,
                                  color: const Color(
                                    0xFFB91C1C,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),

                  const SizedBox(width: 8),

                  SizedBox(
                    width: 48,
                    child: Text(
                      '${day['taken']} / ${day['missed']}',
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          const Text(
            'Values show recorded taken / missed '
            'confirmations per day.',
            style: TextStyle(
              color: Color(0xFF526B73),
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  // ================= INDIVIDUAL HISTORY RECORD =================

  Widget historyCard(
    Map<String, dynamic> record,
  ) {
    final status = record['status'].toString();

    final color = statusColor(status);

    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor:
                    color.withValues(alpha: 0.10),
                child: Icon(
                  Icons.medication_outlined,
                  color: color,
                ),
              ),

              const SizedBox(width: 12),

              Expanded(
                child: Text(
                  record['medicationName'].toString(),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          Text(record['doseLabel'].toString()),

          const SizedBox(height: 8),

          Text(
            'Date: ${record['date']}',
            style: const TextStyle(fontSize: 14),
          ),

          Text(
            'Scheduled: '
            '${record['scheduledTime']} IST',
            style: const TextStyle(fontSize: 14),
          ),

          const SizedBox(height: 12),

          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 7,
            ),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              statusLabel(status),
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),

          if (record['recordedAt'] != null) ...[
            const SizedBox(height: 8),
            Text(
              'Recorded: '
              '${DateTime.parse(record['recordedAt']).toLocal()}'
                  .split('.')
                  .first,
              style: const TextStyle(
                color: Color(0xFF526B73),
                fontSize: 12,
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ================= MAIN HISTORY INTERFACE =================

  @override
  Widget build(BuildContext context) {
    final taken = number(data?['taken']);

    final missed = number(data?['missed']);

    final percentage =
        data?['reportedTakenPercentage'];

    final records = data == null
        ? <Map<String, dynamic>>[]
        : rows(data!['records']);

    final summary = data == null
        ? <Map<String, dynamic>>[]
        : rows(data!['dailySummary']);

    return RefreshIndicator(
      onRefresh: () => load(),
      child: ListView(
        physics:
            const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        children: [
          heading(
            'Medication history',
            'Review your recorded medication confirmations.',
          ),

          // Select the history period.

          SegmentedButton<int>(
            segments: const [
              ButtonSegment<int>(
                value: 7,
                label: Text('Last 7 days'),
              ),
              ButtonSegment<int>(
                value: 30,
                label: Text('Last 30 days'),
              ),
            ],
            selected: {days},
            showSelectedIcon: false,
            onSelectionChanged: busy
                ? null
                : (selected) {
                    load(selected.first);
                  },
          ),

          const SizedBox(height: 18),

          if (busy)
            const LinearProgressIndicator(),

          if (error != null)
            panel(
              Column(
                children: [
                  const Text(
                    'Unable to load history.',
                  ),
                  const SizedBox(height: 8),
                  Text(error!),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => load(),
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),

          if (data != null) ...[

            Text(
              '${data!['startDate']} to '
              '${data!['endDate']}',
              style: const TextStyle(
                color: Color(0xFF526B73),
              ),
            ),

            const SizedBox(height: 12),

            Row(
              children: [
                Expanded(
                  child: summaryCard(
                    'Reported taken',
                    taken,
                    Icons.check_circle_outline,
                    const Color(0xFF137C52),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: summaryCard(
                    'Reported missed',
                    missed,
                    Icons.cancel_outlined,
                    const Color(0xFFB91C1C),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 18),

            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: teal,
                borderRadius:
                    BorderRadius.circular(22),
              ),
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Reported taken percentage',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                    ),
                  ),

                  const SizedBox(height: 12),

                  Text(
                    percentage == null
                        ? 'No records'
                        : '${(percentage as num).toStringAsFixed(1)}%',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 34,
                      fontWeight: FontWeight.bold,
                    ),
                  ),

                  const SizedBox(height: 12),

                  if (percentage != null)
                    LinearProgressIndicator(
                      value: (percentage as num)
                              .toDouble() /
                          100,
                      backgroundColor: Colors.white24,
                      color: Colors.white,
                    ),

                  const SizedBox(height: 12),

                  Text(
                    '$taken taken out of '
                    '${taken + missed} '
                    'recorded confirmations',
                    style: const TextStyle(
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 18),

            dailyChart(summary),

            const SizedBox(height: 8),

            const Text(
              'Medication records',
              style: TextStyle(
                fontSize: 21,
                color: ink,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 14),

            if (records.isEmpty)
              panel(
                const Column(
                  children: [
                    Icon(
                      Icons.history,
                      size: 38,
                      color: teal,
                    ),
                    SizedBox(height: 10),
                    Text(
                      'No medication records found.',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Report a dose as taken or missed '
                      'to view it here.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),

            for (final record in records)
              historyCard(record),

            const SizedBox(height: 12),

            const Text(
              'Statistics are based on self-reported '
              'confirmations only. They do not measure '
              'all prescribed doses or prove ingestion.',
              style: TextStyle(
                color: Color(0xFF526B73),
                fontSize: 13,
              ),
            ),
          ],
        ],
      ),
    );
  }
}


