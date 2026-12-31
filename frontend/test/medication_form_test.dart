import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediai/api.dart';
import 'package:mediai/main.dart';
import 'package:mediai/medi_theme.dart';

class _NoopApi extends Fake implements Api {
  @override
  Future<dynamic> request(String method, String path, [Object? body]) async {
    throw StateError('The form must validate before making a request.');
  }
}

class _RecordingApi extends Fake implements Api {
  final posted = <String, dynamic>{};
  final updatedPaths = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Object? body]) async {
    if (method == 'GET' && path == '/medications') return <dynamic>[];
    if (method == 'POST' && path == '/medications') {
      posted.addAll(Map<String, dynamic>.from(body! as Map));
      return {'id': 'synthetic-medication'};
    }
    if (method == 'PUT' && path.startsWith('/medications/')) {
      updatedPaths.add(path);
      posted.addAll(Map<String, dynamic>.from(body! as Map));
      return {'id': path.split('/').last, 'effectiveFrom': '2026-01-16'};
    }
    throw StateError('Unexpected request in form test.');
  }
}

class _MedicineListApi extends Fake implements Api {
  final rows = <Map<String, dynamic>>[
    {
      'id': 'synthetic-medication',
      'name': 'Example medicine (500 mg)',
      'doseLabel': '1 tablet',
      'instructions': 'Follow label directions.',
      'active': true,
      'scheduleId': 'synthetic-schedule-a',
      'time': '08:30',
      'effectiveFrom': '2026-01-01',
    },
    {
      'id': 'synthetic-medication',
      'name': 'Example medicine (500 mg)',
      'doseLabel': '1 tablet',
      'instructions': 'Follow label directions.',
      'active': true,
      'scheduleId': 'synthetic-schedule-b',
      'time': '18:30',
      'effectiveFrom': '2026-01-01',
    },
  ];
  bool removed = false;

  @override
  Future<dynamic> request(String method, String path, [Object? body]) async {
    if (method == 'GET' && path == '/medications') return rows;
    if (method == 'DELETE' && path == '/medications/synthetic-medication') {
      removed = true;
      return null;
    }
    throw StateError('Unexpected medication list request.');
  }
}

void main() {
  void useTallViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  test('plain medicine details map to the existing backend payload', () {
    final payload = medicinePayload(
      medicineName: 'Example medicine',
      strength: '500 mg',
      amount: '1',
      unit: 'tablet',
      instructions: 'Use directions on the prescription.',
      times: [const TimeOfDay(hour: 8, minute: 30)],
    );
    expect(payload, {
      'name': 'Example medicine (500 mg)',
      'doseLabel': '1 tablet',
      'instructions': 'Use directions on the prescription.',
      'times': ['08:30:00'],
    });
  });

  testWidgets('frequency starts unselected and required fields explain errors',
      (tester) async {
    useTallViewport(tester);
    await tester.pumpWidget(MaterialApp(
      theme: MediTheme.light(),
      darkTheme: MediTheme.dark(),
      home: MedicineForm(api: _NoopApi()),
    ));
    await tester.tap(find.text('Save medicine'));
    await tester.pumpAndSettle();
    expect(find.text('Enter the medicine name from your prescription.'),
        findsOneWidget);
    expect(
        find.text('Enter the strength shown on the package or prescription.'),
        findsOneWidget);
    expect(find.text('Choose the frequency from your directions.'),
        findsOneWidget);
    expect(find.text('When should we remind you?'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'daily frequency creates the requested number of empty time fields',
      (tester) async {
    useTallViewport(tester);
    await tester.pumpWidget(MaterialApp(
      theme: MediTheme.light(),
      home: MedicineForm(api: _NoopApi()),
    ));
    await tester.tap(find.byKey(const ValueKey('medicineFrequency')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Three times a day').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reminderTime0')), findsOneWidget);
    expect(find.byKey(const ValueKey('reminderTime1')), findsOneWidget);
    expect(find.byKey(const ValueKey('reminderTime2')), findsOneWidget);
    expect(find.text('Choose time'), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('custom schedule lets the patient add and remove reminder fields',
      (tester) async {
    useTallViewport(tester);
    await tester.pumpWidget(MaterialApp(
      theme: MediTheme.light(),
      home: MedicineForm(api: _NoopApi()),
    ));
    await tester.tap(find.byKey(const ValueKey('medicineFrequency')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom daily schedule').last);
    await tester.pumpAndSettle();
    expect(find.text('Add reminder time'), findsOneWidget);
    expect(find.byKey(const ValueKey('reminderTime0')), findsNothing);
    await tester.tap(find.text('Add reminder time'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reminderTime0')), findsOneWidget);
    await tester.tap(find.byTooltip('Remove reminder time 1'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reminderTime0')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('medicine is not sent until the patient confirms all details',
      (tester) async {
    useTallViewport(tester);
    final api = _RecordingApi();
    await tester.pumpWidget(MaterialApp(
      theme: MediTheme.light(),
      home: MedicineForm(api: api),
    ));
    await tester.enterText(
        find.byKey(const ValueKey('medicineNameField')), 'Example medicine');
    await tester.enterText(
        find.byKey(const ValueKey('medicineStrengthField')), '500 mg');
    await tester.enterText(
        find.byKey(const ValueKey('medicineAmountField')), '1');

    await tester.tap(find.byKey(const ValueKey('medicineUnitField')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tablet').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('medicineFrequency')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Once a day').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('reminderTime0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save medicine'));
    await tester.pumpAndSettle();
    expect(find.text('Check medicine details'), findsOneWidget);
    expect(api.posted, isEmpty);
    await tester.tap(find.text('Confirm and save medicine'));
    await tester.pumpAndSettle();
    expect(api.posted['name'], 'Example medicine (500 mg)');
    expect(api.posted['doseLabel'], '1 tablet');
    expect(api.posted['times'], hasLength(1));
    expect(api.posted['instructions'], '');
    expect(tester.takeException(), isNull);
  });

  testWidgets('editing prefills saved directions and confirms before PUT',
      (tester) async {
    useTallViewport(tester);
    final api = _RecordingApi();
    await tester.pumpWidget(MaterialApp(
      theme: MediTheme.light(),
      home: MedicineForm(
        api: api,
        medicationId: 'synthetic-medication',
        existing: {
          'name': 'Example medicine (500 mg)',
          'doseLabel': '1 tablet',
          'instructions': 'Use the label directions.',
          'times': ['08:30'],
        },
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Edit medicine'), findsOneWidget);
    expect(find.text('Example medicine'), findsOneWidget);
    expect(find.text('500 mg'), findsOneWidget);
    expect(find.text('08:30'), findsOneWidget);
    expect(find.text('Use the label directions.'), findsOneWidget);

    await tester.tap(find.text('Save medicine changes'));
    await tester.pumpAndSettle();
    expect(find.text('Check medicine details'), findsOneWidget);
    expect(api.updatedPaths, isEmpty);
    await tester.tap(find.text('Confirm and save medicine'));
    await tester.pumpAndSettle();
    expect(api.updatedPaths, ['/medications/synthetic-medication']);
    expect(api.posted['name'], 'Example medicine (500 mg)');
    expect(api.posted['doseLabel'], '1 tablet');
    expect(api.posted['times'], ['08:30:00']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('medicine cards expose readable edit and remove controls',
      (tester) async {
    useTallViewport(tester);
    final api = _MedicineListApi();
    await tester.pumpWidget(MaterialApp(
      theme: MediTheme.light(),
      darkTheme: MediTheme.dark(),
      home: MedicinesPage(api: api),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Edit medicine'), findsOneWidget);
    expect(find.text('Remove from active medicines'), findsOneWidget);

    await tester.tap(find.text('Edit medicine'));
    await tester.pumpAndSettle();
    expect(find.text('Edit medicine'), findsOneWidget);
    expect(find.text('500 mg'), findsOneWidget);
    expect(find.text('08:30'), findsOneWidget);
    expect(find.text('18:30'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('remove confirmation explains history and stops on cancel',
      (tester) async {
    useTallViewport(tester);
    final api = _MedicineListApi();
    await tester.pumpWidget(MaterialApp(
      theme: MediTheme.light(),
      darkTheme: MediTheme.dark(),
      home: MedicinesPage(api: api),
    ));
    final remove =
        find.byKey(const ValueKey('removeMedicine-synthetic-medication'));
    for (var attempt = 0; attempt < 20; attempt++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (remove.evaluate().isNotEmpty &&
          tester.widget<TextButton>(remove).onPressed != null) break;
    }
    await tester.ensureVisible(remove);
    expect(tester.widget<TextButton>(remove).onPressed, isNotNull);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(find.text('Remove from active medicines?'), findsOneWidget);
    expect(find.textContaining('Future reminders will stop'), findsOneWidget);
    expect(find.textContaining('Past dose records and reports will be kept'),
        findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(api.removed, isFalse);
    expect(tester.takeException(), isNull);
  });
}
