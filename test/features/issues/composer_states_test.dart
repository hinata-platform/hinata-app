import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/lexical/hinata_editor.dart';
import 'package:hinata/features/issues/comments/glass_comment_composer.dart';
import 'package:hinata/features/issues/comments/voice/voice_recorder.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// What the comment composer shows from the first tap to a sent message.
///
/// Widget tests render raw i18n keys, so names are compared as keys.
void main() {
  late TextEditingController controller;
  late FocusNode focus;
  late List<VoiceRecording> sent;
  late _FakeRecorder recorder;
  Completer<void>? held;

  setUp(() {
    controller = TextEditingController();
    focus = FocusNode();
    sent = [];
    held = null;
  });
  tearDown(() {
    controller.dispose();
    focus.dispose();
  });

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double textScale = 1,
    TextDirection direction = TextDirection.ltr,
    bool editing = false,
    String? replyingTo,
    VoidCallback? onCancel,
    void Function(ComposerAttach)? onAttach,
    bool delivers = true,
    bool reduceMotion = false,
    Future<bool> Function(String?)? onSubmitText,
    ValueChanged<bool>? onVoiceActive,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: Directionality(
            textDirection: direction,
            child: GlassAccessibilityScope(
              reduceMotion: reduceMotion,
              child: child!,
            ),
          ),
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: GlassCommentComposer(
                controller: controller,
                focusNode: focus,
                onSubmitText: onSubmitText ?? (_) async => true,
                onVoiceActive: onVoiceActive,
                onAttach: onAttach ?? (_) {},
                recorder: () => recorder = _FakeRecorder(held: held),
                editing: editing,
                onCancelEdit: onCancel,
                replyingToName: replyingTo,
                replyingToPreview: replyingTo == null ? null : 'Looks calmer.',
                onCancelReply: onCancel,
                onSendVoice: (recording) async {
                  sent.add(recording);
                  return delivers;
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Finder named(String key) => find.bySemanticsLabel('comments.composer.$key');
  Finder round(IconData icon) => find.byIcon(icon);

  Future<void> record(WidgetTester tester) async {
    await tester.tap(named('record'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> stop(WidgetTester tester) async {
    await tester.tap(named('stopRecording'));
    await tester.pump();
    await tester.pumpAndSettle();
  }

  testWidgets('the "+" menu leaves the focus in the field', (tester) async {
    final picked = <ComposerAttach>[];
    await pump(tester, onAttach: picked.add);
    focus.requestFocus();
    await tester.pumpAndSettle();

    await tester.tap(round(LucideIcons.plus));
    await tester.pumpAndSettle();
    expect(find.text('comments.actionFile'), findsOneWidget);
    expect(focus.hasFocus, isTrue, reason: 'the keyboard must stay up');

    await tester.tap(find.text('comments.actionFile'));
    await tester.pumpAndSettle();
    expect(picked, [ComposerAttach.file]);
  });

  testWidgets('the menu opens on screen when text runs right to left', (
    tester,
  ) async {
    await pump(tester, direction: TextDirection.rtl);
    expect(tester.getCenter(round(LucideIcons.plus)).dx, greaterThan(195));

    await tester.tap(round(LucideIcons.plus));
    await tester.pumpAndSettle();
    final row = tester.getRect(find.text('comments.actionFormat'));
    expect(row.left, greaterThanOrEqualTo(0));
    expect(row.right, lessThanOrEqualTo(390));
  });

  testWidgets('text swaps the microphone for send', (tester) async {
    await pump(tester);
    expect(named('record'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'Hi');
    await tester.pumpAndSettle();
    expect(named('record'), findsNothing);
    expect(named('send'), findsOneWidget);
  });

  testWidgets('a stopped recording waits to be heard before it is sent', (
    tester,
  ) async {
    await pump(tester);
    await record(tester);
    expect(round(LucideIcons.trash2), findsOneWidget);
    await stop(tester);

    expect(sent, isEmpty);
    expect(find.bySemanticsLabel('comments.voice.play'), findsOneWidget);

    await tester.tap(named('sendVoice'));
    await tester.pumpAndSettle();
    expect(sent, hasLength(1));
    expect(named('record'), findsOneWidget);
  });

  testWidgets('the bin discards a recording, running or stopped', (
    tester,
  ) async {
    await pump(tester);
    await record(tester);
    await tester.tap(round(LucideIcons.trash2));
    await tester.pumpAndSettle();
    expect(named('record'), findsOneWidget);

    await record(tester);
    await stop(tester);
    await tester.tap(round(LucideIcons.trash2));
    await tester.pumpAndSettle();
    expect(named('record'), findsOneWidget);
    expect(sent, isEmpty);
  });

  testWidgets('a recording discarded while it is being finished is not sent', (
    tester,
  ) async {
    held = Completer<void>();
    await pump(tester);
    await record(tester);
    await tester.tap(named('sendVoice'));
    await tester.pump();
    await tester.tap(round(LucideIcons.trash2));
    await tester.pump();
    held!.complete();
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    expect(named('record'), findsOneWidget);
  });

  testWidgets('closing the sheet mid-recording discards the audio', (
    tester,
  ) async {
    await pump(tester);
    await record(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(recorder.cancelled, isTrue);
    expect(recorder.disposed, isTrue);
  });

  testWidgets('a reply is named in the capsule and can be dropped', (
    tester,
  ) async {
    var dropped = 0;
    await pump(tester, replyingTo: 'Mara', onCancel: () => dropped++);
    final capsule = find
        .ancestor(
          of: find.byType(EditableText),
          matching: find.byType(GlassContainer),
        )
        .first;
    expect(
      find.descendant(of: capsule, matching: find.text('Looks calmer.')),
      findsOneWidget,
    );
    await tester.tap(find.bySemanticsLabel('common.cancel'));
    expect(dropped, 1);
  });

  testWidgets('an edit takes the full width and offers no attachment', (
    tester,
  ) async {
    var cancelled = 0;
    controller.text = 'Danke';
    await pump(tester, editing: true, onCancel: () => cancelled++);
    await tester.pumpAndSettle();
    expect(find.text('comments.editingComment'), findsOneWidget);
    final capsule = find
        .ancestor(
          of: find.byType(EditableText),
          matching: find.byType(GlassContainer),
        )
        .first;
    expect(tester.getSize(capsule).width, 390 - 24);
    expect(round(LucideIcons.check), findsOneWidget);
    await tester.tap(named('cancelEdit'));
    expect(cancelled, 1);
  });

  Future<void> openFormat(WidgetTester tester) async {
    await tester.tap(round(LucideIcons.plus));
    await tester.pumpAndSettle();
    await tester.tap(find.text('comments.actionFormat'));
    await tester.pumpAndSettle();
  }

  testWidgets('a reply is still named while its voice message is recorded', (
    tester,
  ) async {
    await pump(tester, replyingTo: 'Mara', onCancel: () {});
    await record(tester);
    expect(find.text('Looks calmer.'), findsOneWidget);
    await stop(tester);
    expect(find.text('Looks calmer.'), findsOneWidget);
  });

  testWidgets('says when it holds a voice message', (tester) async {
    final said = <bool>[];
    await pump(tester, onVoiceActive: said.add);
    await record(tester);
    await stop(tester);
    await tester.tap(round(LucideIcons.trash2));
    await tester.pumpAndSettle();
    expect(said.first, isFalse);
    expect(said, contains(true));
    expect(said.last, isFalse);
  });

  testWidgets('the hidden round button is out of reach', (tester) async {
    controller.text = 'Danke';
    await pump(tester, editing: true, onCancel: () {});
    await tester.pumpAndSettle();
    expect(named('attach'), findsNothing);
    final button = tester.element(
      find.byType(GlassButton, skipOffstage: false),
    );
    expect(
      button.findAncestorWidgetOfExactType<ExcludeFocus>()!.excluding,
      isTrue,
    );
  });

  testWidgets('an edit started over an open editor edits that comment', (
    tester,
  ) async {
    controller.text = 'Unrelated draft';
    await pump(tester);
    await openFormat(tester);

    controller.text = 'The old comment';
    await pump(tester, editing: true, onCancel: () {});
    await tester.pumpAndSettle();
    expect(find.byType(HinataEditor), findsNothing);
    expect(controller.text, 'The old comment');
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a formatted comment that did not go out stays in the editor', (
    tester,
  ) async {
    var answer = false;
    final docs = <String?>[];
    controller.text = 'Draft';
    await pump(
      tester,
      onSubmitText: (doc) async {
        docs.add(doc);
        return answer;
      },
    );
    await openFormat(tester);
    await tester.tap(named('send'));
    await tester.pumpAndSettle();
    expect(find.byType(HinataEditor), findsOneWidget);

    answer = true;
    await tester.tap(named('send'));
    await tester.pumpAndSettle();
    expect(find.byType(HinataEditor), findsNothing);
    expect(docs, hasLength(2));
    expect(docs.last, docs.first);
    expect(docs.last, contains('Draft'));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('formatting gives the draft back and reopens at once', (
    tester,
  ) async {
    controller.text = 'Draft';
    await pump(tester);
    Future<void> open() => openFormat(tester);

    await open();
    expect(find.byType(HinataEditor), findsOneWidget);
    await tester.tap(named('closeFormat'));
    await tester.pumpAndSettle();
    expect(controller.text, 'Draft');

    await open();
    expect(tester.takeException(), isNull);
    expect(find.byType(HinataEditor), findsOneWidget);
    await tester.tap(named('closeFormat'));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('every control in the capsule is at least 44 by 44', (
    tester,
  ) async {
    void check() {
      for (final e in find.byType(IconButton).evaluate()) {
        final size = e.size!;
        expect(size.width, greaterThanOrEqualTo(44));
        expect(size.height, greaterThanOrEqualTo(44));
      }
    }

    await pump(tester);
    check();
    expect(
      tester.getSize(find.byType(GlassButton)).shortestSide,
      greaterThanOrEqualTo(44),
    );
    await record(tester);
    check();
    await stop(tester);
    check();
  });

  testWidgets('nothing overflows on a small phone with text at 200 %', (
    tester,
  ) async {
    await pump(
      tester,
      size: const Size(320, 568),
      textScale: 2,
      replyingTo: 'Maximiliane Schwarzenberger',
      delivers: false,
    );
    expect(tester.takeException(), isNull);
    await tester.tap(round(LucideIcons.plus));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tapAt(const Offset(300, 20));
    await tester.pumpAndSettle();

    await record(tester);
    expect(tester.takeException(), isNull);
    await tester.tap(named('sendVoice'));
    await tester.pumpAndSettle();
    expect(find.text('comments.composer.voiceNotSent'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with reduced motion a new state is there at once', (
    tester,
  ) async {
    await pump(tester, reduceMotion: true);
    await tester.tap(named('record'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(named('stopRecording'), findsOneWidget);
    expect(find.byType(EditableText), findsNothing);
  });
}

/// A microphone that records two seconds of silence, without a device.
class _FakeRecorder implements VoiceRecorder {
  _FakeRecorder({this.held});

  /// Holds back [stop] until completed.
  final Completer<void>? held;
  bool cancelled = false;
  bool disposed = false;

  @override
  bool get isRecording => false;

  @override
  Stream<double> get liveAmplitude => const Stream.empty();

  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<bool> start() async => true;

  @override
  Future<VoiceRecording?> stop() async {
    await held?.future;
    return VoiceRecording(
      bytes: Uint8List.fromList(const [1, 2, 3]),
      mime: 'audio/mp4',
      durationMs: 2000,
      peaks: const [1, 2, 3],
    );
  }

  @override
  Future<void> cancel() async => cancelled = true;

  @override
  Future<void> dispose() async => disposed = true;
}
