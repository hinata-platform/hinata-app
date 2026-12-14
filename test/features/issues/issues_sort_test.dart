/// Ordering the issue list by its fields (HP-66): on a wide window by
/// clicking a column head, with an arrow only once somebody chose an order;
/// on a phone through the sort menu, which offers every field.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hinata/core/models/core_models.dart';
import 'package:hinata/core/models/work_models.dart';
import 'package:hinata/core/repositories/issue_repository.dart';
import 'package:hinata/core/repositories/project_repository.dart';
import 'package:hinata/core/repositories/user_repository.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:hinata/features/issues/issues_screen.dart';
import 'package:hinata/features/shell/page_chrome.dart';

final _issues = [
  for (var i = 1; i <= 6; i++)
    Issue(
      id: 'i$i',
      projectId: 'p1',
      readableId: 'MOB-$i',
      title: 'Issue number $i',
      state: 'OPEN',
    ),
];

void main() {
  late _RecordingIssueRepository repo;

  setUp(() => repo = _RecordingIssueRepository(_issues));

  Future<void> open(WidgetTester tester, {required double width}) async {
    tester.view
      ..physicalSize = Size(width, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final chrome = PageChromeController();
    await tester.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<IssueRepository>.value(value: repo),
          RepositoryProvider<ProjectRepository>.value(
            value: _FakeProjectRepository(),
          ),
          RepositoryProvider<UserRepository>.value(
            value: _FakeUserRepository(),
          ),
        ],
        // A router above it, because PageChrome publishes into the shell by
        // asking GoRouterState where it is.
        child: MaterialApp.router(
          routerConfig: GoRouter(
            initialLocation: '/issues',
            routes: [
              GoRoute(
                path: '/issues',
                builder: (_, _) => PageChromeScope(
                  controller: chrome,
                  // Draws what a phone's bar docks, as the shell does.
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
    );
    // Pumped by hand: the loaders spin for as long as they are on screen.
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Finder head(String field) => find.text('issues.column.$field'.toUpperCase());
  Finder arrows() => find.byWidgetPredicate(
    (w) =>
        w is Icon &&
        (w.icon == LucideIcons.arrowUp || w.icon == LucideIcons.arrowDown),
  );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('a wide table is ordered by its column heads', (tester) async {
    await open(tester, width: 1400);

    // The list's own order: no arrow anywhere, and no sort pill either.
    expect(repo.sorts.last, 'updated');
    expect(arrows(), findsNothing);
    expect(find.text('issues.sort.label'), findsNothing);
    expect(find.text('issues.columnChooser'), findsOneWidget);

    await tester.tap(head('priority'));
    await settle(tester);
    expect(repo.sorts.last, 'priority_asc');
    expect(find.byIcon(LucideIcons.arrowUp), findsOneWidget);

    await tester.tap(head('priority'));
    await settle(tester);
    expect(repo.sorts.last, 'priority_desc');
    expect(find.byIcon(LucideIcons.arrowDown), findsOneWidget);

    await tester.tap(head('priority'));
    await settle(tester);
    expect(repo.sorts.last, 'updated');
    expect(arrows(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a column head reads as a button that says how it sorts', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester, width: 1400);
    await tester.tap(head('due'));
    await settle(tester);

    expect(
      tester.getSemantics(
        find.ancestor(of: head('due'), matching: find.byType(Semantics)).first,
      ),
      matchesSemantics(
        isButton: true,
        hasTapAction: true,
        hasFocusAction: true,
        isFocusable: true,
        label: 'issues.column.due',
        value: 'table.sortedAscending',
        hint: 'table.sortHint',
      ),
    );
    semantics.dispose();
  });

  testWidgets('a column chosen in the menu joins the heads', (tester) async {
    await open(tester, width: 1400);
    expect(head('reporter'), findsNothing);

    await tester.tap(find.text('issues.columnChooser'));
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('issues.column.reporter').last);
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));

    expect(head('reporter'), findsOneWidget);
    await tester.tap(head('reporter'));
    await settle(tester);
    expect(repo.sorts.last, 'reporter_asc');
  });

  testWidgets('a phone sorts by any field from the menu', (tester) async {
    await open(tester, width: 390);

    await tester.tap(find.byTooltip('issues.sort.label').first);
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('issues.sort.standard'), findsOneWidget);
    for (final field in const [
      'key',
      'priority',
      'assignee',
      'due',
      'updated',
    ]) {
      expect(find.text('issues.column.$field'), findsOneWidget, reason: field);
    }

    await tester.tap(find.text('issues.column.priority'));
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(repo.sorts.last, 'priority_asc');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the phone menu scrolls to the fields past the screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 640);
    await open(tester, width: 390);
    tester.view.physicalSize = const Size(390, 640);
    await tester.pump();

    await tester.tap(find.byTooltip('issues.sort.label').first);
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    final updated = find.text('issues.column.updated');
    await tester.dragUntilVisible(
      updated,
      find.byType(Scrollable).last,
      const Offset(0, -120),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(updated);
    await settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(repo.sorts.last, 'updated_desc');
    expect(tester.takeException(), isNull);
  });
}

class _RecordingIssueRepository implements IssueRepository {
  _RecordingIssueRepository(this.all);

  final List<Issue> all;
  final List<String?> sorts = [];

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #issues) {
      sorts.add(invocation.namedArguments[#sort] as String?);
      return Future<({List<Issue> issues, int total})>.value((
        issues: all,
        total: all.length,
      ));
    }
    throw UnimplementedError('${invocation.memberName} is not faked');
  }
}

class _FakeProjectRepository implements ProjectRepository {
  @override
  Future<List<Project>> projects({
    bool archived = false,
    bool? template,
  }) async => const [Project(id: 'p1', key: 'MOB', name: 'Mobile App')];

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
