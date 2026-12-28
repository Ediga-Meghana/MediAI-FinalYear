import 'package:flutter_test/flutter_test.dart';
import 'package:mediai/main.dart';

void main() {
  testWidgets('MediAI displays sign-in and switches to registration', (tester) async {
    await tester.pumpWidget(const MediAI());
    expect(find.text('MediAI'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    await tester.ensureVisible(find.text('New to MediAI? Create an account'));
    await tester.tap(find.text('New to MediAI? Create an account'));
    await tester.pumpAndSettle();
    expect(find.text('Full name'), findsOneWidget);
    expect(find.text('Account type'), findsOneWidget);
  });
  test('status labels never imply verified ingestion', () {
    expect(statusLabel('TAKEN'), 'Reported taken');
    expect(statusLabel('PENDING'), 'Pending confirmation');
  });
}
