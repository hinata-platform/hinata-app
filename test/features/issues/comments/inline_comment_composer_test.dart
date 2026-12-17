import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/lexical/hinata_editor.dart';
import 'package:hinata/features/issues/comments/inline_comment_composer.dart';
import 'package:material_ui/material_ui.dart';

/// The comment composer that sits at the top of the activity on wide screens
/// (HP-79): resting as one quiet field, open with the editor, Save and Cancel.
///
/// Nothing here asserts on translated copy: widget tests render raw i18n keys.
void main() {
  late List<String> sent;
  late bool answer;

  Future<GlobalKey<InlineCommentComposerState>> pump(
    WidgetTester tester, {
    String? editingText,
    GlobalKey<InlineCommentComposerState>? reuse,
  }) async {
    final key = reuse ?? GlobalKey<InlineCommentComposerState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: InlineCommentComposer(
              key: key,
              meName: 'Alex Morgan',
              editingText: editingText,
              onSubmit:
                  ({
                    required String doc,
                    required String markdown,
                    required String plain,
                  }) async {
                    sent.add(plain.trim());
                    return answer;
                  },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return key;
  }

  setUp(() {
    sent = [];
    answer = true;
  });

  testWidgets('rests as a field and opens into the editor on a tap', (
    tester,
  ) async {
    await pump(tester);

    expect(find.byType(HinataEditor), findsNothing);
    expect(find.text('comments.addPlaceholder'), findsOneWidget);

    await tester.tap(find.text('comments.addPlaceholder'));
    await tester.pumpAndSettle();

    expect(find.byType(HinataEditor), findsOneWidget);
    expect(find.text('common.save'), findsOneWidget);
    expect(find.text('common.cancel'), findsOneWidget);
  });

  testWidgets('Save stays off while there is nothing to send', (tester) async {
    final key = await pump(tester);
    key.currentState!.open();
    await tester.pumpAndSettle();

    final save = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('common.save'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(save.onPressed, isNull);
  });

  for (final (name, modifier) in [
    ('Cmd', LogicalKeyboardKey.metaLeft),
    ('Ctrl', LogicalKeyboardKey.controlLeft),
  ]) {
    testWidgets('$name+Enter in the editor saves and closes', (tester) async {
      final key = await pump(tester);
      key.currentState!.open(markdown: 'Looks good');
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();

      expect(sent, ['Looks good']);
      expect(find.byType(HinataEditor), findsNothing);
      expect(key.currentState!.isOpen, isFalse);
    });
  }

  testWidgets('a save that fails keeps the editor open with the text', (
    tester,
  ) async {
    answer = false;
    final key = await pump(tester);
    key.currentState!.open(markdown: 'Looks good');
    await tester.pumpAndSettle();

    await tester.tap(find.text('common.save'));
    await tester.pumpAndSettle();

    expect(sent, ['Looks good']);
    expect(key.currentState!.isOpen, isTrue);
  });

  testWidgets('Escape closes and keeps what was written as a draft', (
    tester,
  ) async {
    final key = await pump(tester);
    key.currentState!.open(markdown: 'Half a thought');
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(key.currentState!.isOpen, isFalse);
    expect(find.textContaining('Half a thought'), findsOneWidget);
    expect(sent, isEmpty);

    // The draft comes back when the composer opens again.
    key.currentState!.open();
    await tester.pumpAndSettle();
    await tester.tap(find.text('common.save'));
    await tester.pumpAndSettle();
    expect(sent, ['Half a thought']);
  });

  testWidgets('editing a comment opens the composer with its text', (
    tester,
  ) async {
    final key = await pump(tester);
    expect(key.currentState!.isOpen, isFalse);

    await pump(tester, editingText: 'The old wording', reuse: key);

    expect(key.currentState!.isOpen, isTrue);
    await tester.tap(find.text('common.save'));
    await tester.pumpAndSettle();
    expect(sent, ['The old wording']);
  });
}
