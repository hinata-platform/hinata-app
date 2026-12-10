/// The period picker (HP-18): a day, a month or a year, or a run of any of
/// them, picked in one panel with a switch between the three.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/features/sprint/modals/glass_modal.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() => initializeDateFormatting());

  group('GlassPeriod', () {
    test('runs from the first day of its start to the last of its end', () {
      final months = GlassPeriod(
        unit: GlassPeriodUnit.month,
        start: DateTime(2024, 2, 17),
      );
      expect(months.from, DateTime(2024, 2));
      expect(months.to, DateTime(2024, 2, 29));
      expect(months.isSingle, isTrue);

      final years = GlassPeriod(
        unit: GlassPeriodUnit.year,
        start: DateTime(2023, 5, 5),
        end: DateTime(2025, 1, 1),
      );
      expect(years.from, DateTime(2023));
      expect(years.to, DateTime(2025, 12, 31));
    });

    test('names a single one and a run in the reader\'s language', () {
      expect(
        GlassPeriod(
          unit: GlassPeriodUnit.day,
          start: DateTime(2026, 3, 12),
        ).label('en'),
        'Mar 12, 2026',
      );
      expect(
        GlassPeriod(
          unit: GlassPeriodUnit.month,
          start: DateTime(2025, 3),
          end: DateTime(2026, 6),
        ).label('de'),
        'März 2025 – Juni 2026',
      );
      expect(
        GlassPeriod(
          unit: GlassPeriodUnit.year,
          start: DateTime(2023),
          end: DateTime(2026),
        ).label('en'),
        '2023 – 2026',
      );
    });
  });

  group('showGlassPeriodPicker', () {
    late GlassPeriod? picked;

    Future<void> open(
      WidgetTester tester, {
      GlassPeriod? initial,
      DateTime? lastDate,
      Size size = const Size(1200, 900),
    }) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      picked = null;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => picked = await showGlassPeriodPicker(
                  context,
                  title: 'Period',
                  firstDate: DateTime(1997),
                  lastDate: lastDate ?? DateTime(2026, 12, 10),
                  initial: initial,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    Future<void> apply(WidgetTester tester) async {
      await tester.tap(find.text('period.apply'));
      await tester.pumpAndSettle();
    }

    testWidgets('two months make a run of months', (tester) async {
      await open(tester);
      await tester.tap(find.text('period.unit.month'));
      await tester.pumpAndSettle();
      expect(find.text('2026'), findsOneWidget);

      await tester.tap(find.text('Jun'));
      await tester.pump();
      await tester.tap(find.text('Mar'));
      await tester.pumpAndSettle();
      await apply(tester);

      expect(
        picked,
        GlassPeriod(
          unit: GlassPeriodUnit.month,
          start: DateTime(2026, 3),
          end: DateTime(2026, 6),
        ),
      );
    });

    testWidgets('one year alone is a period of one year', (tester) async {
      await open(tester);
      await tester.tap(find.text('period.unit.year'));
      await tester.pumpAndSettle();
      expect(find.text('2015 – 2026'), findsOneWidget);

      await tester.tap(find.byTooltip('period.previousYears'));
      await tester.pumpAndSettle();
      expect(find.text('2003 – 2014'), findsOneWidget);
      await tester.tap(find.text('2010'));
      await tester.pumpAndSettle();
      await apply(tester);

      expect(
        picked,
        GlassPeriod(unit: GlassPeriodUnit.year, start: DateTime(2010)),
      );
    });

    testWidgets('nothing after the last date can be picked', (tester) async {
      await open(tester, lastDate: DateTime(2026, 11, 3));
      await tester.tap(find.text('period.unit.month'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Dec'));
      await tester.pumpAndSettle();
      final button = tester.widget<FilledButton>(
        find.ancestor(
          of: find.text('period.apply'),
          matching: find.byWidgetPredicate((w) => w is FilledButton),
        ),
      );
      expect(button.onPressed, isNull, reason: 'December is still ahead');
      expect(find.byTooltip('period.nextYear'), findsOneWidget);
      final next = tester.widget<IconButton>(
        find.ancestor(
          of: find.byTooltip('period.nextYear'),
          matching: find.byType(IconButton),
        ),
      );
      expect(next.onPressed, isNull, reason: 'no year after this one');
    });

    testWidgets('switching the unit carries the selection over', (
      tester,
    ) async {
      await open(
        tester,
        initial: GlassPeriod(
          unit: GlassPeriodUnit.day,
          start: DateTime(2026, 3, 3),
          end: DateTime(2026, 3, 17),
        ),
      );
      await tester.tap(find.text('period.unit.month'));
      await tester.pumpAndSettle();
      await apply(tester);

      expect(
        picked,
        GlassPeriod(unit: GlassPeriodUnit.month, start: DateTime(2026, 3)),
      );
    });

    testWidgets('a run of months becomes the days from first to last', (
      tester,
    ) async {
      await open(
        tester,
        initial: GlassPeriod(
          unit: GlassPeriodUnit.month,
          start: DateTime(2026, 3),
          end: DateTime(2026, 6),
        ),
      );
      await tester.tap(find.text('period.unit.day'));
      await tester.pumpAndSettle();
      await apply(tester);

      expect(
        picked,
        GlassPeriod(
          unit: GlassPeriodUnit.day,
          start: DateTime(2026, 3),
          end: DateTime(2026, 6, 30),
        ),
      );
    });

    testWidgets('this year in days ends today, not on New Year\'s Eve', (
      tester,
    ) async {
      await open(
        tester,
        initial: GlassPeriod(
          unit: GlassPeriodUnit.year,
          start: DateTime(2025),
          end: DateTime(2026),
        ),
      );
      await tester.tap(find.text('period.unit.day'));
      await tester.pumpAndSettle();
      await apply(tester);

      expect(picked?.to, DateTime(2026, 12, 10));
    });

    testWidgets('a screen reader can pick a month by its full name', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await open(tester);
      await tester.tap(find.text('period.unit.month'));
      await tester.pumpAndSettle();

      final march = find.bySemanticsLabel('March 2026');
      expect(march, findsOneWidget);
      expect(
        tester.getSemantics(march),
        isSemantics(isButton: true, hasTapAction: true, label: 'March 2026'),
      );
      tester.semantics.tap(find.semantics.byLabel('March 2026'));
      await tester.pumpAndSettle();
      await apply(tester);

      expect(
        picked,
        GlassPeriod(unit: GlassPeriodUnit.month, start: DateTime(2026, 3)),
      );
      semantics.dispose();
    });

    testWidgets('fits a phone without overflowing', (tester) async {
      await open(tester, size: const Size(360, 640));
      for (final unit in ['day', 'month', 'year']) {
        await tester.tap(find.text('period.unit.$unit'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    });
  });
}
