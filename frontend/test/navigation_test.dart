import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediai/api.dart';
import 'package:mediai/main.dart';
import 'package:mediai/ui_components.dart';

class DashboardApi extends Fake implements Api {
  DashboardApi(this.records);
  final Map<String, dynamic> records;
  @override
  Future<dynamic> request(String method, String path, [Object? body]) async {
    if (!records.containsKey(path)) throw const ApiException('Offline');
    return records[path];
  }
}

void main() {
  testWidgets('patient navigation stays grouped into four destinations',
      (tester) async {
    var selected = -1;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      bottomNavigationBar: MediPrimaryNavigation(
        patient: true,
        selectedIndex: 0,
        onSelected: (value) => selected = value,
      ),
    )));

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Medicines'), findsOneWidget);
    expect(find.text('AI Assistant'), findsOneWidget);
    expect(find.text('More'), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    await tester.tap(find.text('Medicines'));
    expect(selected, 1);
    await tester.tap(find.text('AI Assistant'));
    expect(selected, 2);
    await tester.tap(find.text('Home'));
    expect(selected, 0);
    await tester.tap(find.text('More'));
    expect(selected, 3);
  });

  testWidgets('More keeps every patient service reachable', (tester) async {
    final destinations = <int>[];
    var scannerOpened = false;
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.5)),
        child: child!,
      ),
      home: MorePage(
        patient: true,
        patientName: 'Samira Patient',
        onOpen: destinations.add,
        onScanMedicine: () => scannerOpened = true,
        onNotifications: () {},
        onDisplaySettings: () {},
        onRefresh: () {},
        onSignOut: () {},
      ),
    ));

    for (final service in [
      ("Today's schedule", 0),
      ('Medication History', 2),
      ('Medicine Inventory', 6),
      ('Health Monitoring', 5),
      ('Symptom Tracker', 12),
      ('Health Reports', 9),
      ('Lifestyle Information', 4),
      ('Caregiver Connections', 3),
      ('Appointments', 10),
      ('Medical Documents', 11),
      ('Activity History', 13),
    ]) {
      final finder = find.byKey(ValueKey('moreAction_${service.$1}'));
      expect(finder, findsOneWidget,
          reason: 'Missing service route: ${service.$1}');
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      expect(destinations.last, service.$2,
          reason: 'Incorrect route for ${service.$1}');
    }
    final profile = find.byKey(const ValueKey('moreProfileHeader'));
    await tester.ensureVisible(profile);
    await tester.tap(profile);
    expect(destinations.last, 4);
    final emergency = find.byKey(const ValueKey('moreEmergencyAccess'));
    await tester.ensureVisible(emergency);
    await tester.tap(find.text('Open'));
    expect(destinations.last, 8);
    final scanner = find.byKey(const ValueKey('moreAction_Medicine Scanner'));
    await tester.ensureVisible(scanner);
    await tester.tap(scanner);
    expect(scannerOpened, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'More action cards stay equal and readable on narrow large-text screens',
      (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.light(),
      darkTheme: ThemeData.dark(),
      themeMode: ThemeMode.dark,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.8)),
        child: child!,
      ),
      home: Scaffold(
        body: MorePage(
          patient: true,
          patientName: 'Samira Patient with a longer name',
          onOpen: (_) {},
          onScanMedicine: () {},
          onNotifications: () {},
          onDisplaySettings: () {},
          onRefresh: () {},
          onSignOut: () {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final first = tester
        .getSize(find.byKey(const ValueKey('moreAction_Health Monitoring')));
    final second = tester
        .getSize(find.byKey(const ValueKey('moreAction_Symptom Tracker')));
    expect(first.width, closeTo(second.width, .01));
    expect(first.height, closeTo(second.height, .01));
    expect(find.text('More'), findsOneWidget);
    expect(find.text('Choose a health or account service'), findsNothing);
    expect(tester.takeException(), isNull);
    expect(Theme.of(tester.element(find.text('More'))).brightness,
        Brightness.dark);
  });
  testWidgets('shared surfaces respect dark theme and larger text',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.light(),
      darkTheme: ThemeData.dark(),
      themeMode: ThemeMode.dark,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.7)),
        child: child!,
      ),
      home: Scaffold(
          body: ListView(children: const [
        MediSectionHeading(
            title: 'Health summary', subtitle: 'Large readable text'),
        MediCard(child: MediStatusPill(label: 'Waiting to sync')),
      ])),
    ));
    expect(find.text('Health summary'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(Theme.of(tester.element(find.text('Health summary'))).brightness,
        Brightness.dark);
  });

  testWidgets('dashboard presents saved data in the compact home order',
      (tester) async {
    final destinations = <int>[];
    final api = DashboardApi({
      '/today': {
        'date': '2026-12-29',
        'doses': [
          {'name': 'Metformin', 'time': '08:00', 'status': 'PENDING'},
          {'name': 'Vitamin D', 'time': '10:00', 'status': 'TAKEN'},
        ],
      },
      '/inventory': [
        {
          'name': 'Metformin',
          'stockQuantity': 3,
          'stockUnit': 'TABLET',
          'lowStock': true
        },
      ],
      '/appointments': [
        {
          'doctorName': 'Dr Test',
          'appointmentAt': '2099-04-05T10:00',
          'status': 'SCHEDULED'
        },
      ],
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PatientDashboard(
          api: api,
          name: 'Test Patient',
          simple: false,
          pendingCount: 2,
          onOpen: destinations.add,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('Good '), findsOneWidget);
    expect(find.text('Test Patient'), findsOneWidget);
    expect(find.textContaining('waiting to sync'), findsOneWidget);
    expect(find.textContaining('Low medicine stock'), findsOneWidget);
    expect(find.textContaining('Dr Test'), findsOneWidget);
    expect(find.textContaining('08:00'), findsOneWidget);
    expect(find.text('1 of 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('homeEmergencyAccess')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('homeEmergencyAccess')));
    expect(destinations.last, 8);
    for (final label in [
      'Record health',
      'Symptom tracker',
      'Scan medicine',
      'Appointments',
      'Ask AI Assistant'
    ]) {
      final action = find.text(label);
      await tester.scrollUntilVisible(
        action,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(action, findsOneWidget);
    }

    Size? firstActionSize;
    for (final label in [
      'Record health',
      'Symptom tracker',
      'Scan medicine',
      'Appointments',
    ]) {
      final action = find.text(label);
      await tester.ensureVisible(action);
      final card = find.ancestor(of: action, matching: find.byType(Card)).first;
      final size = tester.getSize(card);
      firstActionSize ??= size;
      expect(size.width, closeTo(firstActionSize.width, 0.01));
      expect(size.height, closeTo(firstActionSize.height, 0.01));
    }

    await tester.ensureVisible(find.textContaining('08:00'));
    await tester.tap(find.textContaining('08:00'));
    expect(destinations.last, 0);
  });

  testWidgets('dashboard reports unavailable data without inventing counts',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PatientDashboard(
          api: DashboardApi({}),
          name: 'Test Patient',
          simple: true,
          pendingCount: 0,
          onOpen: (_) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('summary could not load'), findsOneWidget);
    expect(find.text('0% reported'), findsNothing);
  });

  testWidgets('home quick actions open existing patient destinations',
      (tester) async {
    final destinations = <int>[];
    final api = DashboardApi({
      '/today': {'doses': []},
      '/inventory': [],
      '/appointments': [],
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PatientDashboard(
          api: api,
          name: 'Test Patient',
          simple: false,
          pendingCount: 0,
          onOpen: destinations.add,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    for (final target in [
      ('Record health', 5),
      ('Symptom tracker', 12),
      ('Appointments', 10),
      ('Ask AI Assistant', 7),
    ]) {
      await tester.ensureVisible(find.text(target.$1));
      await tester.tap(find.text(target.$1));
      expect(destinations.last, target.$2);
    }

    await tester.ensureVisible(find.text('Scan medicine'));
    await tester.tap(find.text('Scan medicine'));
    await tester.pumpAndSettle();
    expect(find.text('Medicine & Prescription Scanner'), findsOneWidget);
  });

  testWidgets('patient home remains readable at narrow width and larger text',
      (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.5)),
        child: child!,
      ),
      home: Scaffold(
        body: PatientDashboard(
          api: DashboardApi({
            '/today': {'doses': []},
            '/inventory': [],
            '/appointments': [],
          }),
          name: 'Test Patient with a longer display name',
          simple: false,
          pendingCount: 0,
          onOpen: (_) {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Ask AI Assistant'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('caregiver More keeps connection and activity routes',
      (tester) async {
    final destinations = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: MorePage(patient: false, onOpen: destinations.add),
    ));
    await tester.tap(find.text('Connections'));
    expect(destinations.last, 0);
    await tester.tap(find.text('Activity History'));
    expect(destinations.last, 1);
  });

  testWidgets(
      'More keeps notification, accessibility, refresh and logout actions',
      (tester) async {
    final actions = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: MorePage(
        patient: true,
        onOpen: (_) {},
        onNotifications: () => actions.add('notifications'),
        onDisplaySettings: () => actions.add('accessibility'),
        onRefresh: () => actions.add('refresh'),
        onSignOut: () => actions.add('logout'),
      ),
    ));

    for (final entry in [
      ('moreAction_Notifications & reminders', 'notifications'),
      ('moreAction_Accessibility', 'accessibility'),
      ('moreAction_Refresh data', 'refresh'),
      ('moreSignOut', 'logout'),
    ]) {
      final action = find.byKey(ValueKey(entry.$1));
      await tester.ensureVisible(action);
      await tester.tap(action);
      expect(actions.last, entry.$2);
    }
    expect(tester.takeException(), isNull);
  });
}
