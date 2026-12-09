import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/widgets/secret_reveal.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pumpSecret(WidgetTester tester, {bool enabled = true}) =>
      tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SecretReveal(
              enabled: enabled,
              builder: (context, obscured, toggle) => TextField(
                obscureText: obscured,
                decoration: InputDecoration(suffixIcon: toggle),
              ),
            ),
          ),
        ),
      );

  EditableText field(WidgetTester tester) =>
      tester.widget<EditableText>(find.byType(EditableText));

  testWidgets('a secret starts hidden and the eye shows and hides it', (
    tester,
  ) async {
    await pumpSecret(tester);
    await tester.enterText(find.byType(TextField), 'token-123');
    expect(field(tester).obscureText, isTrue);

    await tester.tap(find.byTooltip('auth.showPassword'));
    await tester.pump();
    expect(field(tester).obscureText, isFalse);
    expect(field(tester).controller.text, 'token-123');

    await tester.tap(find.byTooltip('auth.hidePassword'));
    await tester.pump();
    expect(field(tester).obscureText, isTrue);
  });

  testWidgets('the eye is big enough to hit', (tester) async {
    await pumpSecret(tester);
    final size = tester.getSize(find.byType(IconButton));
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(44));
  });

  testWidgets('a field that is no secret shows its text and no eye', (
    tester,
  ) async {
    await pumpSecret(tester, enabled: false);
    expect(field(tester).obscureText, isFalse);
    expect(find.byType(IconButton), findsNothing);
  });

  test('every field that hides its text can show it', () {
    // A heuristic over lib/: a file that obscures a field must also offer the
    // eye, through SecretReveal or the auth screens' own toggle.
    final missing = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      if (!source.contains('obscureText:')) continue;
      if (source.contains('SecretReveal(') ||
          source.contains("'auth.showPassword'")) {
        continue;
      }
      missing.add(file.path);
    }
    expect(missing, isEmpty, reason: 'Secret fields without a show button');
  });
}
