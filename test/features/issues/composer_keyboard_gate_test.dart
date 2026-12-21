/// The docked comment composer and the keyboard it is allowed to sit above.
///
/// The dock hides itself while the keyboard belongs to another field in the
/// sheet — a sub-task, a linked issue, the inline title edit — because Wolt
/// lifts the sticky bar for any focused field and the composer has no business
/// riding above a keyboard it did not raise.
///
/// The rule is right; what it asked was wrong. It asked the single-line field's
/// [FocusNode], and format mode swaps that field out for the rich editor. So the
/// editor's own keyboard read as somebody else's, and the dock unmounted itself
/// the instant that keyboard arrived — the editor flashed up and vanished. From
/// a cold start (nothing focused) that is the entire interaction: `+` → "Text
/// formatting".
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/lexical/hinata_editor.dart';
import 'package:hinata/features/issues/comments/composer_keyboard_gate.dart';
import 'package:hinata/features/issues/comments/glass_comment_composer.dart';
import 'package:hinata/features/issues/comments/voice/voice_recorder.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

void main() {
  late TextEditingController controller;
  late FocusNode fieldFocus;
  late FocusNode strangerFocus;
  late bool voiceActive;

  setUp(() {
    controller = TextEditingController();
    fieldFocus = FocusNode();
    strangerFocus = FocusNode();
    voiceActive = false;
  });

  tearDown(() {
    controller.dispose();
    fieldFocus.dispose();
    strangerFocus.dispose();
  });

  /// A phone, which is where the dock hides from keyboards at all — a desktop
  /// has no software keyboard and never trips the rule.
  void phone(WidgetTester tester) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
  }

  /// The sheet: some other field, and the composer in its bottom dock.
  Widget host({VoiceRecorder Function()? recorder}) => MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      body: Column(
        children: [
          // Stands in for the sub-task / linked-issue / title inputs.
          TextField(focusNode: strangerFocus),
          const Spacer(),
          StatefulBuilder(
            builder: (context, setState) => ComposerKeyboardGate(
              keep: voiceActive,
              child: GlassCommentComposer(
                controller: controller,
                focusNode: fieldFocus,
                onSubmitText: (_) async => true,
                onSendVoice: (_) async => true,
                onVoiceActive: (active) => setState(() => voiceActive = active),
                onAttach: (_) {},
                recorder: recorder ?? VoiceRecorder.new,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  /// Raises or lowers the software keyboard for the whole view, which is where
  /// the gate reads it from — a `MediaQuery` would not do, the sheet's Scaffold
  /// strips the bottom inset out of that subtree.
  void keyboard(WidgetTester tester, {required bool up}) {
    tester.view.viewInsets = up
        ? const FakeViewPadding(bottom: 336)
        : FakeViewPadding.zero;
    addTearDown(tester.view.reset);
  }

  final composer = find.byType(GlassCommentComposer);
  final plusButton = find.byIcon(LucideIcons.plus);

  /// `+` → "Text formatting". The label renders as its key here: a widget test
  /// mounts no translations.
  Future<void> openFormatting(WidgetTester tester) async {
    await tester.tap(plusButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('comments.actionFormat'));
    await tester.pumpAndSettle();
  }

  testWidgets('names its round buttons for a screen reader', (tester) async {
    phone(tester);
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(host());
    await tester.pump();

    // Icon-only glass buttons: the glyph is all the eye gets, the name is all
    // a screen reader gets.
    expect(find.bySemanticsLabel('comments.composer.attach'), findsOneWidget);
    expect(find.bySemanticsLabel('comments.composer.record'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a keyboard the composer did not raise takes the dock away', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(host());

    strangerFocus.requestFocus();
    keyboard(tester, up: true);
    await tester.pumpAndSettle();

    expect(composer, findsNothing);
  });

  testWidgets('the dock comes back when that keyboard goes down', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(host());
    strangerFocus.requestFocus();
    keyboard(tester, up: true);
    await tester.pumpAndSettle();

    strangerFocus.unfocus();
    keyboard(tester, up: false);
    await tester.pumpAndSettle();

    expect(composer, findsOneWidget);
  });

  testWidgets('the dock rides down with its own keyboard', (tester) async {
    phone(tester);
    await tester.pumpWidget(host());
    fieldFocus.requestFocus();
    keyboard(tester, up: true);
    await tester.pumpAndSettle();

    // Put away: the focus goes first, the keyboard slides down after it.
    fieldFocus.unfocus();
    for (final inset in [336.0, 200.0, 40.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      await tester.pump();
      expect(composer, findsOneWidget, reason: 'keyboard at $inset');
    }
    await tester.pumpAndSettle();
  });

  testWidgets('and stays away while a stranger\'s keyboard goes down', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(host());
    strangerFocus.requestFocus();
    keyboard(tester, up: true);
    await tester.pumpAndSettle();

    strangerFocus.unfocus();
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    await tester.pump();
    expect(composer, findsNothing);
    await tester.pumpAndSettle();
  });

  testWidgets('another field taking over the keyboard takes the dock away', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(host());
    fieldFocus.requestFocus();
    keyboard(tester, up: true);
    await tester.pumpAndSettle();
    expect(composer, findsOneWidget);

    strangerFocus.requestFocus();
    await tester.pumpAndSettle();
    expect(composer, findsNothing);
  });

  testWidgets('the composer keeps the keyboard its own field raised', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(host());

    fieldFocus.requestFocus();
    keyboard(tester, up: true);
    await tester.pumpAndSettle();

    expect(composer, findsOneWidget);
  });

  // The reported bug, in the order it was reported: nothing focused, keyboard
  // down, straight into formatting from the "+" menu.
  testWidgets('formatting opened from a cold start survives its own keyboard', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(host());
    expect(fieldFocus.hasFocus, isFalse, reason: 'cold start: nothing focused');

    await openFormatting(tester);
    // The editor asks for focus a frame later, and the keyboard follows it.
    keyboard(tester, up: true);
    await tester.pumpAndSettle();

    expect(
      composer,
      findsOneWidget,
      reason: 'the editor raised this keyboard; the dock must not evict itself',
    );
    // The single-line field is gone in format mode — which is exactly why
    // asking *it* whether the keyboard is ours gave the wrong answer.
    expect(fieldFocus.hasFocus, isFalse);
  });

  testWidgets('and formatting opened from a warm start survives too', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(host());
    fieldFocus.requestFocus();
    keyboard(tester, up: true);
    await tester.pumpAndSettle();

    await openFormatting(tester);
    await tester.pumpAndSettle();

    expect(composer, findsOneWidget);
  });

  // Tapping the microphone takes the field away, and the keyboard closes over
  // several frames. The dock used to read those as somebody else's keyboard
  // and went away with the recording.
  testWidgets('a recording started with the keyboard up survives it closing', (
    tester,
  ) async {
    phone(tester);
    final recorder = _FakeRecorder();
    await tester.pumpWidget(host(recorder: () => recorder));
    fieldFocus.requestFocus();
    keyboard(tester, up: true);
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(LucideIcons.mic));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    await tester.pump();
    expect(composer, findsOneWidget);
    expect(recorder.disposed, isFalse);

    keyboard(tester, up: false);
    await tester.pump();
    expect(find.byIcon(LucideIcons.trash2), findsOneWidget);
    expect(recorder.disposed, isFalse);
  });

  testWidgets('a formatted draft survives a visit to another field', (
    tester,
  ) async {
    phone(tester);
    controller.text = 'Draft';
    await tester.pumpWidget(host());
    await openFormatting(tester);

    strangerFocus.requestFocus();
    keyboard(tester, up: true);
    await tester.pumpAndSettle();
    expect(composer, findsNothing);

    strangerFocus.unfocus();
    keyboard(tester, up: false);
    await tester.pumpAndSettle();
    expect(find.byType(HinataEditor), findsOneWidget);
  });
}

class _FakeRecorder implements VoiceRecorder {
  bool disposed = false;

  @override
  bool get isRecording => !disposed;

  @override
  Stream<double> get liveAmplitude => const Stream.empty();

  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<bool> start() async => true;

  @override
  Future<VoiceRecording?> stop() async => null;

  @override
  Future<void> cancel() async {}

  @override
  Future<void> dispose() async => disposed = true;
}
