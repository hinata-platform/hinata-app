/// An issue on the Kanban and the Scrum board, and the glass menu its corner
/// opens: "Move to" for everyone who does not drag, and "Copy link".
library;

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/models/work_models.dart';
import 'package:hinata/core/widgets/frosted_card.dart';
import 'package:hinata/features/board/board_issue_card.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;
import 'package:lucide_icons_flutter/lucide_icons.dart';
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
    bool reduceMotion = false,
    TextDirection direction = TextDirection.ltr,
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
            disableAnimations: reduceMotion,
          ),
          child: Directionality(textDirection: direction, child: child!),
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

  group('with a mouse', () {
    final priority = find.byTooltip('priority.major');
    double opacity(WidgetTester tester) => tester
        .widget<AnimatedOpacity>(
          find.ancestor(of: options, matching: find.byType(AnimatedOpacity)),
        )
        .opacity;

    Future<TestGesture> mouse(WidgetTester tester) async {
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: const Offset(380, 800));
      addTearDown(gesture.removePointer);
      await tester.pumpAndSettle();
      return gesture;
    }

    testWidgets('keeps the "…" out of sight until the card is hovered', (
      tester,
    ) async {
      await pump(tester);
      final touchX = tester.getTopLeft(priority).dx;
      final gesture = await mouse(tester);

      // At rest the priority sits in the button's room at the trailing edge.
      expect(opacity(tester), 0);
      final restX = tester.getTopLeft(priority).dx;
      expect(restX - touchX, BoardIssueCard.cornerReserve);
      // Out of sight, the button is still there to reach and to read.
      expect(options, findsOneWidget);
      expect(tester.getSize(options).width, greaterThanOrEqualTo(44));

      await gesture.moveTo(tester.getCenter(find.text(issue.title)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      // On its way: by a transform, a frame at a time.
      final midX = tester.getTopLeft(priority).dx;
      expect(midX, lessThan(restX));
      expect(midX, greaterThan(touchX));
      await tester.pumpAndSettle();
      expect(opacity(tester), 1);
      expect(tester.getTopLeft(priority).dx, touchX);

      await gesture.moveTo(const Offset(380, 800));
      await tester.pumpAndSettle();
      expect(opacity(tester), 0);
      expect(tester.getTopLeft(priority).dx, restX);
    });

    testWidgets('shows the "…" while it has keyboard focus', (tester) async {
      await pump(tester);
      await mouse(tester);
      expect(opacity(tester), 0);

      Focus.of(
        tester.element(find.byIcon(LucideIcons.ellipsis)),
      ).requestFocus();
      await tester.pumpAndSettle();
      expect(opacity(tester), 1);
    });

    testWidgets('keeps the "…" in sight while its menu is open', (
      tester,
    ) async {
      await pump(tester);
      final gesture = await mouse(tester);
      await gesture.moveTo(tester.getCenter(find.text(issue.title)));
      await tester.pumpAndSettle();

      await tester.tap(options);
      await settle(tester);
      expect(find.byType(lg.GlassMenu), findsOneWidget);
      await gesture.moveTo(const Offset(380, 800));
      await settle(tester);
      expect(opacity(tester), 1);
    });

    testWidgets('moves without a slide under Reduce Motion', (tester) async {
      await pump(tester, reduceMotion: true);
      final touchX = tester.getTopLeft(priority).dx;
      final gesture = await mouse(tester);

      await gesture.moveTo(tester.getCenter(find.text(issue.title)));
      await tester.pump();
      expect(tester.getTopLeft(priority).dx, touchX);
      expect(opacity(tester), 1);
    });

    testWidgets('mirrors right to left', (tester) async {
      await pump(tester, direction: TextDirection.rtl);
      final touchX = tester.getTopLeft(priority).dx;
      await mouse(tester);

      // The trailing edge is on the left.
      expect(
        touchX - tester.getTopLeft(priority).dx,
        BoardIssueCard.cornerReserve,
      );
    });

    testWidgets('the carried copy sits at rest', (tester) async {
      await pump(tester, dragging: true);
      final gesture = await mouse(tester);
      await gesture.moveTo(tester.getCenter(find.text(issue.title)));
      await tester.pumpAndSettle();

      expect(options, findsNothing);
      expect(find.byType(AnimatedOpacity), findsNothing);
    });
  });

  testWidgets('without a mouse the "…" is always in sight', (tester) async {
    await pump(tester);

    expect(
      tester
          .widget<AnimatedOpacity>(
            find.ancestor(of: options, matching: find.byType(AnimatedOpacity)),
          )
          .opacity,
      1,
    );
  });
}
