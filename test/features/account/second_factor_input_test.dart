/// HP-69: every second-factor entry takes the authenticator's six digits or
/// a recovery code. The entry opens on the digits and switches to one field
/// for a recovery code and back; it reports a code only once it is complete.
///
/// Nothing here asserts on translated copy: widget tests render raw i18n keys.
library;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/features/account/second_factor_input.dart';
import 'package:hinata/features/account/twofa_modals.dart' show OtpInput;
import 'package:material_ui/material_ui.dart';

void main() {
  final recoveryField = find.byKey(const ValueKey('recovery-code-field'));
  final switchButton = find.byKey(const ValueKey('second-factor-switch'));
  Finder digits() => find.descendant(
    of: find.byType(OtpInput),
    matching: find.byType(TextField),
  );

  Future<List<String>> pump(
    WidgetTester tester, {
    List<int>? submits,
    ValueNotifier<int>? attempt,
  }) async {
    final values = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const TextField(key: ValueKey('other'), autofocus: true),
              ValueListenableBuilder<int>(
                valueListenable: attempt ?? ValueNotifier(0),
                builder: (_, n, _) => SecondFactorInput(
                  attempt: n,
                  onChanged: values.add,
                  onSubmitted: () => submits?.add(1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    return values;
  }

  bool focused(WidgetTester tester, Finder field) =>
      tester.widget<TextField>(field).focusNode?.hasFocus ?? false;

  testWidgets('takes the focus from another field and reports six digits', (
    tester,
  ) async {
    final values = await pump(tester);

    expect(focused(tester, digits().first), isTrue);
    for (var i = 0; i < 5; i++) {
      await tester.enterText(digits().at(i), '${i + 1}');
    }
    expect(values.last, '');
    await tester.enterText(digits().at(5), '6');
    expect(values.last, '123456');
  });

  testWidgets('switches to a recovery code field and back, focusing each', (
    tester,
  ) async {
    final values = await pump(tester);

    await tester.tap(switchButton);
    await tester.pump();
    expect(find.byType(OtpInput), findsNothing);
    expect(recoveryField, findsOneWidget);
    expect(find.text('twofa.useAuthenticatorCode'), findsOneWidget);
    expect(focused(tester, recoveryField), isTrue);
    final field = tester.widget<TextField>(recoveryField);
    expect(field.textCapitalization, TextCapitalization.characters);
    expect(field.autocorrect, isFalse);
    expect(field.enableSuggestions, isFalse);
    expect(values.last, '');

    await tester.tap(switchButton);
    await tester.pump();
    expect(recoveryField, findsNothing);
    expect(find.text('twofa.useRecoveryCode'), findsOneWidget);
    expect(focused(tester, digits().first), isTrue);
  });

  testWidgets('a recovery code counts once complete, shaped as printed', (
    tester,
  ) async {
    final values = await pump(tester);
    await tester.tap(switchButton);
    await tester.pump();

    await tester.enterText(recoveryField, 'ABCDE-FGHI');
    expect(values.last, '', reason: 'nine characters besides the dash');
    await tester.enterText(recoveryField, '  ABCDE-FGHIJ ');
    expect(values.last, 'ABCDE-FGHIJ');
    await tester.enterText(recoveryField, 'abcdefghij');
    expect(values.last, 'ABCDE-FGHIJ');
    expect(
      tester.widget<TextField>(recoveryField).controller?.text,
      'ABCDE-FGHIJ',
      reason: 'capitals, and the dash put in after the fifth',
    );
  });

  testWidgets('pasting the whole list of codes keeps the first one', (
    tester,
  ) async {
    // The codes are handed out as ten lines; copying them all is easy, and
    // only one of them is a code.
    final values = await pump(tester);
    await tester.tap(switchButton);
    await tester.pump();

    await tester.enterText(
      recoveryField,
      // What a single-line field makes of the pasted lines.
      'ZE46M-BWPHQ2MG4U-M6QEXURFWF-B7C65',
    );

    expect(
      tester.widget<TextField>(recoveryField).controller?.text,
      'ZE46M-BWPHQ',
    );
    expect(values.last, 'ZE46M-BWPHQ');
  });

  test('the formatter keeps the caret after the same letter', () {
    const formatter = RecoveryCodeFormatter();
    final out = formatter.formatEditUpdate(
      TextEditingValue.empty,
      const TextEditingValue(
        text: 'abcdef',
        selection: TextSelection.collapsed(offset: 6),
      ),
    );
    expect(out.text, 'ABCDE-F');
    expect(out.selection.extentOffset, 7);
  });

  testWidgets('pasting a lower-case code with its dash works', (tester) async {
    final values = await pump(tester);
    await tester.tap(switchButton);
    await tester.pump();

    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => call.method == 'Clipboard.getData'
          ? <String, dynamic>{'text': 'abcde-fghij'}
          : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final state = tester.state<EditableTextState>(
      find.descendant(of: recoveryField, matching: find.byType(EditableText)),
    );
    state.pasteText(SelectionChangedCause.keyboard);
    await tester.pumpAndSettle();

    expect(
      tester.widget<TextField>(recoveryField).controller?.text,
      'ABCDE-FGHIJ',
    );
    expect(values.last, 'ABCDE-FGHIJ');
  });

  testWidgets('Enter in the recovery field submits', (tester) async {
    final submits = <int>[];
    await pump(tester, submits: submits);
    await tester.tap(switchButton);
    await tester.pump();
    await tester.enterText(recoveryField, 'ABCDE-FGHIJ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    expect(submits, [1]);
  });

  testWidgets('a new attempt clears and refocuses the chosen kind', (
    tester,
  ) async {
    final attempt = ValueNotifier(0);
    addTearDown(attempt.dispose);
    await pump(tester, attempt: attempt);
    await tester.tap(switchButton);
    await tester.pump();
    await tester.enterText(recoveryField, 'ABCDE-FGHIJ');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();

    attempt.value++;
    await tester.pump();
    await tester.pump();

    expect(recoveryField, findsOneWidget);
    expect(tester.widget<TextField>(recoveryField).controller?.text, '');
    expect(focused(tester, recoveryField), isTrue);
  });
}
