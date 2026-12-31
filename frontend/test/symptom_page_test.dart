import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediai/api.dart';
import 'package:mediai/symptom_page.dart';

class SymptomFormApi extends Fake implements Api {
  final records = <Map<String, dynamic>>[];
  final submitted = <Map<String, dynamic>>[];
  String? failName;

  @override
  Future<dynamic> request(String method, String path, [Object? body]) async {
    if (method == 'GET' && path == '/symptoms') return records;
    if (method == 'POST' && path == '/symptoms') {
      final record = Map<String, dynamic>.from(body as Map);
      submitted.add(record);
      if (record['symptomName'] == failName) {
        throw const ApiException('Unavailable');
      }
      records.add({...record, 'id': 'id-${records.length + 1}'});
      return {'id': 'id-${records.length}', 'message': 'saved'};
    }
    throw StateError('Unexpected request: $method $path');
  }
}

Future<void> openForm(WidgetTester tester, SymptomFormApi api) async {
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(colorSchemeSeed: const Color(0xFF356F69)),
    home: Scaffold(body: SymptomPage(api: api)),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Record symptom'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('records each selected symptom separately with shared severity',
      (tester) async {
    final api = SymptomFormApi();
    await openForm(tester, api);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Headache'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Nausea'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'MILD'));
    await tester.ensureVisible(find.text('Save symptoms'));
    await tester.tap(find.text('Save symptoms'));
    await tester.pumpAndSettle();

    expect(api.submitted, hasLength(2));
    expect(api.submitted.map((record) => record['symptomName']),
        containsAll(['Headache', 'Nausea']));
    expect(api.submitted.map((record) => record['severity']),
        everyElement('MILD'));
    expect(
        api.submitted.every((record) => record['symptomDate'] != null), isTrue);
    expect(find.text('2 symptoms saved.'), findsOneWidget);
  });

  testWidgets('supports custom symptoms and reports partial save failures',
      (tester) async {
    final api = SymptomFormApi()..failName = 'Skin rash';
    await openForm(tester, api);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Fever'));
    final other = find.widgetWithText(ChoiceChip, 'Other');
    await tester.ensureVisible(other);
    await tester.tap(other);
    await tester.pumpAndSettle();
    expect(find.text('Add a custom symptom'), findsOneWidget);
    final customField =
        find.widgetWithText(TextFormField, 'Add a custom symptom');
    await tester.enterText(customField, 'Skin rash');
    await tester.ensureVisible(find.text('Add symptom'));
    await tester.tap(find.text('Add symptom'));
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'MODERATE'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'MODERATE'));
    await tester.ensureVisible(find.text('Save symptoms'));
    await tester.tap(find.text('Save symptoms'));
    await tester.pumpAndSettle();

    expect(api.submitted, hasLength(2));
    expect(api.submitted.map((record) => record['symptomName']),
        containsAll(['Fever', 'Skin rash']));
    expect(find.textContaining('Saved 1 of 2. Not confirmed: Skin rash.'),
        findsOneWidget);
  });
}
