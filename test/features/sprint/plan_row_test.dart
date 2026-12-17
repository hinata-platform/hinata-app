/// A row of the backlog in sprint planning: a frosted line whose check box and
/// story points are full 44 pt targets, with its options on a long press.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/models/work_models.dart';
import 'package:hinata/core/widgets/frosted_card.dart';
import 'package:hinata/features/sprint/widgets/plan_row.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;
import 'package:material_ui/material_ui.dart';

void main() {
  const issue = Issue(
    id: 'i1',
    projectId: 'p1',
    readableId: 'HIN-230',
    title: 'Plan the rooms for the welcome week',
    state: 'TODO',
    storyPoints: 3,
  );

  Future<({List<String> calls})> pump(
    WidgetTester tester, {
    double textScale = 1,
    List<PlanMoveTarget> moveTargets = const [],
  }) async {
    final calls = <String>[];
    tester.view
      ..physicalSize = const Size(390, 844)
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
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: PlanRow(
                issue: issue,
                selected: false,
                onToggleSelect: () => calls.add('select'),
                onOpen: () => calls.add('open'),
                onEstimate: () => calls.add('estimate'),
                moveTargets: moveTargets,
                onMoveTo: (to) => calls.add('move:${to ?? 'backlog'}'),
              ),
            ),
          ),
        ),
      ),
    );
    return (calls: calls);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 70));
    }
  }

  testWidgets('opens on a tap; the check box and points act on their own', (
    tester,
  ) async {
    final (:calls) = await pump(tester);

    expect(find.byType(FrostedItem), findsOneWidget);
    await tester.tap(find.text(issue.title));
    await tester.tap(find.bySemanticsLabel('sprint.selectIssue'));
    await tester.tap(find.text('3'));
    expect(calls, ['open', 'select', 'estimate']);
  });

  testWidgets('the check box and the points are 44 pt targets', (tester) async {
    await pump(tester);

    for (final target in [
      find.bySemanticsLabel('sprint.selectIssue'),
      find.bySemanticsLabel('sprint.estimate.title'),
    ]) {
      final size = tester.getSize(target);
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
    }
  });

  testWidgets('a long press opens its options in the glass menu', (
    tester,
  ) async {
    final (:calls) = await pump(tester);

    await tester.longPress(find.text(issue.title));
    await settle(tester);

    expect(find.byType(lg.GlassMenu), findsOneWidget);
    expect(find.text('issues.copyLink'), findsOneWidget);
    await tester.tap(find.text('sprint.estimate.title'));
    await settle(tester);
    expect(calls, ['estimate']);
  });

  testWidgets('its menu moves it into a sprint, never where it already is', (
    tester,
  ) async {
    final (:calls) = await pump(
      tester,
      moveTargets: const [
        (sprintId: 's1', name: 'Sprint 1'),
        (sprintId: null, name: 'Backlog'),
      ],
    );

    await tester.longPress(find.text(issue.title));
    await settle(tester);
    await tester.tap(find.text('sprint.moveTo'));
    await settle(tester);

    // The issue sits in the backlog, so only the sprint is offered.
    expect(find.text('Backlog'), findsNothing);
    await tester.tap(find.text('Sprint 1'));
    await settle(tester);
    expect(calls, ['move:s1']);
  });

  testWidgets('keeps one line at twice the text size', (tester) async {
    await pump(tester, textScale: 2);

    expect(tester.takeException(), isNull);
  });
}
