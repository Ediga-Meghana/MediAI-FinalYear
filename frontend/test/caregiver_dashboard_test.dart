import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediai/api.dart';
import 'package:mediai/main.dart';

class CaregiverDashboardApi extends Fake implements Api {
  final Map<String, List<Object?>> responses = {};
  final List<(String, String, Object?)> calls = [];

  @override
  String? get token => null;

  @override
  String? get patientId => null;

  @override
  Future<dynamic> request(String method, String path, [Object? body]) async {
    calls.add((method, path, body));
    final queue = responses[path];
    if (queue == null || queue.isEmpty) {
      throw const ApiException('Synthetic network failure.');
    }
    final value = queue.length == 1 ? queue.first : queue.removeAt(0);
    if (value is Exception) throw value;
    return value;
  }
}

const patient = {'id': 'patient-1', 'name': 'Synthetic Patient'};
Map<String, Object?> emptyAlerts() => {
      'missedDoses': <Object?>[],
      'unconfirmedDoses': <Object?>[],
      'lowStockMedicines': <Object?>[],
    };

void main() {
  test('dashboard alert mapping accepts only connected patient records', () {
    final result = caregiverDashboardAlertItems({
      'missedDoses': <Object?>[],
      'unconfirmedDoses': <Object?>[],
      'lowStockMedicines': [
        {
          'patientId': 'patient-1',
          'patientName': 'Synthetic Patient',
          'medicationName': 'Fictional medicine',
          'remainingQuantity': 0,
        }
      ],
    }, {
      'patient-1'
    });
    expect(result, hasLength(1));
    expect(result.single['alertType'], 'LOW_STOCK');
    expect(
        () => caregiverDashboardAlertItems({
              'missedDoses': <Object?>[],
              'unconfirmedDoses': <Object?>[],
              'lowStockMedicines': [
                {'patientId': 'other-patient'}
              ],
            }, {
              'patient-1'
            }),
        throwsA(isA<ApiException>()));
  });

  testWidgets(
      'caregiver dashboard distinguishes empty alerts from failure and retries',
      (tester) async {
    final api = CaregiverDashboardApi()
      ..responses['/caregiver/connections'] = [
        <Object?>[patient]
      ]
      ..responses['/caregiver/alerts'] = [
        const ApiException('Temporary service failure.'),
        emptyAlerts(),
      ];

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CaregiverHomePage(
            api: api, name: 'Synthetic Caregiver', onOpen: (_) {}),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Unable to load caregiver alerts.'), findsOneWidget);
    expect(find.text('No active alerts for connected patients.'), findsNothing);
    expect(find.text('Synthetic Patient'), findsOneWidget);

    await tester.tap(find.text('Retry alerts'));
    await tester.pumpAndSettle();
    expect(api.calls.where((call) => call.$2 == '/caregiver/alerts'),
        hasLength(2));
    expect(
        find.text('No active alerts for connected patients.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'caregiver dashboard shows loading until a successful empty response',
      (tester) async {
    final connections = Completer<dynamic>();
    final alerts = Completer<dynamic>();
    final api = CaregiverDashboardApi()
      ..responses['/caregiver/connections'] = [connections.future]
      ..responses['/caregiver/alerts'] = [alerts.future];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CaregiverHomePage(
            api: api, name: 'Synthetic Caregiver', onOpen: (_) {}),
      ),
    ));
    await tester.pump();
    expect(find.text('Loading medication alerts...'), findsOneWidget);
    expect(find.text('No active alerts for connected patients.'), findsNothing);
    connections.complete(<Object?>[patient]);
    await tester.pump();
    await tester.pump();
    expect(find.text('Loading medication alerts...'), findsOneWidget);
    alerts.complete(emptyAlerts());
    await tester.pumpAndSettle();
    expect(
        find.text('No active alerts for connected patients.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('caregiver actions open Connections and Alerts routes',
      (tester) async {
    final api = CaregiverDashboardApi()
      ..responses['/caregiver/connections'] = [
        <Object?>[patient]
      ]
      ..responses['/caregiver/alerts'] = [emptyAlerts()]
      ..responses['/caregiver/alerts-page'] = [emptyAlerts()];
    final destinations = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CaregiverHomePage(
            api: api, name: 'Synthetic Caregiver', onOpen: destinations.add),
      ),
    ));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byKey(const ValueKey('caregiverAction_Connect Patient')));
    expect(destinations, [0]);
    await tester.tap(find.byKey(const ValueKey('caregiverAction_All Alerts')));
    await tester.pumpAndSettle();
    expect(find.text('Caregiver Alerts'), findsOneWidget);
  });

  testWidgets('alert opens the authorized connected patient schedule',
      (tester) async {
    final api = CaregiverDashboardApi()
      ..responses['/caregiver/connections'] = [
        <Object?>[patient]
      ]
      ..responses['/caregiver/alerts'] = [
        {
          'missedDoses': <Object?>[],
          'unconfirmedDoses': <Object?>[],
          'lowStockMedicines': [
            {
              'patientId': 'patient-1',
              'patientName': 'Synthetic Patient',
              'medicationName': 'Fictional medicine',
              'remainingQuantity': 0,
              'stockUnit': 'tablet',
            }
          ],
        }
      ]
      ..responses['/caregiver/patients/patient-1/today'] = [
        {'date': '2026-12-30', 'doses': <Object?>[]}
      ];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CaregiverHomePage(
            api: api, name: 'Synthetic Caregiver', onOpen: (_) {}),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ListTile).first);
    await tester.pumpAndSettle();
    expect(
        api.calls
            .any((call) => call.$2 == '/caregiver/patients/patient-1/today'),
        isTrue);
    expect(find.text('Synthetic Patient'), findsWidgets);
  });

  testWidgets('invitation entry is available on the Connections page',
      (tester) async {
    final api = CaregiverDashboardApi()
      ..responses['/caregiver/connections'] = [
        <Object?>[],
        <Object?>[patient],
      ]
      ..responses['/caregiver/claim'] = [<String, Object?>{}];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ConnectionsPage(api: api, patient: false)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Patient invitation code'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'SYNTHETIC-CODE');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(
        api.calls
            .any((call) => call.$1 == 'POST' && call.$2 == '/caregiver/claim'),
        isTrue);
    expect(find.text('Synthetic Patient'), findsOneWidget);
  });

  testWidgets(
      'caregiver dashboard remains readable on a narrow large-text screen',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = CaregiverDashboardApi()
      ..responses['/caregiver/connections'] = [
        <Object?>[patient]
      ]
      ..responses['/caregiver/alerts'] = [emptyAlerts()];
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.8)),
        child: child!,
      ),
      home: Scaffold(
        body: CaregiverHomePage(
            api: api, name: 'A Caregiver With A Longer Name', onOpen: (_) {}),
      ),
    ));
    await tester.pumpAndSettle();
    final connectFinder =
        find.byKey(const ValueKey('caregiverAction_Connect Patient'));
    final alertsFinder =
        find.byKey(const ValueKey('caregiverAction_All Alerts'));
    await tester.scrollUntilVisible(connectFinder, 240,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    final connect = tester.getSize(connectFinder);
    final alerts = tester.getSize(alertsFinder);
    expect(connect.width, closeTo(alerts.width, .01));
    expect(connect.height, closeTo(alerts.height, .01));
    expect(tester.takeException(), isNull);
  });
}
