import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediai/api.dart';
import 'package:mediai/symptom_analysis_page.dart';

class SymptomAnalysisApi extends Fake implements Api {
  final requests = <Map<String, dynamic>>[];
  dynamic analysisResponse = {
    'symptoms': ['headache', 'nausea'],
    'duration': '2 days',
    'immediateHelpRequested': false,
    'educationalTopics': [
      {
        'symptom': 'Headache',
        'possibleCauses': ['Dehydration', 'Other causes are possible'],
        'sourceName': 'NHS health information',
        'sourceUrl': 'https://www.nhs.uk/symptoms/headaches/',
      },
    ],
    'medications': [],
    'guidance': 'Discuss symptoms with a qualified healthcare professional.',
    'medicationGuidance': '',
    'questions': ['When did symptoms change?'],
    'aiUsed': true,
    'unsupportedSymptoms': [],
  };
  Completer<dynamic>? pendingAnalysis;

  @override
  Future<dynamic> request(String method, String path, [Object? body]) async {
    if (method == 'GET' && path == '/symptoms') {
      return [
        {
          'id': 'symptom-a',
          'symptomName': 'Headache',
          'severity': 'MILD',
          'symptomDate': '2026-12-30'
        },
        {
          'id': 'symptom-b',
          'symptomName': 'Nausea',
          'severity': 'MILD',
          'symptomDate': '2026-12-30'
        },
      ];
    }
    expect(method, 'POST');
    expect(path, '/symptom-analysis');
    requests.add(Map<String, dynamic>.from(body as Map));
    return pendingAnalysis?.future ?? analysisResponse;
  }
}

void main() {
  testWidgets(
      'combines multiple selected symptoms and opens an unsent editable assistant draft',
      (tester) async {
    final api = SymptomAnalysisApi();
    String? openedDraft;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(colorSchemeSeed: const Color(0xFF356F69)),
      home: Scaffold(
        body: SymptomAnalysisPage(
          api: api,
          onAskAssistant: (draft) => openedDraft = draft,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(CheckboxListTile).at(0));
    await tester.tap(find.byType(CheckboxListTile).at(1));
    await tester.enterText(find.byType(TextField).first, '2');
    await tester.scrollUntilVisible(
      find.text('No'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Analyze My Symptoms'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Analyze My Symptoms'));
    await tester.pumpAndSettle();

    expect(api.requests.single['symptomIds'],
        containsAll(['symptom-a', 'symptom-b']));
    expect(find.text('Possible causes'), findsOneWidget);
    expect(
        find.text('Discuss symptoms with a qualified healthcare professional.'),
        findsOneWidget);
    expect(find.text('Ask AI Assistant'), findsOneWidget);
    expect(find.text('Questions to discuss with a healthcare professional'),
        findsNothing);

    await tester.ensureVisible(find.text('Open AI Assistant'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open AI Assistant'));
    expect(openedDraft, contains('headache, nausea'));
    expect(openedDraft, contains('2 days'));
    expect(api.requests, hasLength(1));
  });

  testWidgets(
      'explains when no supported causes are available without guessing',
      (tester) async {
    final api = SymptomAnalysisApi()
      ..analysisResponse = {
        'symptoms': ['custom symptom'],
        'duration': '3 days',
        'immediateHelpRequested': false,
        'educationalTopics': [],
        'unsupportedSymptoms': ['custom symptom'],
        'medications': [],
        'guidance': 'Discuss symptoms with a healthcare professional.',
        'medicationGuidance': '',
      };
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SymptomAnalysisPage(api: api, onAskAssistant: (_) {}),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckboxListTile).first);
    await tester.enterText(find.byType(TextField).first, '3');
    await tester.scrollUntilVisible(
      find.text('No'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Analyze My Symptoms'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Analyze My Symptoms'));
    await tester.pumpAndSettle();

    expect(find.textContaining('MediAI will not guess at causes.'),
        findsOneWidget);
    expect(find.text('Ask AI Assistant'), findsOneWidget);
  });

  testWidgets(
      'shows analysis progress and scrolls to prioritized emergency guidance',
      (tester) async {
    final api = SymptomAnalysisApi()
      ..pendingAnalysis = Completer<dynamic>()
      ..analysisResponse = {
        'symptoms': ['breathing difficulty'],
        'duration': 'today',
        'immediateHelpRequested': true,
        'educationalTopics': [],
        'questions': [],
        'medications': [],
        'guidance':
            'Seek immediate medical or emergency assistance. Do not wait for AI.',
        'medicationGuidance':
            'Do not rely on this app to select emergency treatment.',
      };
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SymptomAnalysisPage(api: api)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CheckboxListTile).first);
    await tester.enterText(find.byType(TextField).first, '1');
    await tester.scrollUntilVisible(
      find.text('No'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Analyze My Symptoms'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Analyze My Symptoms'));
    await tester.pump();

    expect(find.text('Analyzing symptoms…'), findsWidgets);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    api.pendingAnalysis!.complete(api.analysisResponse);
    await tester.pumpAndSettle();
    expect(find.text('Seek immediate help'), findsOneWidget);
    expect(find.textContaining('Do not wait for AI.'), findsOneWidget);
    expect(find.text('Possible causes'), findsNothing);
    final heading = find.text('Your symptom assessment');
    expect(heading, findsOneWidget);
    expect(
      tester.getTopLeft(heading).dy,
      lessThan(tester.view.physicalSize.height / tester.view.devicePixelRatio),
    );
  });
}
