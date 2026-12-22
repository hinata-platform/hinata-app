import 'package:flutter/semantics.dart';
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
  late List<String> sentMarkdown;
  late bool answer;

  Future<GlobalKey<InlineCommentComposerState>> pump(
    WidgetTester tester, {
    String? editingText,
    String? replyingToName,
    String? replySeed,
    GlobalKey<InlineCommentComposerState>? reuse,
  }) async {
    final key = reuse ?? GlobalKey<InlineCommentComposerState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                // The page around the composer, for the semantics tests.
                const Text('Above the composer'),
                InlineCommentComposer(
                  key: key,
                  meName: 'Alex Morgan',
                  editingText: editingText,
                  replyingToName: replyingToName,
                  replySeed: replySeed,
                  onSubmit:
                      ({
                        required String doc,
                        required String markdown,
                        required String plain,
                      }) async {
                        sent.add(plain.trim());
                        sentMarkdown.add(markdown.trim());
                        return answer;
                      },
                ),
              ],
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
    sentMarkdown = [];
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

  testWidgets('starting an edit keeps the comment being written as a draft', (
    tester,
  ) async {
    final key = await pump(tester);
    key.currentState!.open(markdown: 'Half a thought');
    await tester.pumpAndSettle();

    await pump(tester, editingText: 'The old wording', reuse: key);
    await tester.tap(find.text('common.cancel'));
    await tester.pumpAndSettle();
    await pump(tester, reuse: key);

    key.currentState!.open();
    await tester.pumpAndSettle();
    await tester.tap(find.text('common.save'));
    await tester.pumpAndSettle();
    expect(sent, ['Half a thought']);
  });

  testWidgets('saving an edit leaves the put-aside draft alone', (
    tester,
  ) async {
    final key = await pump(tester);
    key.currentState!.open(markdown: 'Half a thought');
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await pump(tester, editingText: 'The old wording', reuse: key);
    await tester.tap(find.text('common.save'));
    await tester.pumpAndSettle();
    await pump(tester, reuse: key);

    key.currentState!.open();
    await tester.pumpAndSettle();
    await tester.tap(find.text('common.save'));
    await tester.pumpAndSettle();
    expect(sent, ['The old wording', 'Half a thought']);
  });

  testWidgets('a reply to a reply starts with the @mention of its author', (
    tester,
  ) async {
    final key = await pump(tester);
    await pump(
      tester,
      replyingToName: 'Lena Vogt',
      replySeed: '{{user:507f1f77bcf86cd799439011}} ',
      reuse: key,
    );

    expect(key.currentState!.isOpen, isTrue);
    await tester.tap(find.text('common.save'));
    await tester.pumpAndSettle();
    expect(sentMarkdown.single, contains('{{user:507f1f77bcf86cd799439011}}'));
  });

  testWidgets('cancelling an untouched @mention reply keeps no draft', (
    tester,
  ) async {
    final key = await pump(tester);
    await pump(
      tester,
      replyingToName: 'Lena Vogt',
      replySeed: '{{user:507f1f77bcf86cd799439011}} ',
      reuse: key,
    );
    await tester.tap(find.text('common.cancel'));
    await tester.pumpAndSettle();
    await pump(tester, reuse: key);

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

  // On the web with semantics on (a screen reader, or the page's own
  // accessibility switch) keys reach the editor only through its semantics
  // node. The engine moves that node's element whenever the order of its
  // siblings changes, and the browser drops focus from a moved element.
  group('semantics', () {
    testWidgets('the resting field is a button, not a text field', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(tester);

      expect(
        tester.getSemantics(
          find.bySemanticsLabel(RegExp('comments.addPlaceholder')),
        ),
        isSemantics(isButton: true, isTextField: false),
      );
      handle.dispose();
    });

    testWidgets('the open editor sits in a node of the composer\'s own', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final key = await pump(tester);
      await pump(tester, replyingToName: 'Lena Vogt', reuse: key);
      expect(key.currentState!.isOpen, isTrue);

      final composer = tester.getSemantics(find.byType(InlineCommentComposer));
      // The editor, the banner and the buttons are in a node of the
      // composer's own, and the page around it is not, so a scroll that
      // reorders the page cannot reorder them among its nodes.
      bool inComposer(SemanticsNode node) {
        for (SemanticsNode? n = node; n != null; n = n.parent) {
          if (n.id == composer.id) return true;
        }
        return false;
      }

      expect(
        inComposer(tester.getSemantics(find.byType(HinataEditor))),
        isTrue,
      );
      expect(inComposer(tester.getSemantics(find.text('common.save'))), isTrue);
      expect(
        inComposer(tester.getSemantics(find.text('Above the composer'))),
        isFalse,
      );
      handle.dispose();
    });
  });
}
