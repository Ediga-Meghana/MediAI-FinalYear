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
import 'ui_components.dart';
import 'medi_theme.dart';

const _inviteClipboard = MethodChannel('mediai/invitation');

Future<void> _clearInviteClipboard() async {
  try {
    await _inviteClipboard.invokeMethod<void>('clear');
  } on PlatformException {
    // Clearing is best effort while Android restricts clipboard access.
  } on MissingPluginException {
    // No Android clipboard in widget tests.
  }
}

void main() => runApp(const MediAI());

// ==================== DEVICE DISPLAY PREFERENCES ====================

// Only two non-sensitive display preferences are stored on this device.
// The bit mask makes saving both settings a single operation.
class _DisplayPreferences extends ValueNotifier<int> {
  _DisplayPreferences() : super(0);

  static const largeBit = 1;
  static const simpleBit = 2;
  static const themeMask = 12;
  static const _key = 'mediai_display_preferences_v1';
  final _store = SharedPreferencesAsync();
  bool _active = true;
  bool _edited = false;

  bool get large => (value & largeBit) != 0;
  bool get simple => (value & simpleBit) != 0;
  ThemeMode get themeMode => switch (value & themeMask) {
        4 => ThemeMode.light,
        8 => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  Future<void> restore() async {
    try {
      final saved = await _store.getInt(_key);
      if (_active && !_edited) value = (saved ?? 0) & 15;
    } catch (_) {
      // Preferences are optional. A storage problem must not block login.
    }
  }

  Future<void> save(int newValue) async {
    _edited = true;
    await _store.setInt(_key, newValue & 15);
    if (_active) value = newValue & 15;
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
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await display.save(next);
    } catch (_) {
      if (mounted)
        setState(() =>
            _error = 'Unable to save display settings. Please try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _updateTheme(ThemeMode mode) async {
    if (_saving) return;
    final encoded = switch (mode) {
      ThemeMode.system => 0,
      ThemeMode.light => 4,
      ThemeMode.dark => 8,
    };
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.display.save(
          (widget.display.value & ~_DisplayPreferences.themeMask) | encoded);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Unable to save theme. Please try again.');
      }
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
            heading('Make MediAI easier to use',
                'Choose a comfortable theme, text size and layout.'),
            DropdownButtonFormField<ThemeMode>(
              key: const ValueKey('themeModeDropdown'),
              initialValue: widget.display.themeMode,
              decoration: const InputDecoration(
                labelText: 'App theme',
                helperText: 'System Default follows your phone setting.',
              ),
              items: const [
                DropdownMenuItem(
                    value: ThemeMode.system, child: Text('System Default')),
                DropdownMenuItem(value: ThemeMode.light, child: Text('Light')),
                DropdownMenuItem(value: ThemeMode.dark, child: Text('Dark')),
              ],
              onChanged: _saving
                  ? null
                  : (mode) {
                      if (mode != null) _updateTheme(mode);
                    },
            ),
            const SizedBox(height: 12),
            Card(
              child: SwitchListTile(
                title: const Text('Larger text'),
                subtitle: const Text(
                    "Increase app text while respecting your phone's accessibility settings."),
                value: widget.display.large,
                onChanged: _saving
                    ? null
                    : (v) => _update(_DisplayPreferences.largeBit, v),
              ),
            ),
            Card(
              child: SwitchListTile(
                title: const Text('Simple dashboard'),
                subtitle: const Text(
                    'Show health services as a single list with large touch targets.'),
                value: widget.display.simple,
                onChanged: _saving
                    ? null
                    : (v) => _update(_DisplayPreferences.simpleBit, v),
              ),
            ),
            if (_saving) const LinearProgressIndicator(),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: Colors.red)),
            const SizedBox(height: 16),
            panel(Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Text preview',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.onSurface,
                        )),
                const SizedBox(height: 8),
                const Text('Your medicine schedule',
                    style: TextStyle(fontSize: 17)),
                const SizedBox(height: 4),
                const Text('You can review your saved medication reminders.'),
                const SizedBox(height: 10),
                Row(children: [
                  Icon(Icons.calendar_today_outlined,
                      color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 12),
                  const Expanded(child: Text("Today's schedule")),
                ]),
              ],
            )),
            const Text(
                'These settings are saved on this phone for both patient and caregiver accounts. '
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
  Api api = Api();
  String? sessionMessage;
  String? expiredOwner;
  bool cleaning = false;

  void endSession(String? message, {bool expired = false}) {
    if (!mounted || cleaning) return;
    unawaited(_clearInviteClipboard());
    expiredOwner =
        expired && user?['role'] == 'PATIENT' ? user!['id'] as String : null;
    OfflineService.clearSession(api);
    api.logout();
    setState(() {
      api = Api();
      user = null;
      sessionMessage = message;
      cleaning = !expired;
    });
    if (!expired) finishCleanup();
  }

  Future<void> finishCleanup() async {
    try {
      await NotificationService.instance
          .clearReminders()
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      sessionMessage =
          '${sessionMessage ?? "Signed out."} Reminder cleanup could not be verified. '
          'Old alerts may still appear. Check Android notification settings.';
    } finally {
      if (mounted) setState(() => cleaning = false);
    }
  }

  Future<void> signedIn(Map<String, dynamic> value) async {
    // Token rotation must not stop medication reminders for the same patient.
    // Clear generic alerts before switching users after a session lock.
    if (expiredOwner != null && expiredOwner != api.patientId) {
      try {
        await NotificationService.instance
            .clearReminders()
            .timeout(const Duration(seconds: 8));
      } catch (_) {
        api.logout();
        if (mounted)
          setState(() {
            sessionMessage =
                'Reminder cleanup failed. Check Android notification settings and sign in again.';
          });
        return;
      }
    }
    if (!mounted || api.token == null) return;
    expiredOwner = null;
    api.onExpired =
        () => endSession('Session expired. Sign in again.', expired: true);
    setState(() {
      sessionMessage = null;
      user = value;
    });
  }

  final _DisplayPreferences display = _DisplayPreferences();
  Map<String, dynamic>? user;

  @override
  void initState() {
    super.initState();
    display.restore();
  }

  @override
  void dispose() {
    api.logout();
    display.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: display,
        builder: (context, value, _) => MaterialApp(
          key: ObjectKey(api),
          debugShowCheckedModeBanner: false,
          title: 'MediAI',
          builder: (context, child) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: display.large
                  ? media.copyWith(
                      textScaler: media.textScaler.clamp(minScaleFactor: 1.25))
                  : media,
              child: child ?? const SizedBox.shrink(),
            );
          },
          theme: MediTheme.light(),
          darkTheme: MediTheme.dark(),
          themeMode: display.themeMode,
          home: cleaning
              ? const Scaffold(
                  body: Center(child: Text('Signing out securely...')))
              : user == null
                  ? LoginPage(
                      api: api,
                      display: display,
                      message: sessionMessage,
                      onLogin: signedIn,
                    )
                  : HomePage(
                      api: api,
                      display: display,
                      user: user!,
                      onLogout: endSession,
                    ),
        ),
      );
}

// ==================== REUSABLE UI ====================

Widget panel(Widget child) => MediCard(child: child);

Widget heading(String title, String subtitle) =>
    MediSectionHeading(title: title, subtitle: subtitle);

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

List<Map<String, dynamic>> caregiverDashboardAlertItems(
  dynamic response,
  Set<String> authorizedPatientIds,
) {
  if (response is! Map ||
      response['missedDoses'] is! List ||
      response['unconfirmedDoses'] is! List ||
      response['lowStockMedicines'] is! List) {
    throw const ApiException('Unexpected caregiver alerts response.');
  }

  final result = <Map<String, dynamic>>[];
  for (final category in [
    ('missedDoses', 'MISSED'),
    ('unconfirmedDoses', 'UNCONFIRMED'),
    ('lowStockMedicines', 'LOW_STOCK'),
  ]) {
    for (final raw in response[category.$1] as List) {
      if (raw is! Map) {
        throw const ApiException('Unexpected caregiver alert item.');
      }
      final item = Map<String, dynamic>.from(raw);
      final patientId = item['patientId']?.toString();
      if (patientId == null || !authorizedPatientIds.contains(patientId)) {
        throw const ApiException(
            'Caregiver alert did not match a connected patient. Refresh connections.');
      }
      result.add({
        ...item,
        'alertType': category.$2,
        'status': category.$2,
        'date': item['doseDate'],
        'message': switch (category.$2) {
          'MISSED' => 'This dose was recorded as missed.',
          'UNCONFIRMED' =>
            'The scheduled time passed, but intake was not confirmed.',
          _ => 'Medicine supply is at or below its saved refill threshold.',
        },
      });
    }
  }
  return result;
}

// ==================== LOGIN AND REGISTRATION ====================

class LoginPage extends StatefulWidget {
  final Api api;
  final _DisplayPreferences display;
  final Future<void> Function(Map<String, dynamic>) onLogin;
  final String? message;

  const LoginPage({
    super.key,
    required this.api,
    required this.display,
    required this.onLogin,
    this.message,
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

      if (widget.api.patientId != null) {
        try {
          await OfflineService.forSession(widget.api).restore();
        } on StateError {
          // Today shows a storage warning and blocks changes until a verified read.
        }
      }
      if (mounted && widget.api.token != null) await widget.onLogin(data);
    } catch (e) {
      if (mounted) setState(() => error = userError(e));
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
                      Align(
                        alignment: Alignment.centerLeft,
                        child: CircleAvatar(
                          radius: 29,
                          backgroundColor:
                              Theme.of(context).colorScheme.primary,
                          child: Icon(
                            Icons.medical_services_outlined,
                            color: Theme.of(context).colorScheme.onPrimary,
                            size: 30,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      if (widget.message != null)
                        Semantics(
                            liveRegion: true, child: Text(widget.message!)),
                      heading(
                        'MediAI',
                        signup
                            ? 'Create your patient or caregiver account.'
                            : 'Your medication schedule, in one place.',
                      ),
                      TextButton.icon(
                        onPressed: busy
                            ? null
                            : () => _openDisplay(context, widget.display),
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
                                validator: (v) => v == null || v.trim().isEmpty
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
                                onChanged: busy
                                    ? null
                                    : (v) => setState(() => role = v!),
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
                        'Academic prototype  |  Use fictional accounts and medication records only.',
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
  final ValueChanged<String?> onLogout;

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
  String? assistantDraft;

  bool testingNotification = false;

  bool get patient => widget.user['role'] == 'PATIENT';
  @override
  void initState() {
    super.initState();

    if (patient) {
      NotificationService.instance.beginPatientSession(widget.api.patientId);

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          testNotification(askPermission: false);
        }
      });
    }
  }

  // Synchronize actual medication reminders with Android.

  Future<void> openMedicineScannerFromMore() async {
    final scannedName = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => const MedicineScannerPage(),
      ),
    );
    if (!mounted || scannedName == null || scannedName.trim().isEmpty) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => MedicineForm(
          api: widget.api,
          initialName: scannedName.trim(),
        ),
      ),
    );
    if (saved == true && mounted) setState(() => index = 1);
  }

  Future<void> testNotification({
    bool askPermission = true,
  }) async {
    if (testingNotification || !patient) return;

    setState(() => testingNotification = true);

    try {
      final medications = rows(
        await widget.api.request('GET', '/medications'),
      );

      if (!mounted || locked) return;

      final message = await NotificationService.instance.syncSchedules(
        medications,
        askPermission: askPermission,
        refresh: askPermission,
      );

      if (mounted && !locked && message.isNotEmpty) {
        notice(context, message);
      }
    } catch (e) {
      if (mounted && !locked) {
        NotificationService.instance.reportUnavailable();
        notice(context, 'Reminder setup failed: ${userError(e)}');
      }
    } finally {
      if (mounted) {
        setState(() => testingNotification = false);
      }
    }
  }

  bool locked = false;
  bool processing = false;
  bool confirmDiscard = false;

  void signOut() {
    if (locked) return;
    unawaited(_clearInviteClipboard());
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    setState(() => locked = true);
    if (!patient || widget.api.patientId == null) {
      widget.onLogout(null);
      return;
    }
    final cache = OfflineService.forSession(widget.api);
    if (!cache.ready || cache.syncing) {
      widget
          .onLogout('Signed out. Sign in again to verify any pending changes.');
    } else if (!cache.hasPending) {
      widget.onLogout(null);
    }
  }

  Future<void> finishPending({required bool discard}) async {
    if (processing || widget.api.patientId == null) return;
    setState(() => processing = true);
    final cache = OfflineService.forSession(widget.api);
    String? message;
    try {
      if (discard) {
        await cache.discardAll();
      } else {
        await cache.syncEligible();
        message = cache.hasPending
            ? 'Unresolved confirmations retained securely. Review after signing in.'
            : 'Synchronized. Signed out.';
      }
    } catch (_) {
      message =
          'Changes could not be verified. Sign in again to review saved confirmations.';
    }
    if (mounted && cache.active) widget.onLogout(message);
  }

  Widget logoutScreen() => PopScope(
        canPop: false,
        child: Scaffold(
            body: SafeArea(
                child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Text('Signing out', style: TextStyle(fontSize: 24)),
            if (processing) ...[
              Text(confirmDiscard
                  ? 'Removing local confirmations...'
                  : 'Synchronizing...'),
              const LinearProgressIndicator(),
              if (!confirmDiscard)
                OutlinedButton(
                  onPressed: () => widget.onLogout(
                      'Signed out. Review any interrupted changes after signing in.'),
                  child: const Text(
                      'Finish sign-out and retain remaining reports'),
                ),
            ] else ...[
              const Text('Pending confirmations are encrypted on this device. '
                  'Sync sends eligible reports for today only. Conflicts and earlier dates stay saved for review.'),
              FilledButton(
                  onPressed: () => finishPending(discard: false),
                  child: const Text('Sync and sign out')),
              OutlinedButton(
                  onPressed: () => widget
                      .onLogout('Pending confirmations retained securely.'),
                  child: const Text('Keep encrypted and sign out')),
              if (confirmDiscard)
                const Text(
                    'Permanently remove all unsynchronized reports for this account, including earlier dates? Server records will not change.'),
              TextButton(
                  onPressed: () {
                    if (confirmDiscard) {
                      finishPending(discard: true);
                    } else {
                      setState(() => confirmDiscard = true);
                    }
                  },
                  child: Text(confirmDiscard
                      ? 'Confirm permanent removal and sign out'
                      : 'Discard pending reports...')),
            ],
          ],
        ))),
      );

  @override
  Widget build(BuildContext context) {
    if (locked) return logoutScreen();
    final queue = patient && widget.api.patientId != null
        ? OfflineService.forSession(widget.api)
        : null;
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
              initialDraft: assistantDraft,
              onInitialDraftApplied: () => assistantDraft = null,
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
              onOpenAssistant: (draft) => setState(() {
                assistantDraft = draft;
                index = 7;
              }),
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

    final selectedDestination = patient
        ? switch (index) { -1 => 0, 1 => 1, 7 => 2, _ => 3 }
        : switch (index) { -1 => 0, 0 => 1, 1 => 2, _ => 3 };

    return PopScope(
      canPop: index < 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && index >= 0 && !testingNotification) {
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
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (patient)
              ValueListenableBuilder<String?>(
                valueListenable: NotificationService.instance.warning,
                builder: (context, message, _) => message == null
                    ? const SizedBox.shrink()
                    : Container(
                        color: Theme.of(context).colorScheme.errorContainer,
                        padding: const EdgeInsets.all(12),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(message,
                              style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onErrorContainer,
                              )),
                        ),
                      ),
              ),
            if (index < 0 && queue != null && !queue.ready)
              TextButton.icon(
                onPressed: () => setState(() => index = 0),
                icon: const Icon(Icons.sync_problem),
                label: const Text("Check secure storage in Today's schedule"),
              ),
            if (index >= 0 && !(patient && index == 14))
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  'Hello, ${widget.user['name']} | '
                  '${patient ? 'Patient' : 'Caregiver'}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (testingNotification) const LinearProgressIndicator(),
            Expanded(
              child: AbsorbPointer(
                absorbing: testingNotification,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: patient && index < 0
                      ? PatientDashboard(
                          key: ValueKey('dashboard$refresh'),
                          api: widget.api,
                          name: widget.user['name']?.toString() ?? 'Patient',
                          simple: widget.display.simple,
                          pendingCount: queue?.pendingCount ?? 0,
                          onOpen: (value) => setState(() => index = value),
                        )
                      : !patient && index < 0
                          ? CaregiverHomePage(
                              key: ValueKey('caregiverHome$refresh'),
                              api: widget.api,
                              name: widget.user['name']?.toString() ??
                                  'Caregiver',
                              onOpen: (value) => setState(() => index = value),
                            )
                          : index == 14
                              ? MorePage(
                                  patient: patient,
                                  patientName:
                                      widget.user['name']?.toString() ??
                                          'Patient',
                                  onOpen: (value) =>
                                      setState(() => index = value),
                                  onScanMedicine: openMedicineScannerFromMore,
                                  onNotifications: patient
                                      ? testingNotification
                                          ? null
                                          : testNotification
                                      : null,
                                  onDisplaySettings: testingNotification
                                      ? null
                                      : () =>
                                          _openDisplay(context, widget.display),
                                  onRefresh: testingNotification
                                      ? null
                                      : () => setState(() => refresh++),
                                  onSignOut: signOut,
                                )
                              : pages[patient ? index : (index == 1 ? 1 : 0)],
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: MediPrimaryNavigation(
          patient: patient,
          selectedIndex: selectedDestination,
          onSelected: (destination) {
            final next = patient
                ? switch (destination) { 0 => -1, 1 => 1, 2 => 7, _ => 14 }
                : switch (destination) { 0 => -1, 1 => 0, 2 => 1, _ => 14 };
            setState(() => index = next);
          },
        ),
      ),
    );
  }
}

// ==================== PATIENT DASHBOARD CARDS ====================

class PatientDashboard extends StatefulWidget {
  const PatientDashboard(
      {super.key,
      required this.api,
      required this.name,
      required this.onOpen,
      required this.simple,
      required this.pendingCount});
  final Api api;
  final String name;
  final ValueChanged<int> onOpen;
  final bool simple;
  final int pendingCount;

  @override
  State<PatientDashboard> createState() => _PatientDashboardState();
}

class _DashboardOverview {
  const _DashboardOverview(
      {this.doses = const [],
      this.stock = const [],
      this.appointments = const [],
      this.available = false});
  final List<Map<String, dynamic>> doses;
  final List<Map<String, dynamic>> stock;
  final List<Map<String, dynamic>> appointments;
  final bool available;
}

class _PatientDashboardState extends State<PatientDashboard> {
  late Future<_DashboardOverview> _overviewFuture;

  @override
  void initState() {
    super.initState();
    _overviewFuture = _loadOverview();
  }

  Future<dynamic> _request(String path) async {
    try {
      return await widget.api.request('GET', path);
    } catch (_) {
      return null;
    }
  }

  List<Map<String, dynamic>> _readRows(dynamic result, [String? key]) {
    final value = result is Map ? result[key ?? 'doses'] : result;
    if (value is! List) return const [];
    try {
      return rows(value);
    } catch (_) {
      return const [];
    }
  }

  Future<_DashboardOverview> _loadOverview() async {
    final responses = await Future.wait([
      _request('/today'),
      _request('/inventory'),
      _request('/appointments'),
    ]);
    return _DashboardOverview(
      doses: _readRows(responses[0], 'doses'),
      stock: _readRows(responses[1]),
      appointments: _readRows(responses[2]),
      available: responses.any((value) => value != null),
    );
  }

  String get _greeting {
    final hour = DateTime.now().hour;
    return hour < 12
        ? 'Good morning'
        : hour < 17
            ? 'Good afternoon'
            : 'Good evening';
  }

  String _appointmentText(Map<String, dynamic> appointment) {
    final at =
        DateTime.tryParse(appointment['appointmentAt']?.toString() ?? '');
    final date = at == null
        ? ''
        : MaterialLocalizations.of(context).formatMediumDate(at);
    final doctor = appointment['doctorName']?.toString().trim();
    return [if (doctor != null && doctor.isNotEmpty) doctor, date]
        .where((part) => part.isNotEmpty)
        .join(' - ');
  }

  Widget _overview(_DashboardOverview value) {
    final taken = value.doses.where((dose) => dose['status'] == 'TAKEN').length;
    final pending = value.doses
        .where((dose) =>
            dose['status'] == 'PENDING' || dose['status'] == 'OVERDUE')
        .toList();
    final low = value.stock
        .where((item) =>
            item['lowStock'] == true ||
            item['lowStock'] == 1 ||
            item['lowStock'] == 'true')
        .toList();
    final appointments = value.appointments.where((item) {
      final at = DateTime.tryParse(item['appointmentAt']?.toString() ?? '');
      return item['status'] == 'SCHEDULED' &&
          at != null &&
          !at.isBefore(DateTime.now());
    }).toList()
      ..sort((a, b) => a['appointmentAt']
          .toString()
          .compareTo(b['appointmentAt'].toString()));
    final nextDose = pending.isEmpty ? null : pending.first;
    final colors = Theme.of(context).colorScheme;

    if (!value.available) {
      return MediCard(
        child: Row(
          children: [
            const Expanded(child: Text("Today's summary could not load.")),
            TextButton(
              onPressed: () =>
                  setState(() => _overviewFuture = _loadOverview()),
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (low.isNotEmpty || appointments.isNotEmpty)
          MediCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Important updates',
                    style: Theme.of(context)
                        .textTheme
                        .titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700)),
                if (low.isNotEmpty)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading:
                        Icon(Icons.inventory_2_outlined, color: colors.error),
                    title: Text('Low medicine stock (${low.length})'),
                    subtitle: Text(low
                        .take(3)
                        .map((item) => item['name'].toString())
                        .join(', ')),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => widget.onOpen(6),
                  ),
                if (appointments.isNotEmpty)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.event_available_outlined,
                        color: colors.primary),
                    title: const Text('Upcoming appointment'),
                    subtitle: Text(_appointmentText(appointments.first)),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => widget.onOpen(10),
                  ),
              ],
            ),
          ),
        MediCard(
          onTap: () => widget.onOpen(0),
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.alarm_outlined, color: colors.primary),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text('Next scheduled medicine',
                        style: Theme.of(context)
                            .textTheme
                            .labelLarge
                            ?.copyWith(color: colors.onSurfaceVariant)),
                  ),
                  Icon(Icons.chevron_right, color: colors.onSurfaceVariant),
                ],
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.only(left: 29),
                child: Text(
                  nextDose == null
                      ? value.doses.isEmpty
                          ? 'No medicines scheduled today'
                          : 'No doses remain pending today'
                      : '${nextDose['name']} at ${nextDose['time']}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (nextDose?['status'] == 'OVERDUE')
                Padding(
                  padding: const EdgeInsets.only(left: 29, top: 2),
                  child: Text('Overdue',
                      style: TextStyle(
                          color: colors.error, fontWeight: FontWeight.w600)),
                ),
              const SizedBox(height: 12),
              Divider(height: 1, color: colors.outlineVariant),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text("Today's medicines",
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                  Text(
                    value.doses.isEmpty
                        ? 'No doses'
                        : '$taken of ${value.doses.length}',
                    style: TextStyle(
                        color: colors.primary, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              LinearProgressIndicator(
                value: value.doses.isEmpty ? 0 : taken / value.doses.length,
                minHeight: 6,
                borderRadius: BorderRadius.circular(99),
              ),
              if (value.doses.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('No scheduled doses today.',
                      style: TextStyle(color: colors.onSurfaceVariant)),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _scanMedicine() async {
    final scannedName = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => const MedicineScannerPage(),
      ),
    );
    if (!mounted || scannedName == null || scannedName.trim().isEmpty) return;

    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => MedicineForm(
          api: widget.api,
          initialName: scannedName.trim(),
        ),
      ),
    );
    if (saved == true && mounted) widget.onOpen(1);
  }

  Widget _quickAction(
          String title, IconData icon, VoidCallback onTap, double height) =>
      MediCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        child: SizedBox(
          height: height,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.max,
            children: [
              Icon(icon,
                  color: Theme.of(context).colorScheme.primary, size: 23),
              const SizedBox(height: 7),
              Flexible(
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  softWrap: true,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
        children: [
          MediCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 20,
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
                      Text('$_greeting,',
                          style: Theme.of(context).textTheme.bodyMedium),
                      Text(widget.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  key: const ValueKey('homeEmergencyAccess'),
                  onPressed: () => widget.onOpen(8),
                  style: FilledButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  icon: const Icon(Icons.emergency_outlined),
                  label: const Text('SOS'),
                ),
              ],
            ),
          ),
          if (widget.pendingCount > 0)
            MediCard(
              onTap: () => widget.onOpen(0),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  Icon(Icons.sync_problem_outlined,
                      color: Theme.of(context).colorScheme.error),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${widget.pendingCount} medication confirmation${widget.pendingCount == 1 ? '' : 's'} waiting to sync',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
          FutureBuilder<_DashboardOverview>(
            future: _overviewFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return MediCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text("Loading today's summary"),
                      const SizedBox(height: 10),
                      const LinearProgressIndicator(),
                    ],
                  ),
                );
              }
              return _overview(snapshot.data ?? const _DashboardOverview());
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 2, 2, 8),
            child: Text(
              'Quick actions',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth < 280 ? 1 : 2;
              final scale = MediaQuery.textScalerOf(context).scale(1);
              final tileHeight = (110 * scale).clamp(110.0, 185.0);
              final actions = [
                (
                  'Record health',
                  Icons.monitor_heart_outlined,
                  () => widget.onOpen(5)
                ),
                (
                  'Symptom tracker',
                  Icons.healing_outlined,
                  () => widget.onOpen(12)
                ),
                (
                  'Scan medicine',
                  Icons.document_scanner_outlined,
                  _scanMedicine
                ),
                (
                  'Appointments',
                  Icons.event_available_outlined,
                  () => widget.onOpen(10)
                ),
              ];
              return GridView.count(
                crossAxisCount: columns,
                crossAxisSpacing: 10,
                mainAxisSpacing: 0,
                mainAxisExtent: tileHeight,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                children: [
                  for (final action in actions)
                    _quickAction(
                        action.$1, action.$2, action.$3, tileHeight - 36),
                ],
              );
            },
          ),
          MediCard(
            onTap: () => widget.onOpen(7),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(Icons.forum_outlined,
                    color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Ask AI Assistant',
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      Text('Ask a health or wellness question',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant)),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
        ],
      );
}

class CaregiverHomePage extends StatefulWidget {
  const CaregiverHomePage({
    super.key,
    required this.api,
    required this.name,
    required this.onOpen,
  });

  final Api api;
  final String name;
  final ValueChanged<int> onOpen;

  @override
  State<CaregiverHomePage> createState() => _CaregiverHomePageState();
}

class _CaregiverHomePageState extends State<CaregiverHomePage> {
  bool _busy = false;
  String? _connectionsError;
  String? _alertsError;
  List<Map<String, dynamic>> _connections = [];
  List<Map<String, dynamic>> _alerts = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (!mounted || _busy) return;
    setState(() {
      _busy = true;
      _connectionsError = null;
      _alertsError = null;
    });
    try {
      final rawConnections =
          await widget.api.request('GET', '/caregiver/connections');
      if (rawConnections is! List ||
          rawConnections.any((item) => item is! Map)) {
        throw const ApiException('Unexpected caregiver connections response.');
      }
      final connections = rawConnections
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
      if (connections.any((item) =>
          item['id']?.toString().isEmpty != false ||
          item['name']?.toString().isEmpty != false)) {
        throw const ApiException('Invalid caregiver connection record.');
      }
      if (!mounted) return;
      setState(() => _connections = connections);
      final authorizedIds =
          connections.map((item) => item['id'].toString()).toSet();
      try {
        final rawAlerts = await widget.api.request('GET', '/caregiver/alerts');
        final alerts = caregiverDashboardAlertItems(rawAlerts, authorizedIds);
        if (mounted) {
          setState(() {
            _alerts = alerts;
            _alertsError = null;
          });
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            _alerts = [];
            _alertsError = userError(e);
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _connections = [];
          _alerts = [];
          _connectionsError = userError(e);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openPatient(Map<String, dynamic> patient) async {
    final patientId = (patient['id'] ?? patient['patientId'])?.toString();
    final patientName =
        (patient['name'] ?? patient['patientName'])?.toString() ??
            'Connected patient';
    if (patientId == null || patientId.isEmpty) {
      notice(
          context, 'This patient record is unavailable. Refresh connections.');
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(patientName)),
          body: TodayPage(
            api: widget.api,
            patientId: patientId,
          ),
        ),
      ),
    );
    if (mounted) await load();
  }

  Future<void> _openAllAlerts() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => CaregiverAlertsPage(api: widget.api)),
    );
    if (mounted) await load();
  }

  Widget _stat(String label, String value, IconData icon) => Expanded(
        child: MediCard(
          padding: const EdgeInsets.all(13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 8),
              Text(value,
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w700)),
              Text(label,
                  style: Theme.of(context).textTheme.labelMedium,
                  softWrap: true),
            ],
          ),
        ),
      );

  String _alertLabel(Map<String, dynamic> alert) =>
      switch (alert['alertType']) {
        'MISSED' => 'Reported missed',
        'UNCONFIRMED' => 'Intake not confirmed',
        _ => 'Low medicine supply',
      };

  Widget _alertPreview(Map<String, dynamic> alert) {
    final type = alert['alertType'];
    final lowStock = type == 'LOW_STOCK';
    final detail = lowStock
        ? '${alert['remainingQuantity'] ?? 'Not recorded'} ${alert['stockUnit'] ?? 'units'} remaining'
        : '${alert['doseDate'] ?? ''} at ${alert['scheduledTime'] ?? ''} IST';
    return MediCard(
      onTap: () => _openPatient(alert),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          lowStock
              ? Icons.inventory_2_outlined
              : Icons.notifications_active_outlined,
          color: type == 'MISSED'
              ? Theme.of(context).colorScheme.error
              : Theme.of(context).colorScheme.primary,
        ),
        title: Text(alert['patientName']?.toString() ?? 'Connected patient',
            style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          '${alert['medicationName'] ?? 'Medicine'} · ${_alertLabel(alert)}\n$detail',
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }

  Widget _quickActions(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth < 260 ? 1 : 2;
          final scale = MediaQuery.textScalerOf(context).scale(1);
          final extent =
              (146 + (scale - 1).clamp(0.0, 1.5) * 120).clamp(146.0, 326.0);
          final actions = [
            (
              'Connect Patient',
              Icons.person_add_alt_1_outlined,
              () => widget.onOpen(0)
            ),
            ('All Alerts', Icons.notifications_active_outlined, _openAllAlerts),
          ];
          return GridView.builder(
            key: const ValueKey('caregiverQuickActions'),
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: actions.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              mainAxisExtent: extent,
            ),
            itemBuilder: (context, index) => MediCard(
              key: ValueKey('caregiverAction_${actions[index].$1}'),
              onTap: actions[index].$3,
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(actions[index].$2,
                      color: Theme.of(context).colorScheme.primary, size: 27),
                  const SizedBox(height: 8),
                  Text(actions[index].$1,
                      textAlign: TextAlign.center,
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          children: [
            MediCard(
              key: const ValueKey('caregiverProfileHeader'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(children: [
                CircleAvatar(
                  backgroundColor:
                      Theme.of(context).colorScheme.secondaryContainer,
                  child: Icon(Icons.person_outline,
                      color: Theme.of(context).colorScheme.primary),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Caregiver home',
                          style: Theme.of(context).textTheme.bodySmall),
                      Text(widget.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh caregiver dashboard',
                  onPressed: _busy ? null : load,
                  icon: const Icon(Icons.refresh),
                ),
              ]),
            ),
            if (_busy) const LinearProgressIndicator(),
            const SizedBox(height: 6),
            Row(children: [
              _stat(
                  'Connected patients',
                  _busy
                      ? '…'
                      : _connectionsError == null
                          ? '${_connections.length}'
                          : '—',
                  Icons.people_outline),
              const SizedBox(width: 10),
              _stat(
                  'Available alerts',
                  _busy
                      ? '…'
                      : _alertsError == null
                          ? '${_alerts.length}'
                          : '—',
                  Icons.notifications_active_outlined),
            ]),
            const SizedBox(height: 8),
            Text("Today's medication alerts",
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
            if (_alertsError != null)
              MediCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Unable to load caregiver alerts.'),
                    const SizedBox(height: 6),
                    Text(_alertsError!),
                    TextButton.icon(
                      onPressed: _busy ? null : load,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry alerts'),
                    ),
                  ],
                ),
              )
            else if (_busy)
              const MediCard(child: Text('Loading medication alerts...'))
            else if (_alerts.isEmpty)
              const MediCard(
                  child: Text('No active alerts for connected patients.'))
            else
              for (final alert in _alerts.take(4)) _alertPreview(alert),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                    child: Text('Connected patients',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700))),
              ],
            ),
            if (_connectionsError != null)
              MediCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_connectionsError!),
                    TextButton(
                        onPressed: _busy ? null : load,
                        child: const Text('Retry')),
                  ],
                ),
              )
            else if (_busy)
              const MediCard(child: Text('Loading connected patients...'))
            else if (_connections.isEmpty)
              const MediCard(child: Text('No connected patients yet.'))
            else
              for (final patient in _connections)
                MediCard(
                  onTap: () => _openPatient(patient),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor:
                          Theme.of(context).colorScheme.secondaryContainer,
                      child: Icon(Icons.person_outline,
                          color: Theme.of(context).colorScheme.primary),
                    ),
                    title: Text(patient['name'].toString(),
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('View authorized schedule'),
                    trailing: const Icon(Icons.chevron_right),
                  ),
                ),
            const SizedBox(height: 8),
            _quickActions(context),
          ],
        ),
      );
}

class MorePage extends StatelessWidget {
  const MorePage({
    super.key,
    required this.patient,
    required this.onOpen,
    this.patientName = 'Patient',
    this.onScanMedicine,
    this.onNotifications,
    this.onDisplaySettings,
    this.onRefresh,
    this.onSignOut,
  });

  final bool patient;
  final String patientName;
  final ValueChanged<int> onOpen;
  final VoidCallback? onScanMedicine;
  final VoidCallback? onNotifications;
  final VoidCallback? onDisplaySettings;
  final VoidCallback? onRefresh;
  final VoidCallback? onSignOut;

  Widget _actionGrid(
    BuildContext context,
    String title,
    List<({String title, IconData icon, int? route, VoidCallback? action})>
        items,
  ) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(title,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
          ),
          LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth < 260 ? 1 : 2;
            final scale = MediaQuery.textScalerOf(context).scale(1);
            final cardHeight =
                (130 + (scale - 1).clamp(0.0, 1.5) * 150).clamp(130.0, 355.0);
            return GridView.builder(
              key: ValueKey('moreGrid_$title'),
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: items.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                mainAxisExtent: cardHeight,
              ),
              itemBuilder: (context, index) {
                final item = items[index];
                return MediCard(
                  key: ValueKey('moreAction_${item.title}'),
                  onTap: item.action ??
                      (item.route == null ? null : () => onOpen(item.route!)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(item.icon,
                          color: Theme.of(context).colorScheme.primary,
                          size: 25),
                      const SizedBox(height: 8),
                      Flexible(
                        child: Text(
                          item.title,
                          textAlign: TextAlign.center,
                          softWrap: true,
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          }),
          const SizedBox(height: 14),
        ],
      );

  Widget _profileCard(BuildContext context) => MediCard(
        key: const ValueKey('moreProfileHeader'),
        onTap: () => onOpen(4),
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
            child: Icon(Icons.person_outline,
                color: Theme.of(context).colorScheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(patientName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
                Text('Health profile',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
          const Icon(Icons.chevron_right),
        ]),
      );

  Widget _emergencyCard(BuildContext context) => Card(
        key: const ValueKey('moreEmergencyAccess'),
        color: Theme.of(context).colorScheme.errorContainer,
        margin: const EdgeInsets.only(bottom: 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
              color: Theme.of(context).colorScheme.error.withValues(alpha: .3)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => onOpen(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(children: [
              Icon(Icons.emergency_outlined,
                  color: Theme.of(context).colorScheme.error, size: 27),
              const SizedBox(width: 11),
              Expanded(
                  child: Text('Emergency Contacts',
                      style: Theme.of(context)
                          .textTheme
                          .titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700))),
              FilledButton.tonal(
                onPressed: () => onOpen(8),
                style: FilledButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error),
                child: const Text('Open'),
              ),
            ]),
          ),
        ),
      );

  Widget _personalize(BuildContext context) => _actionGrid(
        context,
        'Personalize',
        [
          if (onDisplaySettings != null)
            (
              title: 'Accessibility',
              icon: Icons.accessibility_new_outlined,
              route: null,
              action: onDisplaySettings,
            ),
          if (onDisplaySettings != null)
            (
              title: 'Appearance',
              icon: Icons.palette_outlined,
              route: null,
              action: onDisplaySettings,
            ),
          if (onNotifications != null)
            (
              title: 'Notifications & reminders',
              icon: Icons.notifications_active_outlined,
              route: null,
              action: onNotifications,
            ),
          if (onRefresh != null)
            (
              title: 'Refresh data',
              icon: Icons.refresh,
              route: null,
              action: onRefresh,
            ),
        ],
      );

  Widget _signOut(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 8),
        child: FilledButton.tonalIcon(
          key: const ValueKey('moreSignOut'),
          onPressed: onSignOut,
          icon: const Icon(Icons.logout),
          label: const Text('Sign out'),
        ),
      );

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('More',
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                if (patient) ...[
                  _profileCard(context),
                  const SizedBox(height: 10),
                  _emergencyCard(context),
                  _actionGrid(context, 'Health & Wellness', [
                    (
                      title: 'Health Monitoring',
                      icon: Icons.monitor_heart_outlined,
                      route: 5,
                      action: null
                    ),
                    (
                      title: 'Symptom Tracker',
                      icon: Icons.healing_outlined,
                      route: 12,
                      action: null
                    ),
                    (
                      title: 'Health Reports',
                      icon: Icons.description_outlined,
                      route: 9,
                      action: null
                    ),
                    (
                      title: 'Lifestyle Information',
                      icon: Icons.directions_walk_outlined,
                      route: 4,
                      action: null
                    ),
                  ]),
                  _actionGrid(context, 'Medical Management', [
                    (
                      title: 'Medical Documents',
                      icon: Icons.folder_open_outlined,
                      route: 11,
                      action: null
                    ),
                    (
                      title: 'Appointments',
                      icon: Icons.event_available_outlined,
                      route: 10,
                      action: null
                    ),
                    (
                      title: 'Medicine Inventory',
                      icon: Icons.inventory_2_outlined,
                      route: 6,
                      action: null
                    ),
                    (
                      title: 'Medicine Scanner',
                      icon: Icons.document_scanner_outlined,
                      route: null,
                      action: onScanMedicine
                    ),
                  ]),
                  _actionGrid(context, 'Care & Support', [
                    (
                      title: 'Caregiver Connections',
                      icon: Icons.people_outline,
                      route: 3,
                      action: null
                    ),
                    (
                      title: 'Activity History',
                      icon: Icons.history,
                      route: 13,
                      action: null
                    ),
                    (
                      title: "Today's schedule",
                      icon: Icons.calendar_today_outlined,
                      route: 0,
                      action: null
                    ),
                    (
                      title: 'Medication History',
                      icon: Icons.medication_outlined,
                      route: 2,
                      action: null
                    ),
                  ]),
                ] else ...[
                  _actionGrid(context, 'Care & Support', [
                    (
                      title: 'Connections',
                      icon: Icons.people_outline,
                      route: 0,
                      action: null
                    ),
                    (
                      title: 'Activity History',
                      icon: Icons.history,
                      route: 1,
                      action: null
                    ),
                  ]),
                ],
                _personalize(context),
                if (onSignOut != null) _signOut(context),
              ],
            ),
          ),
        ),
      );
}

class MediPrimaryNavigation extends StatelessWidget {
  const MediPrimaryNavigation(
      {super.key,
      required this.patient,
      required this.selectedIndex,
      required this.onSelected});
  final bool patient;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: onSelected,
        destinations: patient
            ? const [
                NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home_rounded),
                    label: 'Home'),
                NavigationDestination(
                    icon: Icon(Icons.medication_outlined),
                    selectedIcon: Icon(Icons.medication_rounded),
                    label: 'Medicines'),
                NavigationDestination(
                    icon: Icon(Icons.forum_outlined),
                    selectedIcon: Icon(Icons.forum_rounded),
                    label: 'AI Assistant'),
                NavigationDestination(
                    icon: Icon(Icons.grid_view_outlined),
                    selectedIcon: Icon(Icons.grid_view_rounded),
                    label: 'More'),
              ]
            : const [
                NavigationDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home_rounded),
                    label: 'Home'),
                NavigationDestination(
                    icon: Icon(Icons.people_outline),
                    selectedIcon: Icon(Icons.people),
                    label: 'Connections'),
                NavigationDestination(
                    icon: Icon(Icons.history_outlined),
                    selectedIcon: Icon(Icons.history),
                    label: 'Activity'),
                NavigationDestination(
                    icon: Icon(Icons.grid_view_outlined),
                    selectedIcon: Icon(Icons.grid_view_rounded),
                    label: 'More'),
              ],
      );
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
          error = userError(e);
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
      if (mounted) notice(context, userError(e));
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
              ? "Today's schedule"
              : 'Patient schedule',
          data == null
              ? 'Daily medication overview (IST)'
              : '${data!['date']}  |  India time',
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
              color: Theme.of(context).colorScheme.primary,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Daily check-in',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '$taken / ${list.length} reported taken',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onPrimary,
                    fontSize: 25,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: list.isEmpty ? 0 : taken / list.length,
                  backgroundColor: Theme.of(context)
                      .colorScheme.onPrimary
                      .withValues(alpha: 0.24),
                  color: Theme.of(context).colorScheme.onPrimary,
                ),
                const SizedBox(height: 12),
                Text(
                  '$pending pending   |   $missed reported missed',
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimary),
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
                      CircleAvatar(
                        backgroundColor:
                            Theme.of(context).colorScheme.secondaryContainer,
                        child: Icon(
                          Icons.medication_outlined,
                          color: Theme.of(context).colorScheme.primary,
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
      return e.connectionFailure ||
          const {502, 503, 504}.contains(e.statusCode);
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
      error = saved == null ? userError(e) : null;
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
      if (offline &&
          (token == null ||
              token.isEmpty ||
              OfflineService.forSession(widget.api).getSchedule() == null)) {
        data = null;
        offline = false;
        lastSync = null;
      }
    });

    try {
      final cache = offlineCache;
      if (cache != null && !cache.ready && !cache.syncing) {
        try {
          await cache.restore();
        } on StateError {
          // Keep the schedule readable while secure storage is unavailable.
        }
      }
      if (!mounted || token != widget.api.token) return;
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
    if (busy ||
        cache == null ||
        !cache.ready ||
        cache.syncing ||
        data == null ||
        data!['date'] != cache.today) return false;
    if (cache.pendingForSchedule(dose['scheduleId'].toString()) != null)
      return false;
    if (!offline) return true;
    return cache.getSchedule() != null &&
        (dose['status'] == 'PENDING' || dose['status'] == 'OVERDUE');
  }

  Future<void> syncPendingDose(PendingDose dose) async {
    final cache = offlineCache;
    if (busy ||
        offline ||
        data == null ||
        cache == null ||
        cache.syncing ||
        dose.date != cache.today) return;
    final token = widget.api.token;
    setState(() => busy = true);
    try {
      await cache.syncDose(widget.api, dose);
      if (!mounted || token != widget.api.token) return;
      notice(context, 'Synchronized. Confirmation saved on the server.');
      try {
        await fetchSchedule();
      } catch (e) {
        if (mounted && token == widget.api.token) showLoadFailure(e);
      }
    } catch (e) {
      if (mounted && token == widget.api.token) {
        if (isConnectionFailure(e)) showLoadFailure(e);
        notice(
            context,
            cache.storageError ??
                (e is ApiException && e.statusCode == 409
                    ? 'Conflict detected. Review the existing server confirmation.'
                    : 'Synchronization failed. The encrypted report is retained. ${userError(e)}'));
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
            'This permanently removes the encrypted local record. It does not change '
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
        await cache.removePending(dose);
        if (mounted) notice(context, 'Pending confirmation removed.');
      }
    } catch (e) {
      if (mounted) notice(context, userError(e));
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
            'Encrypted on this device. Review the server schedule before retrying or removing a report.',
          ),
          if (offline || data == null)
            const Text('Reconnect and refresh to sync.'),
          for (final dose in cache.pendingDoses) ...[
            const Divider(),
            Text(dose.medicineName,
                style: const TextStyle(fontWeight: FontWeight.bold)),
            Text(
                '${dose.date}  |  ${dose.status == "TAKEN" ? "Reported taken" : "Reported missed"}'),
            Text(
                'Reported at ${dose.reportedAt.toUtc().add(const Duration(hours: 5, minutes: 30)).toIso8601String().substring(11, 16)} IST'),
            Text(cache.label(dose),
                style: const TextStyle(fontWeight: FontWeight.bold)),
            if (dose.date != cache.today)
              const Text(
                  'Compare with your history. This report will not automatically change past records or stock.'),
            if (dose.state == SyncState.conflict)
              const Text(
                  'The server has a different report. Refresh and review before removing this local copy.'),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.tonal(
                  onPressed: busy ||
                          offline ||
                          data == null ||
                          !cache.ready ||
                          cache.syncing ||
                          dose.date != cache.today ||
                          dose.state == SyncState.conflict
                      ? null
                      : () => syncPendingDose(dose),
                  child: const Text('Sync now'),
                ),
                TextButton(
                  onPressed: busy || !cache.ready || cache.syncing
                      ? null
                      : () => removePendingDose(dose),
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
      setState(() => busy = true);
      try {
        await cache.queueDose(dose['scheduleId'].toString(), status);
        if (mounted && cache.active)
          notice(context,
              'Saved offline. Waiting to synchronize. Refresh and sync when connected.');
      } catch (e) {
        if (mounted) notice(context, userError(e));
      } finally {
        if (mounted) setState(() => busy = false);
      }
      return;
    }
    final token = widget.api.token;
    final reportedAt = DateTime.now().toUtc();
    bool acknowledged = false;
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

      acknowledged = true;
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
        if (!acknowledged &&
            isConnectionFailure(e) &&
            const {'PENDING', 'OVERDUE'}.contains(dose['status'])) {
          try {
            await cache.queueDose(dose['scheduleId'].toString(), status,
                interruptedAt: reportedAt);
          } catch (storageFailure) {
            if (mounted) notice(context, userError(storageFailure));
            return;
          }
          if (!mounted || !cache.active) return;
          showLoadFailure(e);
          notice(context,
              'Saved offline. The server may have received this report. Refresh and review before retrying.');
          return;
        }
        showLoadFailure(e);
        notice(
            context,
            isConnectionFailure(e)
                ? 'Could not confirm the latest record. Refresh after reconnecting before making another change.'
                : userError(e));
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
    final list = data == null ? <Map<String, dynamic>>[] : rows(data!['doses']);

    final taken = list.where((d) => d['status'] == 'TAKEN').length;

    final missed = list.where((d) => d['status'] == 'MISSED').length;

    final overdue = list.where((d) => d['status'] == 'OVERDUE').length;

    final pending = list.length - taken - missed - overdue;

    return RefreshIndicator(
      onRefresh: load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        children: [
          heading(
            widget.patientId == null ? "Today's schedule" : 'Patient schedule',
            data == null
                ? 'Daily medication overview (IST)'
                : '${data!['date']}  |  India time',
          ),
          if (offline)
            panel(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Offline mode  |  Saved schedule',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text('Last synced: ${lastSync ?? "Unknown"}'),
                  const Text(
                    'This schedule may be out of date. Save a report offline, then refresh and sync when connected.',
                  ),
                  TextButton.icon(
                    onPressed: busy ? null : load,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Reconnect and refresh'),
                  ),
                ],
              ),
            ),
          if (cache?.storageError != null) panel(Text(cache!.storageError!)),
          if (cache != null && cache.hasPending)
            pendingConfirmationPanel(cache),
          if (busy) const LinearProgressIndicator(),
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
                color: Theme.of(context).colorScheme.primary,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Daily check-in',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '$taken / ${list.length} reported taken',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimary,
                      fontSize: 25,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: list.isEmpty ? 0 : taken / list.length,
                    backgroundColor: Theme.of(context)
                        .colorScheme
                        .onPrimary
                        .withValues(alpha: 0.24),
                    color: Theme.of(context).colorScheme.onPrimary,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '$pending pending  |  $overdue overdue',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimary,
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
                        CircleAvatar(
                          backgroundColor:
                              Theme.of(context).colorScheme.secondaryContainer,
                          child: Icon(
                            Icons.medication_outlined,
                            color: Theme.of(context).colorScheme.primary,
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

                    if ((dose['instructions'] ?? '').toString().isNotEmpty)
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
                      if (cache?.pendingForSchedule(
                              dose['scheduleId'].toString()) !=
                          null)
                        const Text(
                          'Confirmation pending sync',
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
                            child: Text(offline
                                ? 'Save taken offline'
                                : 'Report taken'),
                          ),
                          OutlinedButton(
                            onPressed: !canReport(dose)
                                ? null
                                : () => record(
                                      dose,
                                      'MISSED',
                                    ),
                            child: Text(offline
                                ? 'Save missed offline'
                                : 'Report missed'),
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
    value == true ||
    value == 1 ||
    value == '1' ||
    value?.toString().toLowerCase() == 'true';

String _reviewName(dynamic name) => (name?.toString() ?? '')
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'\s+'), ' ');

String? _reviewTime(dynamic value) {
  final source = value?.toString().trim() ?? '';
  final match =
      RegExp(r'^(\d{1,2}):(\d{2})(?::\d{2}(?:\.\d+)?)?$').firstMatch(source);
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
  String get desc => '$name - $dose at $time IST';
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
      throw const FormatException(
          'Unable to review an invalid saved schedule.');
    }
    final key = '${row['scheduleId'] ?? medicationId}:$time';
    if (!seen.add(key)) continue;
    result.add(_ReminderEntry(
      medicationId,
      name,
      row['doseLabel']?.toString() ?? 'Dose not recorded',
      time,
    ));
  }
  result.sort((a, b) =>
      a.time != b.time ? a.time.compareTo(b.time) : a.name.compareTo(b.name));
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
  final sameTime = saved
      .where((e) =>
          e.normalizedName != normalized && proposedTimes.contains(e.time))
      .toList();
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
                Text(
                    overlappingName
                        ? 'Possible duplicate reminder'
                        : 'Medicine name already exists',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, color: Color(0xFFB45309))),
                const SizedBox(height: 5),
                const Text(
                    'Check that this is not an accidental duplicate entry.'),
                for (final entry in sameName.take(10)) Text(entry.desc),
                if (sameName.length > 10)
                  Text('and ${sameName.length - 10} more matching reminders.'),
                const SizedBox(height: 12),
              ],
              if (sameTime.isNotEmpty) ...[
                const Text('Shared reminder times',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 5),
                for (final entry in sameTime.take(10)) Text(entry.desc),
                if (sameTime.length > 10)
                  Text(
                      'and ${sameTime.length - 10} more shared-time reminders.'),
                const SizedBox(height: 12),
              ],
              const Text(_reviewDisclaimer),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Review my entry')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Save anyway')),
          ],
        ),
      ) ??
      false;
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
    final nameGroups = byName.values
        .where(
          (group) =>
              group.map((entry) => entry.medicationId).toSet().length > 1,
        )
        .toList();
    final timeGroups = byTime.values
        .where(
          (group) =>
              group.map((entry) => entry.medicationId).toSet().length > 1,
        )
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Schedule review')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          heading('Check your reminders',
              'Review active medication schedules saved in MediAI.'),
          panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${entries.length} active reminder(s)',
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                    color: Theme.of(context).colorScheme.onSurface)),
            const SizedBox(height: 8),
            Text('${nameGroups.length} repeated medicine name group(s)'),
            Text('${timeGroups.length} shared reminder time(s)'),
            if (nameGroups.isEmpty && timeGroups.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text(
                    'No matching names or shared times found in these records.'),
              ),
          ])),
          if (nameGroups.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('Possible duplicate entries',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.onSurface)),
            ),
          for (final group in nameGroups)
            panel(
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(group.first.name,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, color: Color(0xFFB45309))),
              const SizedBox(height: 6),
              for (final e in group) Text(e.desc),
            ])),
          if (timeGroups.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('Shared reminder times',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.onSurface)),
            ),
          for (final group in timeGroups)
            panel(
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${group.first.time} IST',
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.primary)),
              const SizedBox(height: 6),
              for (final e in group) Text('${e.name} - ${e.dose}'),
            ])),
          const SizedBox(height: 10),
          Text(_reviewDisclaimer,
              style: TextStyle(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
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

      setState(() {
        items = result;
        // Medicine controls remain usable while Android reminder
        // reconciliation completes; its own warning reports failures.
        busy = false;
      });

      try {
        final message = await NotificationService.instance.syncSchedules(
          result,
          askPermission: askPermission,
        );

        if (mounted && askPermission && message.isNotEmpty) {
          notice(context, message);
        }
      } catch (e) {
        if (mounted) {
          notice(
            context,
            NotificationService.instance.warning.value ??
                'Reminder scheduling failed: ${userError(e)}',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        NotificationService.instance.reportUnavailable();
        setState(() => error = userError(e));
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
        title: const Text('Remove from active medicines?'),
        content: const Text(
          'Future reminders will stop. Past dose records and reports will be kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Remove medicine'),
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
      if (mounted) notice(context, userError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit(List<Map<String, dynamic>> rows) async {
    final first = rows.first;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => MedicineForm(
          api: widget.api,
          medicationId: first['id'].toString(),
          existing: {
            ...first,
            'times': rows.map((row) => row['time']).toList(),
          },
        ),
      ),
    );
    if (saved == true && mounted) await load();
  }

  @override
  Widget build(BuildContext context) {
    final grouped = <String, List<Map<String, dynamic>>>{};

    for (final item in items) {
      grouped.putIfAbsent(item['id'].toString(), () => []).add(item);
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        heading(
          'Medicines',
          'Save the schedule from an existing prescription.',
        ),
        ValueListenableBuilder<String?>(
          valueListenable: NotificationService.instance.warning,
          builder: (context, warning, _) => MediCard(
            child: Row(children: [
              Icon(
                warning == null
                    ? Icons.notifications_active_outlined
                    : Icons.notifications_off_outlined,
                color: warning == null
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.error,
              ),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(
                busy
                    ? 'Checking reminder setup...'
                    : warning ??
                        'Reminder setup is synced. Tap the bell to check again.',
              )),
            ]),
          ),
        ),
        FilledButton.icon(
          onPressed: busy ? null : add,
          icon: const Icon(Icons.add),
          label: const Text('Add medication'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: busy || error != null
              ? null
              : () {
                  try {
                    final entries = _reviewEntries(items);
                    Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => _ScheduleReviewPage(entries: entries),
                    ));
                  } catch (e) {
                    notice(
                        context, 'Could not review schedules: ${userError(e)}');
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
                if (entry.value.first['active'] != true) const Text('Archived'),
                if (entry.value.first['active'] == true) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        key: ValueKey('editMedicine-${entry.key}'),
                        onPressed: busy ? null : () => edit(entry.value),
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Edit medicine'),
                      ),
                      TextButton.icon(
                        key: ValueKey('removeMedicine-${entry.key}'),
                        onPressed: busy ? null : () => archive(entry.key),
                        icon: const Icon(Icons.remove_circle_outline),
                        label: const Text('Remove from active medicines'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

// ==================== ADD MEDICATION FORM ====================

Map<String, dynamic> medicinePayload({
  required String medicineName,
  required String strength,
  required String amount,
  required String unit,
  required String instructions,
  required Iterable<TimeOfDay> times,
}) =>
    {
      // The existing backend has no strength column. Keep old records and API
      // shape intact by including strength in the existing display name.
      'name': '${medicineName.trim()} (${strength.trim()})',
      'doseLabel': '${amount.trim()} ${unit.trim()}',
      'instructions': instructions.trim(),
      'times': times
          .map((time) =>
              '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}:00')
          .toList(),
    };

class MedicineForm extends StatefulWidget {
  final Api api;
  final String? medicationId;
  final Map<String, dynamic>? existing;
  final String? initialName;

  const MedicineForm({
    super.key,
    required this.api,
    this.medicationId,
    this.existing,
    this.initialName,
  });

  @override
  State<MedicineForm> createState() => _MedicineFormState();
}

class _MedicineFormState extends State<MedicineForm> {
  static const _customSchedule = 0;
  final form = GlobalKey<FormState>();

  final name = TextEditingController();
  final strength = TextEditingController();
  final amount = TextEditingController();
  final otherUnit = TextEditingController();
  final instructions = TextEditingController();

  final reminderTimes = <TimeOfDay?>[];
  int? frequency;
  String? unit;

  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    final saved = widget.existing;
    if (saved == null) {
      name.text = widget.initialName ?? '';
      return;
    }
    final savedName = saved['name']?.toString() ?? '';
    final splitName = RegExp(
      r'^(.*) \((\d+(?:\.\d+)?\s*(?:mg|mcg|g|mL|ml|IU|units?|%)(?:\s*/\s*\d+(?:\.\d+)?\s*(?:mg|mcg|g|mL|ml|IU|units?|%))?)\)$',
      caseSensitive: false,
    ).firstMatch(savedName);
    name.text = splitName?.group(1)?.trim() ?? savedName;
    strength.text = splitName?.group(2)?.trim() ?? '';

    final doseLabel = saved['doseLabel']?.toString().trim() ?? '';
    final amountAndUnit = RegExp(
      r'^(\d+(?:\.\d+)?)\s+(tablet|capsule|mL|ml|drops)$',
      caseSensitive: false,
    ).firstMatch(doseLabel);
    if (amountAndUnit != null) {
      amount.text = amountAndUnit.group(1)!;
      final savedUnit = amountAndUnit.group(2)!;
      unit = savedUnit.toLowerCase() == 'ml' ? 'mL' : savedUnit.toLowerCase();
    }
    instructions.text = saved['instructions']?.toString() ?? '';
    final savedTimes = (saved['times'] as List? ?? const [])
        .map((value) => value?.toString() ?? '');
    for (final time in savedTimes) {
      final match = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(time);
      if (match == null) continue;
      final hour = int.tryParse(match.group(1)!);
      final minute = int.tryParse(match.group(2)!);
      if (hour != null && minute != null && hour < 24 && minute < 60) {
        reminderTimes.add(TimeOfDay(hour: hour, minute: minute));
      }
    }
    if (reminderTimes.isNotEmpty) {
      frequency =
          reminderTimes.length <= 3 ? reminderTimes.length : _customSchedule;
    }
  }

  @override
  void dispose() {
    name.dispose();
    strength.dispose();
    amount.dispose();
    otherUnit.dispose();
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
    if (selected.length > 80) {
      setState(() => error = 'Medicine name is too long. Enter it manually.');
      return;
    }

    // Do not transfer an old medicine's dose or times to a new medicine.
    if (name.text.isNotEmpty ||
        strength.text.isNotEmpty ||
        amount.text.isNotEmpty ||
        instructions.text.isNotEmpty ||
        reminderTimes.isNotEmpty) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Use scanned medicine?'),
          content: const Text(
            'This replaces the current medicine name and clears its strength, amount, frequency, instructions and reminder times. Enter the prescribed details for the scanned medicine.',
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
      strength.clear();
      amount.clear();
      otherUnit.clear();
      unit = null;
      frequency = null;
      instructions.clear();
      reminderTimes.clear();
      error = null;
    });
  }

  void setFrequency(int? next) {
    if (next == frequency) return;
    setState(() {
      frequency = next;
      error = null;
      final old = List<TimeOfDay?>.of(reminderTimes);
      reminderTimes.clear();
      if (next != null && next != _customSchedule) {
        for (var index = 0; index < next; index++) {
          reminderTimes.add(index < old.length ? old[index] : null);
        }
      }
    });
  }

  Future<void> pick(int index) async {
    final time = await showTimePicker(
      context: context,
      initialTime: reminderTimes[index] ?? TimeOfDay.now(),
    );

    if (time != null && mounted && !busy) {
      if (reminderTimes
          .asMap()
          .entries
          .any((entry) => entry.key != index && entry.value == time)) {
        setState(() => error = 'That reminder time is already selected.');
        return;
      }
      setState(() {
        error = null;
        reminderTimes[index] = time;
      });
    }
  }

  String selectedUnit() => unit == 'Other' ? otherUnit.text.trim() : unit ?? '';

  Future<bool> confirmDetails(Map<String, dynamic> payload) async {
    final scheduled = reminderTimes.whereType<TimeOfDay>().toList()
      ..sort(
          (a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute));
    final frequencyText = frequency == _customSchedule
        ? 'Custom daily schedule'
        : switch (frequency) {
            1 => 'Once a day',
            2 => 'Twice a day',
            3 => 'Three times a day',
            _ => 'Not selected',
          };
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Check medicine details'),
            scrollable: true,
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Medicine: ${payload['name']}'),
                Text('Amount: ${payload['doseLabel']}'),
                Text('How often: $frequencyText'),
                const SizedBox(height: 8),
                const Text('Reminder times'),
                for (final time in scheduled) Text(clock(time)),
                if (instructions.text.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Special instructions: ${instructions.text.trim()}'),
                ],
                const SizedBox(height: 12),
                const Text(
                  'Confirm these details match the directions from your doctor or pharmacist. MediAI does not choose doses or times.',
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Review details'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Confirm and save medicine'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;

    final selectedTimes = reminderTimes.whereType<TimeOfDay>().toList();
    if (selectedTimes.length != reminderTimes.length || selectedTimes.isEmpty) {
      setState(() => error = 'Choose a reminder time for every time shown.');
      return;
    }
    if (frequency == _customSchedule && selectedTimes.length > 8) {
      setState(() => error = 'Choose no more than 8 reminder times.');
      return;
    }

    final payload = medicinePayload(
      medicineName: name.text,
      strength: strength.text,
      amount: amount.text,
      unit: selectedUnit(),
      instructions: instructions.text,
      times: selectedTimes,
    );
    if (payload['name'].toString().length > 120) {
      setState(() =>
          error = 'Medicine name and strength must fit within 120 characters.');
      return;
    }

    setState(() {
      busy = true;
      error = null;
    });

    try {
      final confirmed = await confirmDetails(payload);
      if (!mounted || !confirmed) return;
      // Check current patient-owned records before writing. If the check
      // fails, show an error rather than silently bypassing the review.
      final existing = _reviewEntries(rows(
        await widget.api.request('GET', '/medications'),
      ));
      if (!mounted) return;
      final approved = await _confirmScheduleReview(
        context,
        existing
            .where((entry) => entry.medicationId != widget.medicationId)
            .toList(),
        payload['name'] as String,
        selectedTimes.map(clock).toSet(),
      );
      if (!mounted || !approved) return;
      if (widget.medicationId == null) {
        await widget.api.request('POST', '/medications', payload);
      } else {
        await widget.api.request(
          'PUT',
          '/medications/${widget.medicationId}',
          payload,
        );
      }

      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => error = userError(e));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(
              widget.medicationId == null ? 'Add medication' : 'Edit medicine'),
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
                'A scan fills the name only. Check and enter every prescribed detail yourself.',
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const ValueKey('medicineNameField'),
                controller: name,
                enabled: !busy,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: 'Medicine name',
                  hintText: 'For example, the name on your prescription',
                ),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Enter the medicine name from your prescription.'
                    : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                key: const ValueKey('medicineStrengthField'),
                controller: strength,
                enabled: !busy,
                maxLength: 36,
                decoration: InputDecoration(
                  labelText: 'Medicine strength',
                  hintText: 'For example, 500 mg',
                  helperText: widget.existing != null && strength.text.isEmpty
                      ? 'Strength was not saved separately. Copy it from the package or prescription.'
                      : 'Copy the strength shown on the package or prescription.',
                ),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Enter the strength shown on the package or prescription.'
                    : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                key: const ValueKey('medicineAmountField'),
                controller: amount,
                enabled: !busy,
                maxLength: 20,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'How much did your doctor tell you to take?',
                  hintText: 'Enter the amount from your directions',
                  helperText: widget.existing != null && amount.text.isEmpty
                      ? 'Saved dose: ${widget.existing!['doseLabel']}. Copy the amount and unit from your directions.'
                      : null,
                ),
                validator: (value) {
                  final parsed = double.tryParse((value ?? '').trim());
                  if (parsed == null || !parsed.isFinite || parsed <= 0) {
                    return 'Enter the amount from your prescription directions.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                key: const ValueKey('medicineUnitField'),
                initialValue: unit,
                decoration: const InputDecoration(labelText: 'Unit'),
                items: const [
                  DropdownMenuItem(value: 'tablet', child: Text('Tablet')),
                  DropdownMenuItem(value: 'capsule', child: Text('Capsule')),
                  DropdownMenuItem(value: 'mL', child: Text('mL')),
                  DropdownMenuItem(value: 'drops', child: Text('Drops')),
                  DropdownMenuItem(value: 'Other', child: Text('Other')),
                ],
                onChanged:
                    busy ? null : (value) => setState(() => unit = value),
                validator: (value) => value == null ? 'Choose a unit.' : null,
              ),
              if (unit == 'Other') ...[
                const SizedBox(height: 10),
                TextFormField(
                  controller: otherUnit,
                  enabled: !busy,
                  maxLength: 30,
                  decoration: const InputDecoration(
                    labelText: 'Write the unit from your directions',
                    hintText: 'For example, inhalation',
                  ),
                  validator: (value) =>
                      unit == 'Other' && (value == null || value.trim().isEmpty)
                          ? 'Enter the unit from your directions.'
                          : null,
                ),
              ],
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                key: const ValueKey('medicineFrequency'),
                initialValue: frequency,
                decoration: const InputDecoration(
                  labelText: 'How many times a day?',
                  helperText:
                      'Choose the frequency written in your directions.',
                ),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('Once a day')),
                  DropdownMenuItem(value: 2, child: Text('Twice a day')),
                  DropdownMenuItem(value: 3, child: Text('Three times a day')),
                  DropdownMenuItem(
                      value: _MedicineFormState._customSchedule,
                      child: Text('Custom daily schedule')),
                ],
                onChanged: busy ? null : setFrequency,
                validator: (value) => value == null
                    ? 'Choose the frequency from your directions.'
                    : null,
              ),
              if (frequency != null) ...[
                const SizedBox(height: 14),
                const Text(
                  'When should we remind you?',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                const Text(
                    'Choose each time from your prescription directions.'),
                for (var index = 0; index < reminderTimes.length; index++)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        Expanded(child: Text('Reminder time ${index + 1}')),
                        OutlinedButton(
                          key: ValueKey('reminderTime$index'),
                          onPressed: busy ? null : () => pick(index),
                          child: Text(reminderTimes[index] == null
                              ? 'Choose time'
                              : clock(reminderTimes[index]!)),
                        ),
                        if (frequency == _customSchedule)
                          IconButton(
                            tooltip: 'Remove reminder time ${index + 1}',
                            onPressed: busy
                                ? null
                                : () => setState(
                                    () => reminderTimes.removeAt(index)),
                            icon: const Icon(Icons.remove_circle_outline),
                          ),
                      ],
                    ),
                  ),
                if (frequency == _customSchedule)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: busy || reminderTimes.length >= 8
                          ? null
                          : () => setState(() => reminderTimes.add(null)),
                      icon: const Icon(Icons.add),
                      label: const Text('Add reminder time'),
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: instructions,
                enabled: !busy,
                maxLength: 500,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Special instructions (optional)',
                  hintText:
                      'For example, directions copied from your prescription',
                ),
              ),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                  ),
                ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: busy ? null : save,
                child: Text(
                  busy
                      ? 'Saving medicine...'
                      : widget.medicationId == null
                          ? 'Save medicine'
                          : 'Save medicine changes',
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
  State<ConnectionsPage> createState() => _ConnectionsPageState();
}

class _ConnectionsPageState extends State<ConnectionsPage> {
  final code = TextEditingController();

  List<Map<String, dynamic>> connections = [];

  String? invite;
  Timer? inviteExpiry;
  String? error;

  bool busy = false;

  @override
  void initState() {
    super.initState();

    load();
  }

  @override
  void dispose() {
    inviteExpiry?.cancel();
    code.dispose();
    super.dispose();
  }

  // ================= FETCH AUTHORIZED CONNECTIONS =================

  Future<void> fetchData() async {
    final result = rows(
      await widget.api.request(
        'GET',
        '/caregiver/connections',
      ),
    );

    if (!mounted) return;

    setState(() {
      connections = result;
    });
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
          error = userError(e);
          connections = [];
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
          await _clearInviteClipboard();
          if (!mounted) return;
          inviteExpiry?.cancel();
          final expires = DateTime.parse(result['expiresAt'] as String);
          setState(() => invite = result['code'] as String);
          inviteExpiry = Timer(expires.difference(DateTime.now()), () {
            if (mounted) setState(() => invite = null);
            unawaited(_clearInviteClipboard());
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
        setState(() => error = userError(e));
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

    final color = missed ? const Color(0xFFB91C1C) : const Color(0xFFB45309);

    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.10),
                child: Icon(
                  Icons.warning_amber_rounded,
                  color: color,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  missed ? 'Reported missed' : 'Overdue confirmation',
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
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 20,
              color: Theme.of(context).colorScheme.onSurface,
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
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            heading(
              widget.patient ? 'Caregiver access' : 'Connections',
              widget.patient
                  ? 'Choose who can view your daily schedule.'
                  : 'Connect to patients who invited you.',
            ),
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              panel(
                Column(
                  children: [
                    Text(error!),
                    TextButton(
                        onPressed: busy ? null : load,
                        child: const Text('Retry')),
                  ],
                ),
              ),
            if (widget.patient)
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Allow a trusted caregiver to view today’s medication schedule, unconfirmed doses, reported missed doses from the last seven days, and low medicine supply alerts. The invitation code expires after 15 minutes and can be used once.',
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: busy ? null : () => action('invite'),
                      icon: const Icon(Icons.person_add_alt),
                      label: const Text('Create invitation'),
                    ),
                    if (invite != null) ...[
                      const SizedBox(height: 10),
                      SelectableText(invite!,
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      TextButton.icon(
                        onPressed: () async {
                          try {
                            await _inviteClipboard.invokeMethod<void>(
                                'copy', invite!);
                            if (context.mounted) {
                              notice(context,
                                  'Copied. Share privately. MediAI will try to clear the code after one minute.');
                            }
                          } catch (_) {
                            if (context.mounted) {
                              notice(context,
                                  'Could not copy. Share the displayed code privately.');
                            }
                          }
                        },
                        icon: const Icon(Icons.copy),
                        label: const Text('Copy code'),
                      ),
                    ],
                  ],
                ),
              ),
            if (!widget.patient)
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Connect a patient',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 10),
                    TextField(
                      controller: code,
                      textCapitalization: TextCapitalization.none,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'Patient invitation code',
                        prefixIcon: Icon(Icons.key_outlined),
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: busy ? null : () => action('claim'),
                      child: const Text('Connect'),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Text(
              widget.patient ? 'Authorized caregivers' : 'Connected patients',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            if (connections.isEmpty && !busy && error == null)
              panel(Text(widget.patient
                  ? 'No authorized caregivers yet.'
                  : 'No connected patients yet.')),
            for (final item in connections)
              panel(
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor:
                        Theme.of(context).colorScheme.secondaryContainer,
                    child: Icon(Icons.person_outline,
                        color: Theme.of(context).colorScheme.primary),
                  ),
                  title: Text(item['name'].toString()),
                  trailing: widget.patient
                      ? TextButton(
                          onPressed: busy
                              ? null
                              : () => action('revoke', item['id'].toString()),
                          child: const Text('Revoke'),
                        )
                      : const Icon(Icons.chevron_right),
                  onTap: widget.patient
                      ? null
                      : () => openPatient(
                          item['id'].toString(), item['name'].toString()),
                ),
              ),
          ],
        ),
      );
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
          error = userError(e);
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
      final total = number(day['taken']) + number(day['missed']);

      if (total > maximum) {
        maximum = total;
      }
    }

    return panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Daily confirmation history',
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.onSurface,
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
                          final takenWidth = constraints.maxWidth *
                              number(day['taken']) /
                              maximum;

                          final missedWidth = constraints.maxWidth *
                              number(day['missed']) /
                              maximum;

                          return Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFFE9EFF0),
                              borderRadius: BorderRadius.circular(5),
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
                backgroundColor: color.withValues(alpha: 0.10),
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

    final percentage = data?['reportedTakenPercentage'];

    final records =
        data == null ? <Map<String, dynamic>>[] : rows(data!['records']);

    final summary =
        data == null ? <Map<String, dynamic>>[] : rows(data!['dailySummary']);

    return RefreshIndicator(
      onRefresh: () => load(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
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

          if (busy) const LinearProgressIndicator(),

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
                    onPressed: busy ? null : () => load(),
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
                color: Theme.of(context).colorScheme.primary,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Reported taken percentage',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimary,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    percentage == null
                        ? 'No records'
                        : '${(percentage as num).toStringAsFixed(1)}%',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimary,
                      fontSize: 34,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (percentage != null)
                    LinearProgressIndicator(
                      value: (percentage as num).toDouble() / 100,
                      backgroundColor: Theme.of(context)
                          .colorScheme
                          .onPrimary
                          .withValues(alpha: 0.24),
                      color: Theme.of(context).colorScheme.onPrimary,
                    ),
                  const SizedBox(height: 12),
                  Text(
                    '$taken taken out of '
                    '${taken + missed} '
                    'recorded confirmations',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onPrimary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            dailyChart(summary),
            const SizedBox(height: 8),
            Text(
              'Medication records',
              style: TextStyle(
                fontSize: 21,
                color: Theme.of(context).colorScheme.onSurface,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 14),
            if (records.isEmpty)
              panel(
                Column(
                  children: [
                    Icon(
                      Icons.history,
                      size: 38,
                      color: Theme.of(context).colorScheme.primary,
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
            for (final record in records) historyCard(record),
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
