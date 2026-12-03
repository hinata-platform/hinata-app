import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/widgets/glass_split_button.dart';
import 'package:go_router/go_router.dart';
import 'package:hinata/core/blocs/time_policy_cubit.dart';
import 'package:hinata/core/models/time_policy_models.dart';
import 'package:hinata/core/repositories/time_repository.dart';
import 'package:hinata/core/widgets/glass_switch_chip.dart';
import 'package:hinata/features/time/time_views.dart';

import 'fake_time_policy_cubit.dart';
import '../../support/tooltip_finder.dart';

/// The menu under the app bar's title — where a phone keeps the switching that
/// a wide window shows as chips.
///
/// The rows render as i18n *keys* here, which is fine: what this is about is
/// which route it goes to and what it hands back, not what the words say.
void main() {
  const spans = {'week': 'time.calendar.week', 'month': 'time.calendar.month'};

  late List<String> visited;
  Object? answered;
  late Rect? anchor;

  setUp(() {
    visited = [];
    answered = null;
    anchor = const Rect.fromLTWH(20, 60, 90, 22);
  });

  Widget host(
    TimeView current, {
    TimePolicySnapshot policy = TimePolicySnapshot.none,
  }) {
    Widget page(BuildContext context, String route) {
      visited.add(route);
      return Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                answered = await showTimeViewMenu<String>(
                  context,
                  anchor: anchor,
                  current: current,
                  extras: [
                    for (final entry in spans.entries)
                      TimeMenuExtra(
                        value: entry.key,
                        label: entry.value,
                        icon: Icons.calendar_today,
                        selected: entry.key == 'week',
                        first: entry.key == 'week',
                      ),
                  ],
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
    }

    // The menu asks the rules which views exist, because one of them is
    // conditional: approvals are a view only while the operator has switched
    // them on. Stated here rather than fetched — what this file is about is the
    // routing, not a round trip. And the menu must *read* the cubit, never watch
    // it: listening from an onTap is an assertion failure in provider, which is
    // the failure this host caught the first time.
    return BlocProvider<TimePolicyCubit>.value(
      value: FakeTimePolicyCubit(policy, _NoTimeRepository()),
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        routerConfig: GoRouter(
          routes: [
            for (final view in TimeView.values)
              GoRoute(
                path: view.route,
                builder: (context, _) => page(context, view.route),
              ),
          ],
          initialLocation: current.route,
        ),
      ),
    );
  }

  testWidgets('it offers the unconditional views and the page\'s own rows', (
    tester,
  ) async {
    await tester.pumpWidget(host(TimeView.calendar));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    for (final view in TimeView.values) {
      expect(
        find.text(view.labelKey),
        // Approvals is a view only while the operator has switched them on, and
        // this host has not: a menu that offered a page the instance does not
        // have would be a dead end one tap away.
        view.requiresApprovals ? findsNothing : findsOneWidget,
      );
    }
    expect(find.text('time.calendar.week'), findsOneWidget);
    expect(find.text('time.calendar.month'), findsOneWidget);
  });

  testWidgets('and offers approvals once the operator switches them on', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        TimeView.calendar,
        policy: const TimePolicySnapshot(approvalsEnabled: true),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('time.view.approvals'), findsOneWidget);
  });

  testWidgets('picking the view you are on navigates nowhere', (tester) async {
    // Going anyway would rebuild the page and throw away the month it is
    // showing — and the calendar's month is state the router knows nothing
    // about.
    await tester.pumpWidget(host(TimeView.calendar));
    await tester.pumpAndSettle();
    final before = visited.length;

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('time.view.calendar'));
    await tester.pumpAndSettle();

    expect(visited.length, before);
    expect(answered, isNull);
  });

  testWidgets('picking another view goes to it, and answers nothing', (
    tester,
  ) async {
    await tester.pumpWidget(host(TimeView.calendar));
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('time.view.timesheet'));
    await tester.pumpAndSettle();

    expect(visited.last, TimeView.timesheet.route);
    expect(answered, isNull, reason: 'the menu did the navigating itself');
  });

  testWidgets('one of the page\'s own rows comes straight back, typed', (
    tester,
  ) async {
    await tester.pumpWidget(host(TimeView.calendar));
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('time.calendar.month'));
    await tester.pumpAndSettle();

    expect(answered, 'month');
  });

  testWidgets('with nothing to anchor to, nothing opens', (tester) async {
    // Null means the title is not on screen to measure. A popover pinned to the
    // top-left corner of the display is not a better answer than none.
    anchor = null;
    await tester.pumpWidget(host(TimeView.calendar));
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('time.view.timesheet'), findsNothing);
    expect(answered, isNull);
  });

  // --- the wide switcher (HIN-110) -------------------------------------------

  Widget switcher(double width) => MediaQuery(
    data: const MediaQueryData(size: Size(1440, 900)),
    child: BlocProvider<TimePolicyCubit>.value(
      value: FakeTimePolicyCubit(TimePolicySnapshot.none, _NoTimeRepository()),
      child: MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: const Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TimeViewSwitcher(current: TimeView.calendar),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('with room to spare, every view says its name', (tester) async {
    tester.view
      ..physicalSize = const Size(2400, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(switcher(2000));
    await tester.pumpAndSettle();

    for (final view in TimeView.values.where((v) => !v.requiresApprovals)) {
      expect(find.text(view.labelKey), findsOneWidget);
    }
  });

  testWidgets('short of room, only the one on screen keeps its name', (
    tester,
  ) async {
    await tester.pumpWidget(switcher(600));
    await tester.pumpAndSettle();

    expect(find.text('time.view.calendar'), findsOneWidget);
    // The others are glyphs, named by their tooltips rather than on screen.
    expect(find.text('time.view.timesheet'), findsNothing);
    expect(findTooltip('time.view.timesheet'), findsOneWidget);
  });

  // --- the wide head's one line (HIN-110) ------------------------------------

  /// The head on a wide window with [actions] beside the switcher.
  Widget head(List<Widget> actions) => MediaQuery(
    data: const MediaQueryData(size: Size(1440, 900)),
    child: BlocProvider<TimePolicyCubit>.value(
      value: FakeTimePolicyCubit(TimePolicySnapshot.none, _NoTimeRepository()),
      child: MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: TimeHead(current: TimeView.calendar, actions: actions),
          ),
        ),
      ),
    ),
  );

  void expectFlushWithSwitcher(WidgetTester tester, Finder buttons) {
    final bar = tester.getRect(find.byType(GlassSwitchBar));
    expect(buttons, findsWidgets);
    for (final element in buttons.evaluate()) {
      final rect = tester.getRect(find.byWidget(element.widget));
      expect(rect.top, moreOrLessEquals(bar.top), reason: 'top edges flush');
      expect(
        rect.bottom,
        moreOrLessEquals(bar.bottom),
        reason: 'bottom edges flush',
      );
    }
  }

  testWidgets(
    'the add button and its arrow stand exactly as tall as the switcher',
    (tester) async {
      // A desktop's compact density made the button 36 points tall beside a
      // 42-point pill, sitting on the pill's baseline.
      tester.view
        ..physicalSize = const Size(1440, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(head([TimeAddButton(onNewEntry: () {})]));
      await tester.pumpAndSettle();

      expect(tester.getSize(find.byType(GlassSwitchBar)).height, 42);
      expectFlushWithSwitcher(tester, find.byType(GlassSplitButton));
    },
    variant: const TargetPlatformVariant(<TargetPlatform>{
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.iOS,
    }),
  );

  testWidgets(
    'labelled buttons beside the switcher share its line too',
    (tester) async {
      tester.view
        ..physicalSize = const Size(1440, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        head([
          FilledButton(onPressed: () {}, child: const Text('primary')),
          OutlinedButton(onPressed: () {}, child: const Text('ghost')),
        ]),
      );
      await tester.pumpAndSettle();

      expectFlushWithSwitcher(tester, find.byType(FilledButton));
      expectFlushWithSwitcher(tester, find.byType(OutlinedButton));
    },
    variant: const TargetPlatformVariant(<TargetPlatform>{
      TargetPlatform.macOS,
      TargetPlatform.iOS,
    }),
  );
}

/// A repository nothing asks anything of. The fake cubit already holds the
/// answer; this is only what its constructor needs.
class _NoTimeRepository implements TimeRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not faked');
}
