/// Selecting several issues on the Issues page, and what can be done with them.
///
/// Pinned here: one deadline reaches the server for exactly the ticked issues,
/// counted the way their project counts, and the answer replaces the rows in
/// place; every layout can switch into selection without a long press, which
/// neither a mouse nor a screen reader does; and a phone is told about the
/// long press once, not on every visit.
///
/// Nothing asserts on translated copy: widget tests render raw i18n keys.
/// Never `pumpAndSettle`: the glass surfaces keep scheduling frames.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hinata/core/blocs/app_config_bloc.dart';
import 'package:hinata/core/events/issue_events.dart';
import 'package:hinata/core/models/core_models.dart';
import 'package:hinata/core/models/work_models.dart';
import 'package:hinata/core/repositories/issue_repository.dart';
import 'package:hinata/core/repositories/meta_repository.dart';
import 'package:hinata/core/repositories/project_repository.dart';
import 'package:hinata/core/repositories/user_repository.dart';
import 'package:hinata/core/storage/app_storage.dart';
import 'package:hinata/core/widgets/glass_bulk_bar.dart';
import 'package:hinata/core/widgets/glass_switch_chip.dart';
import 'package:hinata/core/widgets/hive_widgets.dart'
    show PageHead, stateLabel;
import 'package:hinata/features/issues/issues_screen.dart';
import 'package:hinata/features/shell/page_chrome.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _server = 'https://server.test';

List<Issue> get _issues => [
  for (var i = 1; i <= 5; i++)
    Issue(
      id: 'i$i',
      projectId: 'p1',
      readableId: 'MOB-$i',
      title: 'Issue number $i',
      state: 'OPEN',
    ),
];

/// The one project every issue sits in: it has an event date to count from and
/// counts in working days, overriding the organisation's calendar days.
final _project = Project(
  id: 'p1',
  key: 'MOB',
  name: 'Mobile App',
  eventDate: DateTime(2026, 12, 1),
  deadlineBasis: RelativeDateBasis.working,
  workflowStates: const [
    WorkflowState(id: 's1', name: 'OPEN', hue: 210),
    WorkflowState(id: 's2', name: 'DONE', hue: 140),
  ],
);

void main() {
  late _FakeIssueRepository issueRepo;

  setUp(() => issueRepo = _FakeIssueRepository(_issues));

  late PageChromeController chrome;

  Future<void> settle(WidgetTester tester, [int frames = 4]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(
    WidgetTester tester, {
    required double width,
    bool templates = true,
    AppStorage? storage,
    List<Issue>? issues,
    bool fieldOutside = false,
  }) async {
    if (issues != null) issueRepo = _FakeIssueRepository(issues);
    tester.view
      ..physicalSize = Size(width, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    chrome = PageChromeController();
    await tester.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<IssueRepository>.value(value: issueRepo),
          RepositoryProvider<ProjectRepository>.value(
            value: _FakeProjectRepository(),
          ),
          RepositoryProvider<UserRepository>.value(
            value: _FakeUserRepository(),
          ),
          if (storage != null)
            RepositoryProvider<AppStorage>.value(value: storage),
        ],
        child: BlocProvider<AppConfigBloc>.value(
          value: _FixedAppConfig(templates: templates),
          child: MaterialApp.router(
            routerConfig: GoRouter(
              initialLocation: '/issues',
              routes: [
                GoRoute(
                  path: '/issues',
                  builder: (_, _) => PageChromeScope(
                    controller: chrome,
                    // Draws what the phone's bar docks, the way the shell
                    // does, so the controls in it can be found and tapped.
                    child: Scaffold(
                      body: Column(
                        children: [
                          ListenableBuilder(
                            listenable: chrome,
                            builder: (_, _) => SizedBox(
                              height: chrome.bottomHeightFor('/issues'),
                              child: chrome.bottomFor('/issues'),
                            ),
                          ),
                          if (fieldOutside)
                            const TextField(key: ValueKey('outside')),
                          const Expanded(child: IssuesScreen()),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await settle(tester, 3);
  }

  /// Taps a labelled action of the bar. Raw i18n keys make the labels long
  /// enough for the strip to scroll, so the action is scrolled into view first.
  Future<void> tapBar(WidgetTester tester, String key) async {
    final label = find.descendant(
      of: find.byType(GlassBulkBar),
      matching: find.text(key),
    );
    await tester.ensureVisible(label);
    await settle(tester, 2);
    await tester.tap(label);
  }

  TextButton action(WidgetTester tester, String key) => tester.widget(
    find.ancestor(of: find.text(key), matching: find.byType(TextButton)),
  );

  group('bulk deadline', () {
    testWidgets('sends one rule for exactly the ticked issues', (tester) async {
      await open(tester, width: 1400);

      await tester.longPress(find.text('Issue number 1'));
      await settle(tester, 2);
      await tester.tap(find.text('Issue number 3'));
      await settle(tester, 2);

      await tapBar(tester, 'issues.bulkDeadline.action');
      await settle(tester);
      // One project and the module on: rules are offered.
      // The raw key in the test font is wider than the 300 px switch bar, so
      // its centre lies outside the chip; call the chip instead of tapping.
      tester
          .widget<GlassSwitchChip>(
            find.ancestor(
              of: find.text('issues.deadline.modeOffset'),
              matching: find.byType(GlassSwitchChip),
            ),
          )
          .onTap!();
      await settle(tester, 6);
      await tester.tap(find.text('common.apply'));
      await settle(tester);

      expect(issueRepo.bulkCalls, hasLength(1));
      final call = issueRepo.bulkCalls.single;
      expect(call.ids.toSet(), {'i1', 'i3'});
      expect(call.dueDate, isNull);
      expect(call.clear, isFalse);
      // Four weeks before is the editor's starting rule; the basis is the
      // project's working days, not the organisation's calendar days.
      expect(call.dueOffset?.amount, -4);
      expect(call.dueOffset?.unit, RelativeDateUnit.weeks);
      expect(call.dueOffset?.basis, RelativeDateBasis.working);

      // Done, and the selection stays, so another field can follow.
      expect(find.byType(GlassBulkBar), findsOneWidget);
      // Let the success toast run out.
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('swaps in the answered rows instead of reloading', (
      tester,
    ) async {
      final heard = <Object?>[];
      final sub = IssueEvents.instance.changes.listen(heard.add);
      addTearDown(sub.cancel);
      await open(tester, width: 1400);
      final loads = issueRepo.listCalls;

      await tester.longPress(find.text('Issue number 2'));
      await settle(tester, 2);
      await tapBar(tester, 'issues.bulkDeadline.action');
      await settle(tester);
      await tester.tap(find.text('common.clear'));
      await settle(tester);

      // The server answers with the renamed row, and that is what shows.
      expect(find.text('Issue number 2 (updated)'), findsOneWidget);
      // No trip back to page 0 for it.
      expect(issueRepo.listCalls, loads);
      // The other screens still hear of it, marked as this screen's own.
      expect(heard, hasLength(1));
      expect(heard.single, isNotNull);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('knows the project of a ticked row that a reload took away', (
      tester,
    ) async {
      await open(tester, width: 1400);

      await tester.longPress(find.text('Issue number 1'));
      await settle(tester, 2);
      // Something elsewhere changed the list, and the ticked row is gone from
      // the rows now loaded.
      issueRepo.all.removeAt(0);
      IssueEvents.instance.notifyChanged();
      await settle(tester, 3);
      expect(find.text('Issue number 1'), findsNothing);

      await tapBar(tester, 'issues.bulkDeadline.action');
      await settle(tester);
      // Still one project, so rules are still on offer.
      expect(find.text('issues.deadline.modeOffset'), findsOneWidget);
      await tester.tap(find.text('common.clear'));
      await settle(tester);
      expect(issueRepo.bulkCalls.single.ids, ['i1']);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('a new sort starts over without the old selection', (
      tester,
    ) async {
      // A phone: there the tools stay in the bar while selecting. A wide
      // window hands their row to the bulk bar.
      await open(tester, width: 390);

      await tester.longPress(find.text('Issue number 2'));
      await settle(tester, 2);
      IconButton status() => tester
          .widgetList<IconButton>(find.byType(IconButton))
          .firstWhere((b) => b.tooltip == 'issues.status');
      expect(status().onPressed, isNotNull);

      await tester.tap(find.byTooltip('issues.sort.label').first);
      // The menu's glass grows out of the chip on a spring before its rows
      // take a tap.
      await settle(tester, 8);
      await tester.tap(find.text('issues.column.created').last);
      await settle(tester);

      // What was ticked in the old order does not survive the new one.
      expect(find.byType(GlassBulkBar), findsNothing);
    });

    testWidgets('on a wide window the bar takes the tools row at the top', (
      tester,
    ) async {
      await open(tester, width: 1400);
      final tools = tester.getRect(find.text('issues.columnChooser'));

      await tester.longPress(find.text('Issue number 2'));
      await settle(tester, 4);

      final bar = tester.getRect(find.byType(GlassBulkBar));
      // Where the tools were, above the first row, not at the bottom edge.
      expect(bar.top, closeTo(tools.top, 12));
      expect(
        bar.bottom,
        lessThan(tester.getTopLeft(find.text('Issue number 1')).dy),
      );
      // The tools give way instead of sitting under the bar.
      expect(find.text('issues.columnChooser').hitTestable(), findsNothing);
      // And the list stays where it was.
      expect(tester.getRect(find.text('issues.columnChooser')), tools);
    });

    testWidgets('clears the deadline of every ticked issue', (tester) async {
      await open(tester, width: 1400);

      await tester.longPress(find.text('Issue number 2'));
      await settle(tester, 2);
      await tapBar(tester, 'issues.bulkDeadline.action');
      await settle(tester);
      await tester.tap(find.text('common.clear'));
      await settle(tester);

      expect(issueRepo.bulkCalls.single.ids, ['i2']);
      expect(issueRepo.bulkCalls.single.clear, isTrue);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('select all ticks every row on screen', (tester) async {
      await open(tester, width: 1400);

      await tester.longPress(find.text('Issue number 4'));
      await settle(tester, 2);
      await tapBar(tester, 'issues.selectAll');
      await settle(tester, 2);
      await tapBar(tester, 'issues.bulkDeadline.action');
      await settle(tester);
      await tester.tap(find.text('common.clear'));
      await settle(tester);

      expect(issueRepo.bulkCalls.single.ids.toSet(), {
        for (final issue in _issues) issue.id,
      });
      await tester.pump(const Duration(seconds: 10));
    });
  });

  group('head on a phone', () {
    testWidgets('leaves the title and "+" to the bar', (tester) async {
      await open(tester, width: 390);

      // The bar names the page; no second, larger title under it.
      expect(find.byType(PageHead), findsNothing);
      final add = chrome.actionsFor('/issues').single;
      expect(add.label, 'issues.new');
      expect(add.primary, isTrue);
      // The selection switch stands in the docked toolbar instead.
      expect(find.byTooltip('issues.selection.enter'), findsOneWidget);
    });
  });

  group('bulk bar on a phone', () {
    testWidgets('keeps every action on screen as an icon', (tester) async {
      await open(tester, width: 390);

      await tester.longPress(find.text('Issue number 1'));
      await settle(tester, 2);

      final screen =
          Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;
      for (final key in const [
        'issues.status',
        'issues.bulk.assignee',
        'issues.archive',
        'issues.bulk.more',
      ]) {
        final button = find.byTooltip(key);
        expect(button, findsOneWidget, reason: key);
        expect(screen.contains(tester.getCenter(button)), isTrue, reason: key);
      }

      // Everything else sits in the overflow, which opens as a sheet.
      await tester.tap(find.byTooltip('issues.bulk.more'));
      await settle(tester, 6);
      await tester.tap(find.text('issues.bulkDeadline.action').last);
      await settle(tester);
      await tester.tap(find.text('common.clear'));
      await settle(tester);

      expect(issueRepo.bulkCalls.single.ids, ['i1']);
      await tester.pump(const Duration(seconds: 10));
    });
  });

  group('bulk delete', () {
    testWidgets('deletes exactly the ticked issues after one confirmation', (
      tester,
    ) async {
      await open(tester, width: 1400);

      await tester.longPress(find.text('Issue number 1'));
      await settle(tester, 2);
      await tester.tap(find.text('Issue number 3'));
      await settle(tester, 2);
      await tapBar(tester, 'issues.bulkDelete.action');
      await settle(tester);

      // Nothing goes before the question is answered.
      expect(issueRepo.deleteCalls, isEmpty);
      await tester.tap(find.text('issues.bulkDelete.confirm'));
      await settle(tester);

      expect(issueRepo.deleteCalls.single, ['i1', 'i3']);
      expect(find.text('Issue number 1'), findsNothing);
      expect(find.text('Issue number 3'), findsNothing);
      expect(find.text('Issue number 2'), findsOneWidget);
      expect(find.byType(GlassBulkBar), findsNothing);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('a cancelled confirmation deletes nothing', (tester) async {
      await open(tester, width: 1400);

      await tester.longPress(find.text('Issue number 2'));
      await settle(tester, 2);
      await tapBar(tester, 'issues.bulkDelete.action');
      await settle(tester);
      await tester.tap(find.text('common.cancel').last);
      await settle(tester);

      expect(issueRepo.deleteCalls, isEmpty);
      expect(find.byType(GlassBulkBar), findsOneWidget);
    });
  });

  group('bulk archive', () {
    testWidgets('takes the rows out in place, and Undo puts them back there', (
      tester,
    ) async {
      await open(tester, width: 1400);
      final reads = issueRepo.listCalls;

      await tester.longPress(find.text('Issue number 2'));
      await settle(tester, 2);
      await tester.tap(find.text('Issue number 3'));
      await settle(tester, 2);
      await tapBar(tester, 'issues.archive');
      await settle(tester);

      expect(issueRepo.archiveCalls.single.ids, ['i2', 'i3']);
      expect(issueRepo.archiveCalls.single.archived, isTrue);
      // No question first, and no refetch: the rows leave where they are.
      expect(find.text('Issue number 2'), findsNothing);
      expect(find.text('Issue number 3'), findsNothing);
      expect(issueRepo.listCalls, reads);
      expect(find.byType(GlassBulkBar), findsNothing);

      await tester.tap(find.text('issues.bulk.undo'));
      await settle(tester);
      // Exactly what was switched, nothing cascading, and no refetch either.
      expect(issueRepo.archiveCalls.last.archived, isFalse);
      expect(issueRepo.archiveCalls.last.cascade, isFalse);
      expect(issueRepo.archiveCalls.last.ids, ['i2', 'i3']);
      expect(issueRepo.listCalls, reads);
      // Back between the rows they were taken from.
      final order = [
        for (final row in tester.widgetList<IssueRow>(find.byType(IssueRow)))
          row.issue.id,
      ];
      expect(order, ['i1', 'i2', 'i3', 'i4', 'i5']);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('a sub-task leaves with its parent', (tester) async {
      await open(
        tester,
        width: 1400,
        issues: [
          ..._issues,
          const Issue(
            id: 'c1',
            projectId: 'p1',
            readableId: 'MOB-9',
            title: 'Child of one',
            state: 'OPEN',
            type: 'SUBTASK',
            parentId: 'i1',
          ),
        ],
      );

      await tester.longPress(find.text('Issue number 1'));
      await settle(tester, 2);
      await tapBar(tester, 'issues.archive');
      await settle(tester);

      expect(find.text('Child of one'), findsNothing);
      expect(find.text('Issue number 2'), findsOneWidget);

      // Undo sends the sub-task apart, and it comes back with its parent.
      await tester.tap(find.text('issues.bulk.undo'));
      await settle(tester);
      expect(issueRepo.archiveCalls.last.ids, ['i1']);
      expect(issueRepo.archiveCalls.last.subtaskIds, ['c1']);
      expect(find.text('Child of one'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
    });
  });

  group('bulk fields', () {
    testWidgets(
      'sets one state on every ticked issue and keeps the selection',
      (tester) async {
        await open(tester, width: 1400);

        await tester.longPress(find.text('Issue number 1'));
        await settle(tester, 2);
        await tester.tap(find.text('Issue number 3'));
        await settle(tester, 2);
        await tapBar(tester, 'issues.status');
        await settle(tester, 8);
        await tester.tap(find.text(stateLabel('DONE')).last);
        await settle(tester);

        final call = issueRepo.updateCalls.single;
        expect(call.ids, ['i1', 'i3']);
        expect(call.state, 'DONE');
        expect(call.priority, isNull);
        expect(call.assigneeId, isNull);
        // Swapped in place, and still selected for the next change.
        expect(find.text('Issue number 1 (changed)'), findsOneWidget);
        expect(find.byType(GlassBulkBar), findsOneWidget);
        expect(find.text('issues.selectedCount'), findsOneWidget);
        await tester.pump(const Duration(seconds: 10));
      },
    );

    testWidgets('takes the assignee off every ticked issue', (tester) async {
      await open(tester, width: 1400);

      await tester.longPress(find.text('Issue number 2'));
      await settle(tester, 2);
      await tapBar(tester, 'issues.bulk.assignee');
      await settle(tester, 8);
      await tester.tap(find.text('issues.bulk.unassign').last);
      await settle(tester);

      expect(issueRepo.updateCalls.single.ids, ['i2']);
      expect(issueRepo.updateCalls.single.assigneeId, '');
      await tester.pump(const Duration(seconds: 10));
    });
  });

  group('delete rights', () {
    testWidgets('Delete is not offered where the caller may not delete', (
      tester,
    ) async {
      issueRepo.deletable = {};
      await open(tester, width: 1400);
      await tester.longPress(find.text('Issue number 1'));
      await settle(tester, 2);

      expect(find.text('issues.bulkDelete.action'), findsNothing);
      // Archive is everybody's.
      expect(find.text('issues.archive'), findsOneWidget);
    });

    testWidgets('Delete waits for a selection inside the allowed projects', (
      tester,
    ) async {
      issueRepo.deletable = {'elsewhere'};
      await open(tester, width: 1400);
      await tester.longPress(find.text('Issue number 1'));
      await settle(tester, 2);

      expect(action(tester, 'issues.bulkDelete.action').onPressed, isNull);
      // And says why, rather than greying out without a word.
      expect(find.byTooltip('issues.bulk.deleteNotAllowed'), findsOneWidget);
    });
  });

  group('keyboard and pointer', () {
    testWidgets('shift-click ticks every row between the two clicks', (
      tester,
    ) async {
      await open(tester, width: 1400);

      await tester.longPress(find.text('Issue number 1'));
      await settle(tester, 2);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tap(find.text('Issue number 4'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await settle(tester, 2);

      await tapBar(tester, 'issues.archive');
      await settle(tester);
      expect(issueRepo.archiveCalls.single.ids, ['i1', 'i2', 'i3', 'i4']);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('a ⌘-click ticks a row instead of opening it', (tester) async {
      await open(tester, width: 1400);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.tap(find.text('Issue number 2'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await settle(tester, 2);

      expect(find.byType(GlassBulkBar), findsOneWidget);
      expect(
        tester
            .widget<IssueRow>(
              find.ancestor(
                of: find.text('Issue number 2'),
                matching: find.byType(IssueRow),
              ),
            )
            .selected,
        isTrue,
      );
    });

    testWidgets('⌘A selects every row, Escape ends it, Delete asks first', (
      tester,
    ) async {
      await open(tester, width: 1400);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await settle(tester, 2);
      expect(find.byType(GlassBulkBar), findsOneWidget);
      expect(
        tester
            .widgetList<IssueRow>(find.byType(IssueRow))
            .where((r) => r.selected),
        hasLength(5),
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await settle(tester);
      expect(find.text('issues.bulkDelete.confirm'), findsOneWidget);
      expect(issueRepo.deleteCalls, isEmpty);
      await tester.tap(find.text('common.cancel').last);
      await settle(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester, 4);
      expect(find.byType(GlassBulkBar), findsNothing);
    });
  });

  group('phone overflow', () {
    testWidgets('offers select all before anything is ticked', (tester) async {
      await open(tester, width: 390);
      await tester.tap(find.byTooltip('issues.selection.enter').first);
      await settle(tester, 2);

      await tester.tap(find.byTooltip('issues.bulk.more'));
      await settle(tester, 6);
      // Nothing ticked: only what does not need a selection.
      expect(find.text('issues.bulkDeadline.action'), findsNothing);
      expect(find.text('issues.move.action'), findsNothing);
      await tester.tap(find.text('issues.selectAll').last);
      await settle(tester, 4);

      expect(
        tester
            .widgetList<IssueRow>(find.byType(IssueRow))
            .where((r) => r.selected),
        hasLength(5),
      );
    });
  });

  group('shortcuts stand aside', () {
    testWidgets('⌘A in a text field selects its text, not the issues', (
      tester,
    ) async {
      await open(tester, width: 1400, fieldOutside: true);
      await tester.enterText(find.byKey(const ValueKey('outside')), 'draft');
      await settle(tester, 2);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await settle(tester, 2);

      expect(find.byType(GlassBulkBar), findsNothing);
      // The field took both keys: its text was selected, then deleted.
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('outside')))
            .controller
            ?.text,
        anyOf(isNull, isEmpty),
      );
      expect(find.text('draft'), findsNothing);
    });
  });

  group('selection toggle', () {
    testWidgets('enters selection with nothing selected and stays there', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await open(tester, width: 1400);

      expect(find.byType(GlassBulkBar), findsNothing);
      expect(
        tester.getSemantics(find.byTooltip('issues.selection.enter')),
        isSemantics(hasToggledState: true, isToggled: false),
      );

      await tester.tap(find.byTooltip('issues.selection.enter'));
      await settle(tester, 2);

      expect(find.byType(GlassBulkBar), findsOneWidget);
      expect(
        tester.getSemantics(find.byTooltip('issues.selection.exit').first),
        isSemantics(hasToggledState: true, isToggled: true),
      );
      // Nothing ticked yet: the actions are there, and inert.
      expect(action(tester, 'issues.bulkDeadline.action').onPressed, isNull);
      expect(action(tester, 'issues.status').onPressed, isNull);
      expect(action(tester, 'issues.archive').onPressed, isNull);

      // Ticking and unticking a row does not end a mode somebody asked for.
      await tester.tap(find.text('Issue number 2'));
      await settle(tester, 2);
      expect(action(tester, 'issues.bulkDeadline.action').onPressed, isNotNull);
      await tester.tap(find.text('Issue number 2'));
      await settle(tester, 2);
      expect(find.byType(GlassBulkBar), findsOneWidget);

      // The same button leaves again. (The bar's ✕ shares its tooltip.)
      await tester.tap(find.byTooltip('issues.selection.exit').first);
      await settle(tester, 4);
      expect(find.byType(GlassBulkBar), findsNothing);
      semantics.dispose();
    });

    // 600: still the phone layout, and wide enough for the bar's raw i18n
    // keys, which run far longer than any real label.
    testWidgets('is offered on a phone too, for whoever cannot hold', (
      tester,
    ) async {
      await open(tester, width: 600);

      await tester.tap(find.byTooltip('issues.selection.enter'));
      await settle(tester, 2);
      expect(find.byType(GlassBulkBar), findsOneWidget);
    });

    testWidgets('a row offers "select" as a named action', (tester) async {
      await open(tester, width: 600);

      final rows = tester.widgetList<Semantics>(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.customSemanticsActions != null,
        ),
      );
      expect(rows, hasLength(_issues.length));
      final select = rows.first.properties.customSemanticsActions!;
      expect(select.keys.single.label, 'issues.selection.select');

      select.values.single();
      await settle(tester, 2);
      expect(find.byType(GlassBulkBar), findsOneWidget);
    });
  });

  group('phone tip', () {
    Future<AppStorage> storage([Map<String, Object> extra = const {}]) async {
      SharedPreferences.setMockInitialValues({
        'server_url': _server,
        'servers.v1': '[{"url":"$_server"}]',
        ...extra,
      });
      return AppStorage(
        await SharedPreferences.getInstance(),
        const FlutterSecureStorage(),
      );
    }

    testWidgets('shows once and stays away after "got it"', (tester) async {
      final store = await storage();
      await open(tester, width: 390, storage: store);

      expect(find.text('issues.multiSelectHint.text'), findsOneWidget);

      await tester.tap(find.text('issues.multiSelectHint.gotIt'));
      await settle(tester, 2);

      expect(find.text('issues.multiSelectHint.text'), findsNothing);
      expect(store.multiSelectHintSeen, isTrue);

      // The next visit to the page.
      await tester.pumpWidget(const SizedBox.shrink());
      await open(tester, width: 390, storage: store);
      expect(find.text('issues.multiSelectHint.text'), findsNothing);
    });

    testWidgets('can be activated from a screen reader', (tester) async {
      final semantics = tester.ensureSemantics();
      final store = await storage();
      await open(tester, width: 390, storage: store);

      expect(
        tester.getSemantics(find.text('issues.multiSelectHint.gotIt')),
        isSemantics(isButton: true, hasTapAction: true),
      );
      semantics.dispose();
    });

    testWidgets('is not shown where there is no row to press', (tester) async {
      await open(tester, width: 390, storage: await storage(), issues: []);

      expect(find.text('issues.multiSelectHint.text'), findsNothing);
    });

    testWidgets('is not shown on a wide window', (tester) async {
      await open(tester, width: 1400, storage: await storage());

      expect(find.text('issues.multiSelectHint.text'), findsNothing);
    });
  });
}

typedef _BulkCall = ({
  List<String> ids,
  DateTime? dueDate,
  RelativeDate? dueOffset,
  bool clear,
});

class _FakeIssueRepository implements IssueRepository {
  _FakeIssueRepository(this.all);

  final List<Issue> all;
  final List<_BulkCall> bulkCalls = [];
  final List<List<String>> deleteCalls = [];
  final List<
    ({List<String> ids, bool archived, bool cascade, List<String> subtaskIds})
  >
  archiveCalls = [];

  /// What the fake server holds archived, so an undo can bring it back.
  final List<Issue> archivedRows = [];
  final List<
    ({List<String> ids, String? state, String? priority, String? assigneeId})
  >
  updateCalls = [];

  /// The projects whose issues the caller may delete; the list reads it once.
  Set<String> deletable = {'p1'};

  /// How often the list was read, page 0 or later.
  int listCalls = 0;

  @override
  Future<List<Issue>> bulkSetDeadline(
    List<String> issueIds, {
    DateTime? dueDate,
    RelativeDate? dueOffset,
    bool clearDueDate = false,
  }) async {
    bulkCalls.add((
      ids: issueIds,
      dueDate: dueDate,
      dueOffset: dueOffset,
      clear: clearDueDate,
    ));
    return [
      for (final issue in all)
        if (issueIds.contains(issue.id))
          Issue(
            id: issue.id,
            projectId: issue.projectId,
            readableId: issue.readableId,
            title: '${issue.title} (updated)',
            state: issue.state,
          ),
    ];
  }

  @override
  Future<Set<String>> deletableProjectIds() async => deletable;

  @override
  Future<BulkArchiveResult> bulkArchive(
    List<String> issueIds, {
    bool archived = true,
    bool cascade = true,
    List<String>? subtaskIds,
  }) async {
    archiveCalls.add((
      ids: issueIds,
      archived: archived,
      cascade: cascade,
      subtaskIds: subtaskIds ?? const [],
    ));
    if (archived) {
      final children = [
        if (cascade)
          for (final i in all)
            if (i.isSubtask && issueIds.contains(i.parentId)) i.id,
      ];
      final toggled = [...issueIds, ...children];
      final named = [
        for (final i in all)
          if (issueIds.contains(i.id)) i,
      ];
      archivedRows.addAll(all.where((i) => toggled.contains(i.id)));
      all.removeWhere((i) => toggled.contains(i.id));
      return (issues: named, toggledIds: issueIds, toggledSubtaskIds: children);
    }
    final ids = {...issueIds, ...?subtaskIds};
    final back = [
      for (final i in archivedRows)
        if (ids.contains(i.id)) i,
    ];
    archivedRows.removeWhere((i) => ids.contains(i.id));
    all.addAll(back);
    return (
      issues: [
        for (final i in back)
          if (issueIds.contains(i.id)) i,
      ],
      toggledIds: issueIds,
      toggledSubtaskIds: subtaskIds ?? const <String>[],
    );
  }

  @override
  Future<List<Issue>> bulkUpdate(
    List<String> issueIds, {
    String? state,
    String? priority,
    String? assigneeId,
  }) async {
    updateCalls.add((
      ids: issueIds,
      state: state,
      priority: priority,
      assigneeId: assigneeId,
    ));
    return [
      for (final issue in all)
        if (issueIds.contains(issue.id))
          Issue(
            id: issue.id,
            projectId: issue.projectId,
            readableId: issue.readableId,
            title: '${issue.title} (changed)',
            state: state ?? issue.state,
            priority: priority ?? issue.priority,
          ),
    ];
  }

  @override
  Future<int> bulkDelete(List<String> issueIds) async {
    deleteCalls.add(issueIds);
    all.removeWhere((issue) => issueIds.contains(issue.id));
    return issueIds.length;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      switch (invocation.memberName) {
        #issues => () {
          listCalls++;
          return Future<({List<Issue> issues, int total})>.value((
            issues: [...all],
            total: all.length,
          ));
        }(),
        _ => throw UnimplementedError('${invocation.memberName} is not faked'),
      };
}

class _FakeProjectRepository implements ProjectRepository {
  @override
  Future<List<Project>> projects({
    bool archived = false,
    bool? template,
  }) async => [_project];

  @override
  Future<DateTime?> resolveOffset(
    String id, {
    required RelativeDate offset,
    DateTime? eventDate,
  }) async => DateTime(2026, 11, 3);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not faked');
}

class _FakeUserRepository implements UserRepository {
  @override
  Future<List<DirectoryUser>> users() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not faked');
}

/// One fixed answer about the server: project templates on or off, calendar
/// days as the organisation's default.
class _FixedAppConfig extends AppConfigBloc {
  _FixedAppConfig({required bool templates})
    : _fixed = AppConfigState(
        meta: ServerMeta(
          serverVersion: '1.0.0',
          minAppVersion: '1.0.0',
          setupCompleted: true,
          featureFlags: {PlatformFlags.projectTemplates: templates},
        ),
      ),
      super(repository: _UnusedMeta(), storage: _UnusedStorage());

  final AppConfigState _fixed;

  @override
  AppConfigState get state => _fixed;
}

class _UnusedMeta implements MetaRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _UnusedStorage implements AppStorage {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
