import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediai/phone_validation.dart';
import 'package:mediai/profile_page.dart';

void main() {
  test(
      'emergency phone normalization validates local, Indian and international formats',
      () {
    expect(normalizeEmergencyPhone(''), isNull);
    expect(normalizeEmergencyPhone('987654321'), isNull);
    expect(normalizeEmergencyPhone('98765432101'), isNull);
    expect(normalizeEmergencyPhone('98765abc10'), isNull);
    expect(normalizeEmergencyPhone('98765 43210'), '+919876543210');
    expect(normalizeEmergencyPhone('+91 (98765) 43210'), '+919876543210');
    expect(normalizeEmergencyPhone('+1 (202) 555-0123'), '+12025550123');
    expect(normalizeEmergencyPhone('011 2345 6789'), '01123456789');
    expect(normalizeEmergencyPhone('+91 11 2345 6789'), '+911123456789');
    expect(emergencyPhoneError('', optional: true), isNull);
  });

  Future<void> openEditor(WidgetTester tester,
      {Map<String, dynamic>? contact,
      required ValueChanged<dynamic> onSaved}) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              final value = await showDialog<Map<String, dynamic>>(
                context: context,
                builder: (_) => EmergencyContactDialog(contact: contact),
              );
              onSaved(value);
            },
            child: const Text('Edit contact'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Edit contact'));
    await tester.pumpAndSettle();
  }

  testWidgets('empty phone cannot be saved', (tester) async {
    dynamic saved;
    await openEditor(tester, onSaved: (value) => saved = value);
    await tester.enterText(find.widgetWithText(TextFormField, 'Contact name'),
        'Synthetic Contact');
    await tester.tap(find.text('Save contact'));
    await tester.pumpAndSettle();
    expect(find.text('Phone number is required.'), findsOneWidget);
    expect(saved, isNull);
  });

  testWidgets(
      'editing rejects an incomplete mobile number and accepts a corrected +91 number',
      (tester) async {
    dynamic saved;
    await openEditor(tester, onSaved: (value) => saved = value, contact: {
      'contactName': 'Synthetic Contact',
      'relationship': 'Friend',
      'phoneNumber': '+919876543210',
      'alternatePhone': '',
      'primaryContact': true,
    });
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Phone number'), '987654321');
    await tester.tap(find.text('Save contact'));
    await tester.pumpAndSettle();
    expect(find.textContaining('10 digits'), findsOneWidget);
    expect(saved, isNull);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Phone number'), '+91 98765-43210');
    await tester.tap(find.text('Save contact'));
    await tester.pumpAndSettle();
    expect(saved['phoneNumber'], '+919876543210');
    expect(tester.takeException(), isNull);
  });
}
