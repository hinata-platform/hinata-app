/// An issue on the Kanban and the Scrum board, and the glass menu its corner
/// opens: "Move to" for everyone who does not drag, and "Copy link".
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/models/work_models.dart';
import 'package:hinata/core/widgets/frosted_card.dart';
import 'package:hinata/features/board/board_issue_card.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;
import 'package:material_ui/material_ui.dart';

void main() {
  const issue = Issue(
    id: 'i1',
    projectId: 'p1',
    readableId: 'HIN-238',
    title: 'Show board cards as frosted tiles with a glass options menu',
    state: 'IN_PROGRESS',
    priority: 'MAJOR',
    type: 'FEATURE',
    tags: ['design'],
    assigneeId: 'u1',
    storyPoints: 5,
  );

  Future<List<String>> pump(
    WidgetTester tester, {
    bool showPoints = false,
    bool dragging = false,
    VoidCallback? onOpen,
    double textScale = 1,
    bool highContrast = false,
  }) async {
    final moved = <String>[];
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    BoardMoveTarget column(String name, String state) => BoardMoveTarget(
      name: name,
      canAccept: (i) => i.state != state,
      move: (i) => moved.add(name),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            highContrast: highContrast,
          ),
          child: child!,
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 280,
              child: BoardIssueCard(
                issue: issue,
                glow: Colors.amber,
                assigneeName: 'Lea Hartmann',
                showPoints: showPoints,
                dragging: dragging,
                onOpen: onOpen ?? () {},
                moveTargets: [
                  column('To Do', 'TODO'),
                  column('In Progress', 'IN_PROGRESS'),
                  column('Done', 'DONE'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return moved;
  }

  // The glass grows out of the button on a spring: let it run its frames.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 70));
    }
  }

  final options = find.byTooltip('issues.moreActions');

  testWidgets('shows the key, the title and the labels, and opens the issue', (
    tester,
  ) async {
    var opened = 0;
    await pump(tester, onOpen: () => opened++);

    expect(find.byType(FrostedItem), findsOneWidget);
    expect(find.text('HIN-238'), findsOneWidget);
    expect(find.text(issue.title), findsOneWidget);
    expect(find.text('design'), findsOneWidget);
    // The priority is a glyph; its name is in the tooltip.
    expect(find.byTooltip('priority.major'), findsOneWidget);
    // Story points only on a Scrum board.
    expect(find.text('5'), findsNothing);

    await tester.tap(find.text(issue.title));
    expect(opened, 1);
  });

  testWidgets('shows the story points on a Scrum board', (tester) async {
    await pump(tester, showPoints: true);

    expect(find.text('5'), findsOneWidget);
  });

  testWidgets('glows in its column colour, and not under increased contrast', (
    tester,
  ) async {
    Gradient? glow() {
      final ink = tester.widget<Ink>(
        find.descendant(
          of: find.byType(FrostedItem),
          matching: find.byType(Ink),
        ),
      );
      return (ink.decoration as BoxDecoration?)?.gradient;
    }

    await pump(tester);
    expect(glow(), isA<LinearGradient>());
    expect((glow()! as LinearGradient).colors.first.a, greaterThan(0));
    expect((glow()! as LinearGradient).colors.last.a, 0);

    await pump(tester, highContrast: true);
    expect(glow(), isNull);
  });

  testWidgets('the options button is a full 44 pt target', (tester) async {
    await pump(tester);

    final size = tester.getSize(options);
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(44));
  });

  testWidgets('moves the card to another column from its glass menu', (
    tester,
  ) async {
    var opened = 0;
    final moved = await pump(tester, onOpen: () => opened++);

    await tester.tap(options);
    await settle(tester);

    expect(find.byType(lg.GlassMenu), findsOneWidget);
    expect(find.text('board.moveTo'), findsOneWidget);
    expect(find.text('issues.copyLink'), findsOneWidget);
    expect(opened, 0);

    await tester.tap(find.text('board.moveTo'));
    await settle(tester);
    // The column it sits in is no place to move it to.
    expect(find.text('To Do'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('In Progress'), findsNothing);

    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(moved, ['Done']);
    expect(find.byType(lg.GlassMenu), findsNothing);
  });

  testWidgets('the carried copy has no options to press', (tester) async {
    await pump(tester, dragging: true);

    expect(options, findsNothing);
    expect(find.text(issue.title), findsOneWidget);
  });

  testWidgets('keeps its text whole at twice the text size', (tester) async {
    await pump(tester, showPoints: true, textScale: 2);

    expect(tester.takeException(), isNull);
    expect(find.text(issue.title), findsOneWidget);
    expect(tester.getSize(options).height, greaterThanOrEqualTo(44));
  });
}
