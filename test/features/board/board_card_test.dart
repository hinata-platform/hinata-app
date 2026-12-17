/// A board in the grid of boards, and the glass menu its corner opens.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/models/work_models.dart';
import 'package:hinata/core/widgets/frosted_card.dart';
import 'package:hinata/features/board/board_card.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;

void main() {
  const kanban = AgileBoard(
    id: 'b1',
    name: 'hinata',
    projectIds: ['p1', 'p2'],
  );

  Future<void> pump(
    WidgetTester tester, {
    AgileBoard board = kanban,
    bool canManage = true,
    VoidCallback? onOpen,
    double textScale = 1,
    double height = 150,
  }) async {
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
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              height: height,
              child: BoardCard(
                board: board,
                detail: 'hinata-platform, Website',
                canManage: canManage,
                onOpen: onOpen ?? () {},
              ),
            ),
          ),
        ),
      ),
    );
  }

  // The glass grows out of the button on a spring: let it run its frames.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 70));
    }
  }

  testWidgets('names the board, its kind and its projects, and opens it', (
    tester,
  ) async {
    var opened = 0;
    await pump(tester, onOpen: () => opened++);

    expect(find.byType(FrostedTile), findsOneWidget);
    expect(find.text('hinata'), findsOneWidget);
    expect(
      find.text('board.typeKanban · hinata-platform, Website'),
      findsOneWidget,
    );

    await tester.tap(find.text('hinata'));
    expect(opened, 1);
  });

  testWidgets('shows no options to someone who may not manage the board', (
    tester,
  ) async {
    await pump(tester, canManage: false);

    expect(find.byTooltip('board.manageBoard'), findsNothing);
  });

  testWidgets('the options button is a full 44 pt target', (tester) async {
    await pump(tester);

    final size = tester.getSize(find.byTooltip('board.manageBoard'));
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(44));
  });

  testWidgets('the options open as the glass menu, delete set apart', (
    tester,
  ) async {
    var opened = 0;
    await pump(tester, onOpen: () => opened++);

    await tester.tap(find.byTooltip('board.manageBoard'));
    await settle(tester);

    expect(find.byType(lg.GlassMenu), findsOneWidget);
    for (final key in [
      'board.renameBoard',
      'board.editProjects',
      'board.editColumns',
      'board.deleteBoard',
    ]) {
      expect(find.text(key), findsOneWidget, reason: key);
    }
    // The button is not the card: opening the menu does not open the board.
    expect(opened, 0);

    // Tapping outside closes it again without an action.
    await tester.tapAt(const Offset(380, 800));
    await settle(tester);
    expect(find.text('board.deleteBoard'), findsNothing);
  });

  testWidgets('keeps its text whole at twice the text size', (tester) async {
    // The grids grow a tile with the text: 150 pt at 1.0 become 195 at 2.0.
    await pump(tester, textScale: 2, height: 195);

    expect(tester.takeException(), isNull);
    expect(find.text('hinata'), findsOneWidget);
  });
}
