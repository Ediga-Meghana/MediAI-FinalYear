import 'package:flutter_test/flutter_test.dart';
import 'package:mediai/main.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  testWidgets('MediAI displays sign-in and switches to registration', (tester) async {
    final previous = SharedPreferencesAsyncPlatform.instance;
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = previous);
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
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
