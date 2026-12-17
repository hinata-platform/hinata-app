/// An issue in the issue list and on the watched page: the frosted card on a
/// phone, the frosted line of the wide table, and the glass menu both open.
library;

import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/models/work_models.dart';
import 'package:hinata/core/widgets/frosted_card.dart';
import 'package:hinata/features/issues/issue_card_menu.dart';
import 'package:hinata/features/issues/issues_screen.dart' show IssueRow;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart' as lg;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const issue = Issue(
    id: 'i1',
    projectId: 'p1',
    readableId: 'HIN-241',
    title: 'Name the provider behind a social sign-in in the audit log',
    state: 'IN_PROGRESS',
    priority: 'CRITICAL',
    type: 'BUG',
    subtaskCount: 4,
    subtaskDoneCount: 1,
  );

  Future<void> pump(
    WidgetTester tester, {
    bool table = false,
    bool selecting = false,
    bool selected = false,
    VoidCallback? onTap,
    VoidCallback? onSelect,
    List<IssueCardAction> actions = const [],
    double textScale = 1,
    double width = 390,
  }) async {
    tester.view
      ..physicalSize = Size(width, 844)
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
              child: IssueRow(
                issue: issue,
                table: table,
                assignee: 'Theo Hahn',
                selectionMode: selecting,
                selected: selected,
                onTap: onTap ?? () {},
                onToggleSelect: () {},
                onLongPress: onSelect,
                actions: actions,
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

  final options = find.byTooltip('issues.moreActions');

  testWidgets('shows the key, the title and the facts, and opens the issue', (
    tester,
  ) async {
    var opened = 0;
    await pump(tester, onTap: () => opened++);

    expect(find.byType(FrostedItem), findsOneWidget);
    expect(find.text('HIN-241'), findsOneWidget);
    expect(find.text(issue.title), findsOneWidget);
    expect(find.text('priority.critical'), findsOneWidget);
    expect(find.text('1/4'), findsOneWidget);

    await tester.tap(find.text(issue.title));
    expect(opened, 1);
  });

  testWidgets('the options button is a full 44 pt target', (tester) async {
    await pump(tester);

    final size = tester.getSize(options);
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(44));
  });

  testWidgets('the options open as the glass menu, not the issue', (
    tester,
  ) async {
    var opened = 0;
    var selected = 0;
    var extra = 0;
    await pump(
      tester,
      onTap: () => opened++,
      onSelect: () => selected++,
      actions: [
        IssueCardAction(
          label: 'issues.watch.stop',
          icon: LucideIcons.eyeOff,
          onSelected: () => extra++,
        ),
      ],
    );

    await tester.tap(options);
    await settle(tester);

    expect(find.byType(lg.GlassMenu), findsOneWidget);
    for (final key in [
      'issues.selection.select',
      'issues.watch.stop',
      'issues.copyLink',
    ]) {
      expect(find.text(key), findsOneWidget, reason: key);
    }
    expect(opened, 0);

    // "Select" is the long press, for anyone who cannot press and hold.
    await tester.tap(find.text('issues.selection.select'));
    await settle(tester);
    expect(selected, 1);
    expect(extra, 0);
    expect(find.byType(lg.GlassMenu), findsNothing);
  });

  testWidgets('a right click opens the same menu', (tester) async {
    await pump(tester, onSelect: () {});

    await tester.tap(find.text(issue.title), buttons: kSecondaryButton);
    await settle(tester);

    expect(find.text('issues.copyLink'), findsOneWidget);
    expect(find.text('issues.selection.select'), findsOneWidget);
  });

  testWidgets('while selecting, a tap ticks the card and no menu competes', (
    tester,
  ) async {
    await pump(tester, selecting: true, selected: true);

    expect(options, findsNothing);
    expect(find.byIcon(LucideIcons.check), findsOneWidget);
  });

  testWidgets('keeps its text whole at twice the text size', (tester) async {
    await pump(tester, textScale: 2);

    expect(tester.takeException(), isNull);
    expect(find.text(issue.title), findsOneWidget);
    final size = tester.getSize(options);
    expect(size.height, greaterThanOrEqualTo(44));
  });

  testWidgets('the wide line carries the options at its end', (tester) async {
    await pump(tester, table: true, width: 1200);

    expect(find.byType(FrostedItem), findsOneWidget);
    expect(
      tester.getCenter(options).dx,
      greaterThan(tester.getCenter(find.text('HIN-241')).dx),
    );
    expect(tester.getSize(options).height, greaterThanOrEqualTo(44));
  });
}
