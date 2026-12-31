import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediai/main.dart';
import 'package:mediai/medi_theme.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  test('Ocean Teal themes use the requested core palette', () {
    final light = MediTheme.light();
    final dark = MediTheme.dark();
    expect(light.scaffoldBackgroundColor, MediColors.lightBackground);
    expect(light.colorScheme.surface, MediColors.lightSurface);
    expect(light.colorScheme.primary, MediColors.lightPrimary);
    expect(light.colorScheme.onSurface, MediColors.lightText);
    expect(light.colorScheme.secondaryContainer, MediColors.lightSecondary);
    expect(light.colorScheme.onPrimary, Colors.white);
    expect(dark.scaffoldBackgroundColor, MediColors.darkBackground);
    expect(dark.colorScheme.surface, MediColors.darkSurface);
    expect(dark.colorScheme.primary, MediColors.darkPrimary);
    expect(dark.colorScheme.onSurface, MediColors.darkText);
    expect(dark.colorScheme.secondaryContainer, MediColors.darkSecondary);
    expect(dark.colorScheme.onPrimary, MediColors.darkButtonText);
  });

  testWidgets('theme selection is saved and restored after app restart',
      (tester) async {
    final previous = SharedPreferencesAsyncPlatform.instance;
    addTearDown(() => SharedPreferencesAsyncPlatform.instance = previous);
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();

    await tester.pumpWidget(const MediAI());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Display settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('themeModeDropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark').last);
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('Make MediAI easier to use')))
          .brightness,
      Brightness.dark,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(const MediAI());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Display settings'));
    await tester.pumpAndSettle();
    expect(
      Theme.of(tester.element(find.text('Make MediAI easier to use')))
          .brightness,
      Brightness.dark,
    );
  });
}
