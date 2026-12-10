/// The glass dropdown, and the one thing about it that is not visual.
library;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/theme/app_theme.dart';
import 'package:hinata/core/widgets/glass_popup_menu.dart';
import 'package:hinata/features/search/search_tokens.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;
import 'package:lucide_icons_flutter/lucide_icons.dart';

void main() {
  Future<void> pumpMenu(
    WidgetTester tester, {
    required ValueChanged<bool> onOpenChanged,
    required ValueChanged<String> onSelected,
    MediaQueryData Function(MediaQueryData)? media,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: media == null
            ? null
            : (context, child) => MediaQuery(
                data: media(MediaQuery.of(context)),
                child: child!,
              ),
        home: Scaffold(
          body: Center(
            child: GlassPopupMenu<String>(
              onSelected: onSelected,
              onOpenChanged: onOpenChanged,
              items: const [
                GlassMenuItem<String>(
                  value: 'eins',
                  label: 'Eins',
                  checked: true,
                ),
                GlassMenuItem<String>(
                  value: 'zwei',
                  label: 'Zwei',
                  checked: false,
                ),
              ],
              child: const Text('trigger'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('reports when it is open, and when it is not', (tester) async {
    // What this is for: an anchor that shares the screen with something
    // floating of its own — the editor's selection overlay points at the same
    // words the menu opens over — and nothing else can know when to step
    // aside.
    final events = <bool>[];
    await pumpMenu(tester, onOpenChanged: events.add, onSelected: (_) {});

    await tester.tap(find.text('trigger'));
    await tester.pumpAndSettle();
    expect(events, [true]);

    await tester.tap(find.text('Zwei'));
    await tester.pumpAndSettle();
    expect(events, [true, false]);
  });

  testWidgets('reports the close even when nothing was chosen', (tester) async {
    // Dismissed on the barrier. Whatever stepped aside has to be told to come
    // back, or it never returns.
    final events = <bool>[];
    var picked = 0;
    await pumpMenu(
      tester,
      onOpenChanged: events.add,
      onSelected: (_) => picked++,
    );

    await tester.tap(find.text('trigger'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(events, [true, false]);
    expect(picked, 0);
  });

  testWidgets('a submenu row opens a card whose rows report their value', (
    tester,
  ) async {
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: GlassPopupMenu<String>(
              onSelected: (value) => picked = value,
              itemsBuilder: (_) => const [
                GlassMenuItem<String>(
                  value: '',
                  label: 'Export',
                  submenu: [
                    GlassMenuItem<String>(value: 'pdf', label: 'PDF'),
                    GlassMenuNote<String>(label: 'Nur lesen', caption: true),
                  ],
                ),
                GlassMenuItem<String>(value: 'clone', label: 'Clone'),
              ],
              child: const Text('trigger'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('trigger'));
    await tester.pumpAndSettle();
    expect(find.text('PDF'), findsNothing);

    // Choosing the row opens its card instead of answering.
    await tester.tap(find.text('Export'));
    await tester.pumpAndSettle();
    expect(picked, isNull);
    expect(find.text('PDF'), findsOneWidget);
    expect(find.text('Nur lesen'), findsOneWidget);

    await tester.tap(find.text('PDF'));
    await tester.pumpAndSettle();
    expect(picked, 'pdf');
    expect(find.text('PDF'), findsNothing);
  });

  testWidgets('the page takes taps again as soon as the menu starts closing', (
    tester,
  ) async {
    // The spring behind the menu runs on, sub-pixel, for most of a second
    // after the glass has folded back. The page must not wait for it.
    var pageTaps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Positioned(
                left: 0,
                bottom: 0,
                child: TextButton(
                  onPressed: () => pageTaps++,
                  child: const Text('page'),
                ),
              ),
              Positioned(
                right: 20,
                top: 20,
                child: GlassPopupMenu<String>(
                  onSelected: (_) {},
                  items: const [
                    GlassMenuItem<String>(value: 'a', label: 'Eins'),
                  ],
                  child: const Text('trigger'),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.text('trigger'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eins'));
    // The spring starts on the next frame; 200 ms on, the glass has passed the
    // point where the package drops its own dismiss barrier (about 150 ms),
    // and is still folding back.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tap(find.text('page'));
    expect(pageTaps, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('opens at its anchor under a notch, not a safe area lower', (
    tester,
  ) async {
    // An iPhone with a Dynamic Island: 59 pt of top inset, 34 pt at the
    // bottom. The package keeps the menu out of that inset itself; adding it
    // again pushed every menu 59 pt below the control that opened it.
    final dpr = tester.view.devicePixelRatio;
    tester.view.padding = FakeViewPadding(top: 59 * dpr, bottom: 34 * dpr);
    addTearDown(tester.view.resetPadding);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Positioned(
                right: 20,
                top: 74,
                child: GlassPopupMenu<String>(
                  onSelected: (_) {},
                  items: const [
                    GlassMenuItem<String>(value: 'a', label: 'Eins'),
                    GlassMenuItem<String>(value: 'b', label: 'Zwei'),
                  ],
                  child: const SizedBox(
                    width: 40,
                    height: 40,
                    child: Center(child: Text('trigger')),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.text('trigger'));
    await tester.pumpAndSettle();

    // The menu lies over the control it came from: its first row starts at
    // the anchor's top plus the menu's own inner padding.
    final firstRow = tester.getRect(find.text('Eins'));
    expect(firstRow.top, lessThan(74 + 40));
  });

  testWidgets('a mouse resting on a row lights it up', (tester) async {
    // The rows' own hover was a white wash, invisible on light glass: a mouse
    // moving down a menu got no feedback at all.
    await pumpMenu(tester, onOpenChanged: (_) {}, onSelected: (_) {});
    await tester.tap(find.text('trigger'));
    await tester.pumpAndSettle();

    final wash = SearchTokens.of(Brightness.light).rowHover;
    final lit = find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration! as BoxDecoration).color == wash,
    );
    expect(lit, findsNothing);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('Zwei')));
    await tester.pumpAndSettle();

    expect(lit, findsOneWidget);
    final row = tester.getRect(find.text('Zwei'));
    expect(tester.getRect(lit).top, lessThanOrEqualTo(row.top));
    expect(tester.getRect(lit).bottom, greaterThanOrEqualTo(row.bottom));
  });

  testWidgets(
    'a choice of one reads as radio buttons, the current one checked',
    (tester) async {
      // The check mark is drawn for sighted people. macOS VoiceOver reads no
      // selected state on any role, so the rows say it as checked radios, and
      // iOS, which reads a radio's selected trait, hears it as selected too.
      final handle = tester.ensureSemantics();
      await pumpMenu(tester, onOpenChanged: (_) {}, onSelected: (_) {});
      await tester.tap(find.text('trigger'));
      await tester.pumpAndSettle();

      final rows = {
        for (final e in find.byType(lg.GlassMenuItem).evaluate())
          (e.widget as lg.GlassMenuItem).title: e.widget as lg.GlassMenuItem,
      };
      expect(rows['Eins']!.semanticsChecked, isTrue);
      expect(rows['Eins']!.semanticsSelected, isTrue);
      expect(rows['Zwei']!.semanticsChecked, isFalse);
      expect(rows['Zwei']!.semanticsSelected, isFalse);

      expect(
        tester.getSemantics(find.text('Eins')),
        matchesSemantics(
          label: 'Eins',
          isChecked: true,
          hasCheckedState: true,
          isInMutuallyExclusiveGroup: true,
          isSelected: true,
          hasSelectedState: true,
          hasEnabledState: true,
          isEnabled: true,
          isFocusable: true,
          hasTapAction: true,
          hasFocusAction: true,
        ),
      );
      handle.dispose();
    },
  );

  testWidgets('a menu of actions keeps its buttons', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: GlassPopupMenu<String?>(
              onSelected: (_) {},
              items: const [
                GlassMenuItem<String?>(value: 'edit', label: 'Bearbeiten'),
                GlassMenuItem<String?>(value: 'delete', label: 'Löschen'),
              ],
              child: const Text('trigger'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('trigger'));
    await tester.pumpAndSettle();

    for (final e in find.byType(lg.GlassMenuItem).evaluate()) {
      final row = e.widget as lg.GlassMenuItem;
      expect(row.semanticsChecked, isNull);
      expect(row.semanticsSelected, isNull);
    }
  });

  testWidgets('a choice mixed with actions keeps the actions buttons', (
    tester,
  ) async {
    // The time menu: three views to choose from, a span that is on or off,
    // and a row that leaves for the focus view. Only the first two are
    // choices; the last must not read as an unchecked radio.
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: GlassPopupMenu<String>(
              onSelected: (_) {},
              items: const [
                GlassMenuItem<String>(
                  value: 'list',
                  label: 'Liste',
                  checked: true,
                ),
                GlassMenuItem<String>(
                  value: 'calendar',
                  label: 'Kalender',
                  checked: false,
                ),
                GlassMenuItem<String>(
                  value: 'week',
                  label: 'Woche',
                  checked: true,
                  dividerAbove: true,
                ),
                GlassMenuItem<String>(
                  value: 'focus',
                  label: 'Fokus',
                  dividerAbove: true,
                ),
              ],
              child: const Text('trigger'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('trigger'));
    await tester.pumpAndSettle();

    final rows = {
      for (final e in find.byType(lg.GlassMenuItem).evaluate())
        (e.widget as lg.GlassMenuItem).title: e.widget as lg.GlassMenuItem,
    };
    expect(rows['Liste']!.semanticsChecked, isTrue);
    expect(rows['Kalender']!.semanticsChecked, isFalse);
    expect(rows['Woche']!.semanticsChecked, isTrue);
    expect(rows['Fokus']!.semanticsChecked, isNull);
    expect(rows['Fokus']!.semanticsSelected, isNull);
    // Both chosen rows carry the one check mark, and nothing else does.
    expect(find.byIcon(LucideIcons.check), findsNWidgets(2));
    handle.dispose();
  });

  testWidgets('an option that is on or off stays a button, not a radio', (
    tester,
  ) async {
    // "Show events" in the calendar menu: ticked while on, but choosing it
    // turns no other row off, and choosing it again turns it off.
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: GlassPopupMenu<String>(
              onSelected: (_) {},
              items: const [
                GlassMenuItem<String>(
                  value: 'events',
                  label: 'Termine',
                  toggled: true,
                ),
                GlassMenuItem<String>(
                  value: 'short',
                  label: 'Nur unterbesetzte',
                  toggled: false,
                ),
              ],
              child: const Text('trigger'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('trigger'));
    await tester.pumpAndSettle();

    final rows = {
      for (final e in find.byType(lg.GlassMenuItem).evaluate())
        (e.widget as lg.GlassMenuItem).title: e.widget as lg.GlassMenuItem,
    };
    expect(rows['Termine']!.semanticsChecked, isNull);
    expect(rows['Termine']!.semanticsSelected, isTrue);
    expect(rows['Nur unterbesetzte']!.semanticsChecked, isNull);
    expect(rows['Nur unterbesetzte']!.semanticsSelected, isFalse);
    expect(
      tester.getSemantics(find.text('Termine')),
      isNot(matchesSemantics(isInMutuallyExclusiveGroup: true)),
    );
    expect(find.byIcon(LucideIcons.check), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a disabled option says why in its name', (tester) async {
    // A radio's value is its checked state, so the reason a row is greyed
    // out would go unread as a value; it joins the label instead.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: GlassPopupMenu<String>(
              onSelected: (_) {},
              items: const [
                GlassMenuItem<String>(
                  value: 'team',
                  label: 'Team',
                  checked: true,
                ),
                GlassMenuItem<String>(
                  value: 'private',
                  label: 'Privat',
                  checked: false,
                  enabled: false,
                  disabledReason: 'Nur für den Autor',
                ),
              ],
              child: const Text('trigger'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('trigger'));
    await tester.pumpAndSettle();

    final private = find
        .byType(lg.GlassMenuItem)
        .evaluate()
        .map((e) => e.widget as lg.GlassMenuItem)
        .singleWhere((row) => row.title == 'Privat');
    expect(private.semanticsChecked, isFalse);
    expect(private.semanticLabel, 'Privat, Nur für den Autor');
  });

  testWidgets('opens at once when animations are off', (tester) async {
    await pumpMenu(
      tester,
      onOpenChanged: (_) {},
      onSelected: (_) {},
      media: (m) => m.copyWith(disableAnimations: true),
    );
    await tester.tap(find.text('trigger'));
    await tester.pump();

    final menu = tester.widget<lg.GlassMenu>(find.byType(lg.GlassMenu));
    expect(menu.morphSpeed, lg.MorphSpeed.instant);
    await tester.pumpAndSettle();
  });

  testWidgets('morphs open otherwise, named and without an outline', (
    tester,
  ) async {
    await pumpMenu(tester, onOpenChanged: (_) {}, onSelected: (_) {});
    await tester.tap(find.text('trigger'));
    await tester.pumpAndSettle();

    final menu = tester.widget<lg.GlassMenu>(find.byType(lg.GlassMenu));
    expect(menu.morphSpeed, lg.MorphSpeed.normal);
    expect(menu.menuSemanticLabel, 'common.menu');
    expect(menu.border, isNull);
    expect(menu.opaqueColor, isNull);
  });

  testWidgets('Increase Contrast outlines the menu and makes it opaque', (
    tester,
  ) async {
    await pumpMenu(
      tester,
      onOpenChanged: (_) {},
      onSelected: (_) {},
      media: (m) => m.copyWith(highContrast: true),
    );
    await tester.tap(find.text('trigger'));
    await tester.pumpAndSettle();

    final menu = tester.widget<lg.GlassMenu>(find.byType(lg.GlassMenu));
    final tokens = SearchTokens.of(Brightness.light);
    expect(menu.border?.color, tokens.inkSoft);
    expect(menu.opaqueColor?.a, 1);
  });
  testWidgets('a long note in a submenu gets every line it wraps to', (
    tester,
  ) async {
    // HP-27: the watch submenu cut its hint and its empty roster off after
    // the second line. A note's row is measured before the menu opens, and
    // that measure has to use the style the text is drawn in: the theme's
    // body text, with its tracking, not whatever sits above the menu.
    const hint =
        'Du erhältst bereits Benachrichtigungen als Bearbeiterin oder '
        'Bearbeiter dieses Vorgangs';
    const empty = 'Noch niemand beobachtet diesen Vorgang';
    final theme = AppTheme.dark();
    await tester.pumpWidget(
      MaterialApp(
        // Wide tracking, so a measure that leaves it out comes up short in
        // the test font as it does in the app's own.
        theme: theme.copyWith(
          textTheme: theme.textTheme.copyWith(
            bodyMedium: theme.textTheme.bodyMedium!.copyWith(letterSpacing: 2),
          ),
        ),
        home: Scaffold(
          body: Center(
            child: GlassPopupMenu<String>(
              onSelected: (_) {},
              itemsBuilder: (_) => const [
                GlassMenuItem<String>(
                  value: '',
                  label: 'Beobachten',
                  submenu: [
                    GlassMenuItem<String>(value: 'start', label: 'Beginnen'),
                    GlassMenuNote<String>(
                      label: hint,
                      leading: Icon(LucideIcons.info, size: 13),
                      caption: true,
                    ),
                    GlassMenuNote<String>(
                      label: empty,
                      caption: true,
                      dividerAbove: true,
                    ),
                  ],
                ),
              ],
              child: const Text('trigger'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('trigger'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Beobachten'));
    await tester.pumpAndSettle();

    for (final label in [hint, empty]) {
      final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
      final needed = paragraph.getMinIntrinsicHeight(paragraph.size.width);
      expect(
        paragraph.size.height,
        moreOrLessEquals(needed, epsilon: 0.5),
        reason: '"$label" is cut off',
      );
      expect(
        paragraph.didExceedMaxLines,
        isFalse,
        reason: '"$label" ends in an ellipsis',
      );
    }
  });
}
