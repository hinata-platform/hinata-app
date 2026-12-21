import 'dart:ui' show GestureSettings;

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/lexical/hinata_editor.dart';
import 'package:hinata/core/lexical/hinata_editor_controller.dart';
import 'package:hinata/core/widgets/keyboard_swipe_dismiss.dart';
import 'package:hinata/features/sprint/modals/glass_modal.dart';
import 'package:lexical_editor_flutter/lexical_editor_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wolt_modal_sheet/wolt_modal_sheet.dart';

/// A 390 × 844 phone whose keyboard is 336 high, so its top edge is at 508.
const _edge = 508.0;

void main() {
  late FocusNode focus;
  late TextEditingController text;

  setUp(() {
    focus = FocusNode();
    text = TextEditingController();
  });
  tearDown(() {
    focus.dispose();
    text.dispose();
  });

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  void keyboard(WidgetTester tester, {required bool up}) =>
      tester.view.viewInsets = FakeViewPadding(bottom: up ? 844 - _edge : 0);

  Widget app(Widget home) => MaterialApp(
    builder: (_, child) => KeyboardSwipeDismiss(child: child!),
    home: home,
  );

  /// A thread with a composer docked above the keyboard.
  Future<void> pumpThread(WidgetTester tester) async {
    phone(tester);
    keyboard(tester, up: true);
    await tester.pumpWidget(
      app(
        Scaffold(
          body: Column(
            children: [
              Expanded(
                child: ListView.builder(
                  itemCount: 60,
                  itemBuilder: (_, i) =>
                      SizedBox(height: 48, child: Text('Row $i')),
                ),
              ),
              TextField(controller: text, focusNode: focus),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();
    expect(focus.hasFocus, isTrue);
  }

  /// Moves a finger along [path] in small steps, as a hand does.
  Future<void> swipe(
    WidgetTester tester,
    List<Offset> path, {
    Duration rest = Duration.zero,
    PointerDeviceKind kind = PointerDeviceKind.touch,
  }) async {
    final finger = await tester.createGesture(kind: kind);
    var now = Duration.zero;
    await finger.down(path.first, timeStamp: now);
    now += rest;
    for (var leg = 1; leg < path.length; leg++) {
      for (var step = 1; step <= 10; step++) {
        now += const Duration(milliseconds: 8);
        await finger.moveTo(
          Offset.lerp(path[leg - 1], path[leg], step / 10)!,
          timeStamp: now,
        );
        await tester.pump(const Duration(milliseconds: 8));
      }
    }
    await finger.up(timeStamp: now);
    await tester.pumpAndSettle();
  }

  group('a swipe', () {
    testWidgets('from the field down over the keyboard closes it', (
      tester,
    ) async {
      await pumpThread(tester);
      final field = tester.getCenter(find.byType(TextField));
      await swipe(tester, [field, field + const Offset(6, 90)]);
      expect(focus.hasFocus, isFalse);
    });

    testWidgets('from the thread down over the keyboard closes it', (
      tester,
    ) async {
      await pumpThread(tester);
      await swipe(tester, const [Offset(200, 240), Offset(200, _edge + 40)]);
      expect(focus.hasFocus, isFalse);
    });

    testWidgets('that goes up first and then down over it closes it', (
      tester,
    ) async {
      await pumpThread(tester);
      await swipe(tester, const [
        Offset(200, 400),
        Offset(200, 250),
        Offset(200, _edge + 30),
      ]);
      expect(focus.hasFocus, isFalse);
    });

    // Android lets the cursor follow a finger that drags in a focused field,
    // and a cursor that moves asks for the keyboard again.
    testWidgets(
      'from beside the cursor closes it, wherever the cursor goes',
      (tester) async {
        await pumpThread(tester);
        await tester.enterText(find.byType(TextField), 'Entwurf mit mehr Text');
        await tester.pump();
        final field = tester.getRect(find.byType(TextField));
        final start = Offset(field.left + 60, field.center.dy);
        await swipe(tester, [
          start,
          start + const Offset(4, 90),
          start + const Offset(120, 180),
        ]);
        expect(focus.hasFocus, isFalse);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.iOS,
      }),
    );

    // On Android a field that goes on following the finger moves its cursor
    // and with that raises the keyboard again, the moment it is gone.
    testWidgets('ends the touch for everything under the finger', (
      tester,
    ) async {
      phone(tester);
      keyboard(tester, up: true);
      var cancelled = 0;
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Listener(
              onPointerCancel: (_) => cancelled++,
              child: Column(
                children: [
                  const Spacer(),
                  TextField(controller: text, focusNode: focus),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
        ),
      );
      focus.requestFocus();
      await tester.pump();
      final field = tester.getCenter(find.byType(TextField));
      await swipe(tester, [field, field + const Offset(0, 120)]);
      expect(cancelled, 1);
      expect(focus.hasFocus, isFalse);
    });

    testWidgets('that keeps what was typed', (tester) async {
      await pumpThread(tester);
      await tester.enterText(find.byType(TextField), 'Entwurf');
      final field = tester.getCenter(find.byType(TextField));
      await swipe(tester, [field, field + const Offset(0, 90)]);
      expect(focus.hasFocus, isFalse);
      expect(text.text, 'Entwurf');
    });
  });

  group('the keyboard stays for', () {
    testWidgets('scrolling the thread above it, both ways', (tester) async {
      await pumpThread(tester);
      await swipe(tester, const [Offset(200, 420), Offset(200, 120)]);
      expect(find.text('Row 0'), findsNothing, reason: 'the thread scrolled');
      await swipe(tester, const [Offset(200, 120), Offset(200, 420)]);
      expect(focus.hasFocus, isTrue);
    });

    testWidgets('a sideways swipe that grazes it', (tester) async {
      await pumpThread(tester);
      await swipe(tester, const [Offset(40, 490), Offset(340, _edge + 24)]);
      expect(focus.hasFocus, isTrue);
    });

    testWidgets('a finger that rested first', (tester) async {
      await pumpThread(tester);
      await swipe(tester, const [
        Offset(200, 480),
        Offset(200, _edge + 60),
      ], rest: const Duration(milliseconds: 700));
      expect(focus.hasFocus, isTrue);
    });

    testWidgets('two fingers', (tester) async {
      await pumpThread(tester);
      final other = await tester.startGesture(const Offset(100, 200));
      await swipe(tester, const [Offset(200, 300), Offset(200, _edge + 60)]);
      expect(focus.hasFocus, isTrue);
      await other.up();
      await tester.pumpAndSettle();
      await swipe(tester, const [Offset(200, 300), Offset(200, _edge + 60)]);
      expect(focus.hasFocus, isFalse, reason: 'the next single one counts');
    });

    testWidgets('a mouse', (tester) async {
      await pumpThread(tester);
      // From inside the field: a click outside one always takes the focus.
      final field = tester.getCenter(find.byType(TextField));
      await swipe(tester, [
        field,
        field + const Offset(0, 90),
      ], kind: PointerDeviceKind.mouse);
      expect(focus.hasFocus, isTrue);
    });
  });

  group('the keyboard stays while the finger works on the text:', () {
    /// The field alone, right above the keyboard, with [value] in it.
    Future<EditableTextState> pumpField(
      WidgetTester tester,
      String value,
    ) async {
      phone(tester);
      keyboard(tester, up: true);
      text.text = value;
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Column(
              children: [
                const Spacer(),
                TextField(controller: text, focusNode: focus, maxLines: 3),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      );
      return tester.state<EditableTextState>(find.byType(EditableText));
    }

    Offset under(EditableTextState field, int offset) {
      final render = field.renderEditable;
      return render.localToGlobal(
        render.getLocalRectForCaret(TextPosition(offset: offset)).bottomCenter,
      );
    }

    testWidgets('dragging the cursor', (tester) async {
      final field = await pumpField(tester, 'eins zwei\ndrei vier\nfünf sechs');
      await tester.tapAt(under(field, 4) - const Offset(0, 8));
      await tester.pumpAndSettle();
      final before = text.selection;
      final caret = under(field, before.extentOffset);
      await swipe(tester, [
        caret + const Offset(0, 10),
        Offset(caret.dx, _edge + 40),
      ]);
      expect(text.selection, isNot(before), reason: 'the cursor moved');
      expect(focus.hasFocus, isTrue);
    });

    testWidgets('dragging the cursor of the rich editor', (tester) async {
      phone(tester);
      keyboard(tester, up: true);
      final doc = HinataEditorController();
      addTearDown(doc.dispose);
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Column(
              children: [
                const Spacer(),
                SizedBox(
                  height: 180,
                  child: HinataEditor(
                    controller: doc,
                    autofocus: true,
                    showToolbar: false,
                    framed: false,
                  ),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final node = FocusManager.instance.primaryFocus!;
      doc.editor.update(() {
        $getRoot().clear();
        for (final line in ['eins zwei drei', 'vier fünf sechs', 'sieben']) {
          $getRoot().append(
            $createParagraphNode()..append($createTextNode(line)),
          );
        }
      });
      await tester.pumpAndSettle();
      final editable = tester.state<LexicalEditableState>(
        find.byType(LexicalEditable),
      );
      await tester.tapAt(
        editable.editableBounds!.topLeft + const Offset(40, 12),
      );
      await tester.pumpAndSettle();
      final caret = editable.caretRect!;
      await swipe(tester, [
        caret.bottomCenter + const Offset(0, 10),
        Offset(caret.center.dx + 20, _edge + 30),
      ]);
      expect(editable.caretRect!.top, greaterThan(caret.top));
      expect(node.hasFocus, isTrue);
    });

    testWidgets('pulling the end of a selection', (tester) async {
      final field = await pumpField(tester, 'eins zwei');
      await tester.longPressAt(under(field, 7) - const Offset(0, 8));
      await tester.pumpAndSettle();
      expect(text.selection.isCollapsed, isFalse);
      final end = under(field, text.selection.end);
      await swipe(tester, [
        end + const Offset(4, 8),
        Offset(end.dx, _edge + 40),
      ]);
      expect(focus.hasFocus, isTrue);
    });
  });

  testWidgets('the shortcut bar of a hardware keyboard is no keyboard', (
    tester,
  ) async {
    await pumpThread(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 60);
    await tester.pump();
    await swipe(tester, const [Offset(200, 500), Offset(200, 820)]);
    expect(focus.hasFocus, isTrue);
  });

  group('in a bottom sheet', () {
    Future<void> open(
      WidgetTester tester,
      WoltModalType type, {
      int rows = 60,
    }) async {
      phone(tester);
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => WoltModalSheet.show<void>(
                context: context,
                modalTypeBuilder: (_) => type,
                pageListBuilder: (_) => [
                  WoltModalSheetPage(
                    resizeToAvoidBottomInset: false,
                    hasTopBarLayer: false,
                    stickyActionBar: Padding(
                      padding: const EdgeInsets.only(bottom: 348),
                      child: TextField(controller: text, focusNode: focus),
                    ),
                    child: Column(
                      children: [
                        for (var i = 0; i < rows; i++)
                          SizedBox(height: 48, child: Text('Row $i')),
                      ],
                    ),
                  ),
                ],
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      keyboard(tester, up: true);
      focus.requestFocus();
      await tester.pumpAndSettle();
    }

    const long = [Offset(200, 220), Offset(200, 830)];

    testWidgets('the swipe closes the keyboard and leaves the sheet', (
      tester,
    ) async {
      await open(tester, const GlassSheetType());
      final top = tester.getTopLeft(find.text('Row 0')).dy;

      await swipe(tester, long);
      expect(focus.hasFocus, isFalse);
      expect(find.text('Row 0'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Row 0')).dy, top);
    });

    testWidgets('from the field as well', (tester) async {
      await open(tester, const GlassSheetType());
      final field = tester.getCenter(find.byType(TextField));
      await swipe(tester, [field, Offset(field.dx, 840)]);
      expect(focus.hasFocus, isFalse);
      expect(find.text('Row 0'), findsOneWidget);
    });

    // Android hands the app a touch slop finer than Flutter's own, and the
    // sheet's detector goes by it. A tall sheet would only twitch and spring
    // back, a short one closes.
    for (final rows in [10, 60]) {
      testWidgets('with a fine touch slop, $rows rows', (tester) async {
        tester.view.gestureSettings = const GestureSettings(
          physicalTouchSlop: 8,
        );
        await open(tester, const GlassSheetType(), rows: rows);
        final row = find.text('Row 0');
        final top = tester.getTopLeft(row).dy;
        final field = tester.getCenter(find.byType(TextField));

        final finger = await tester.startGesture(field);
        for (var y = field.dy; y < 830; y += 12) {
          await finger.moveTo(Offset(field.dx, y));
          await tester.pump(const Duration(milliseconds: 8));
          expect(tester.getTopLeft(row).dy, top, reason: 'finger at $y');
        }
        await finger.up();
        await tester.pumpAndSettle();
        expect(row, findsOneWidget);
        expect(focus.hasFocus, isFalse);
      });
    }

    testWidgets('its head stays a handle', (tester) async {
      await open(tester, const GlassSheetType());
      final sheet = tester.getTopLeft(find.byType(KeyboardHoldsSheet));
      await swipe(tester, [
        sheet + const Offset(200, 20),
        const Offset(200, 840),
      ]);
      expect(find.text('Row 0'), findsNothing);
    });

    testWidgets('a picker with its search field on top stays too', (
      tester,
    ) async {
      phone(tester);
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showGlassBottomSheet<void>(
                context,
                builder: (_) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(controller: text, focusNode: focus),
                    const SizedBox(height: 220, child: Text('results')),
                  ],
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      keyboard(tester, up: true);
      focus.requestFocus();
      await tester.pumpAndSettle();

      final field = tester.getCenter(find.byType(TextField));
      await swipe(tester, [field, Offset(field.dx, 840)]);
      expect(focus.hasFocus, isFalse);
      expect(find.text('results'), findsOneWidget);
    });

    testWidgets('with the keyboard down the same swipe closes the sheet', (
      tester,
    ) async {
      await open(tester, const GlassSheetType());
      await swipe(tester, long);
      keyboard(tester, up: false);
      await tester.pumpAndSettle();
      await swipe(tester, long);
      expect(find.text('Row 0'), findsNothing);
    });

    testWidgets('an unguarded sheet would be dragged along', (tester) async {
      // What [KeyboardHoldsSheet] is for: without it this is the outcome.
      await open(tester, const WoltBottomSheetType());
      final row = find.text('Row 0');
      final top = tester.getTopLeft(row).dy;
      final finger = await tester.startGesture(long.first);
      for (var y = long.first.dy; y < _edge - 20; y += 12) {
        await finger.moveTo(Offset(long.first.dx, y));
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(tester.getTopLeft(row).dy, greaterThan(top + 100));
      await finger.up();
      await tester.pumpAndSettle();
    });
  });
}
