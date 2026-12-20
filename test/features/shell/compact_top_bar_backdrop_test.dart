/// The compact top bar's blur has to be painted under the floating glass.
///
/// The shell hoists all its floating glass into one backdrop group, which
/// reads the screen once, when the first member (the tab pill) paints. Glass
/// sees only what was painted before that read, so a blur drawn in the
/// overlay, next to the bar's buttons, is invisible to them: they refract
/// sharp, undimmed content through a blurred bar.
library;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hinata/core/blocs/app_config_bloc.dart';
import 'package:hinata/core/blocs/theme_cubit.dart';
import 'package:hinata/core/blocs/timer_cubit.dart';
import 'package:hinata/core/blocs/tint_cubit.dart';
import 'package:hinata/core/repositories/notification_repository.dart';
import 'package:hinata/core/repositories/time_repository.dart';
import 'package:hinata/core/widgets/edge_blur.dart';
import 'package:hinata/features/shell/app_shell.dart';
import 'package:hinata/features/shell/floating_nav.dart';
import 'package:hinata/features/shell/page_chrome.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fixed_app_config.dart';
import '../../support/timer_surface_fakes.dart';
import '../../support/tint_fakes.dart';

void main() {
  setUp(() => HydratedBloc.storage = MemoryStorage());

  Future<void> pumpShell(
    WidgetTester tester, {
    required String location,
    double dockedHeight = 0,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 47);
    tester.view.viewPadding = const FakeViewPadding(top: 47);
    addTearDown(tester.view.reset);

    final router = GoRouter(
      initialLocation: location,
      routes: [
        ShellRoute(
          builder: (context, state, child) => AppShell(child: child),
          routes: [
            GoRoute(
              path: '/issues',
              builder: (context, state) => PageChrome(
                bottom: dockedHeight > 0 ? const SizedBox.expand() : null,
                bottomHeight: dockedHeight,
                child: const SizedBox.expand(),
              ),
            ),
            GoRoute(
              path: '/issues/:id',
              builder: (context, state) => const SizedBox.expand(),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<NotificationRepository>(
            create: (_) => _NoNotifications(),
          ),
        ],
        child: MultiBlocProvider(
          providers: [
            BlocProvider(create: (_) => ThemeCubit()),
            BlocProvider(create: (_) => TintCubit(FakeTintAccountRepository())),
            BlocProvider<AppConfigBloc>(create: (_) => FixedAppConfig()),
            BlocProvider(
              create: (_) => TimerCubit(_NoTime(), storageId: 'test'),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  // The group's backdrop slot is wrapped in the package's opt-out, which the
  // package does not export; its name is the stable part.
  final backdrop = find.byWidgetPredicate(
    (w) => w.runtimeType.toString() == 'GlassBackdropGroupOptOut',
  );

  // The bar's blur is the one strongest at the top; the floating nav has its
  // own, strongest at the bottom.
  Finder blurFrom(ProgressiveBlurDirection direction) => find.byWidgetPredicate(
    (w) => w is ProgressiveBlur && w.direction == direction,
  );
  final blur = blurFrom(ProgressiveBlurDirection.topToBottom);
  final navBlur = blurFrom(ProgressiveBlurDirection.bottomToTop);

  testWidgets('the bar\'s blur is painted before the floating glass', (
    tester,
  ) async {
    await pumpShell(tester, location: '/issues');

    expect(blur, findsOneWidget);
    expect(find.descendant(of: backdrop, matching: blur), findsOneWidget);
    // Status bar plus the bar's own row.
    expect(tester.getSize(blur).height, 47 + 52);
    expect(tester.getTopLeft(blur).dy, 0);
  });

  testWidgets('the blur covers a docked toolbar too', (tester) async {
    await pumpShell(tester, location: '/issues', dockedHeight: 44);

    expect(find.descendant(of: backdrop, matching: blur), findsOneWidget);
    expect(tester.getSize(blur).height, 47 + 52 + 44);
  });

  testWidgets('the nav\'s blur rises from the bottom edge to mid-pill', (
    tester,
  ) async {
    await pumpShell(tester, location: '/issues');

    expect(find.descendant(of: backdrop, matching: navBlur), findsOneWidget);
    expect(tester.getBottomLeft(navBlur).dy, 844);
    expect(
      tester.getTopLeft(navBlur).dy,
      844 - floatingNavTopEdge(0) + kFloatingNavBarHeight / 2,
    );
    expect(
      tester.getTopLeft(navBlur).dy,
      moreOrLessEquals(
        tester.getCenter(find.byType(GlassTabBar)).dy,
        epsilon: 0.5,
      ),
    );
  });

  testWidgets('the short nav strip blurs less than the tall bar', (
    tester,
  ) async {
    await pumpShell(tester, location: '/issues');

    final bar = tester.widget<ProgressiveBlur>(blur);
    final nav = tester.widget<ProgressiveBlur>(navBlur);
    expect(nav.maxSigma, bottomEdgeBlurSigma(dark: false));
    expect(nav.maxSigma, lessThan(bar.maxSigma));
  });

  testWidgets('the bar and the nav blur share one copy of the screen', (
    tester,
  ) async {
    await pumpShell(tester, location: '/issues');

    final top = tester.widget<ProgressiveBlur>(blur);
    final bottom = tester.widget<ProgressiveBlur>(navBlur);
    expect(top.backdropKey, isNotNull);
    expect(bottom.backdropKey, same(top.backdropKey));
  });

  testWidgets('an immersive route draws no bar blur', (tester) async {
    await pumpShell(tester, location: '/issues/7');

    expect(find.byType(ProgressiveBlur), findsNothing);
  });
}

class _NoNotifications implements NotificationRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      Future<Never>.error(StateError('offline'));
}

class _NoTime implements TimeRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
