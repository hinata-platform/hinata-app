/// The running sprint, one tap from the bar's ring: its name, goal, dates and
/// how far it has run, at any text size.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/models/work_models.dart';
import 'package:hinata/core/widgets/progress_ring_glyph.dart';
import 'package:hinata/features/sprint/widgets/sprint_info_panel.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final today = DateTime.now();
  final sprint = Sprint(
    id: 's1',
    name: 'Sprint 24 with a name long enough to run past a phone',
    goal: 'Board views v2 and the honey-amber redesign',
    startDate: today.subtract(const Duration(days: 2)),
    endDate: today.add(const Duration(days: 9)),
  );

  Future<void> pump(WidgetTester tester, {double textScale = 1}) async {
    tester.view
      ..physicalSize = const Size(320, 700)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(body: SprintInfoPanel(sprint: sprint)),
      ),
    );
  }

  testWidgets('shows the sprint, its goal and the day it is on', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text(sprint.name), findsOneWidget);
    expect(find.text(sprint.goal!), findsOneWidget);
    expect(find.text('sprint.info.day'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps its name to one line and fits twice the text size', (
    tester,
  ) async {
    await pump(tester, textScale: 2);

    final name = tester.widget<Text>(find.text(sprint.name));
    expect(name.maxLines, 1);
    expect(tester.takeException(), isNull);
  });

  test('the ring follows the days the sprint has run', () {
    // Day 3 of 12.
    expect(sprintRunProgress(sprint), closeTo(3 / 12, 1e-9));
    expect(sprintRunProgress(const Sprint(id: 's2', name: 'Undated')), 0);
  });

  testWidgets('the ring glyph paints at any fill without error', (
    tester,
  ) async {
    for (final value in [-1.0, 0.0, 0.4, 1.0, 2.0]) {
      await tester.pumpWidget(Center(child: ProgressRingGlyph(value: value)));
      expect(tester.takeException(), isNull);
    }
  });
}
