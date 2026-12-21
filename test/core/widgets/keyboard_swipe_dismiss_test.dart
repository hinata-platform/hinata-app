import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/widgets/keyboard_swipe_dismiss.dart';
import 'package:hinata/features/sprint/modals/glass_modal.dart';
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

  group('in a bottom sheet', () {
    Future<void> open(WidgetTester tester, WoltModalType type) async {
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
                        for (var i = 0; i < 60; i++)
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

    testWidgets('an unguarded sheet would close with the draft in it', (
      tester,
    ) async {
      // What [KeyboardHoldsSheet] is for: without it this is the outcome.
      await open(tester, const WoltBottomSheetType());
      await swipe(tester, long);
      expect(find.text('Row 0'), findsNothing);
    });
  });
}
