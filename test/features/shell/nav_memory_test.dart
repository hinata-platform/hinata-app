import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/blocs/app_config_bloc.dart';
import 'package:hinata/core/blocs/view_preferences_cubit.dart';
import 'package:hinata/features/shell/nav_memory.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';

import '../../support/timer_surface_fakes.dart';
import '../absences/absence_test_support.dart' show FakeAppConfig;
import '../../support/view_preferences_fakes.dart';

/// The time and shift entries open on the page last looked at (HP-39); every
/// other entry goes where its route says.
void main() {
  late ViewPreferencesCubit prefs;

  setUp(() {
    HydratedBloc.storage = MemoryStorage();
    prefs = ViewPreferencesCubit(FakeViewPreferencesRepository());
  });

  tearDown(() => prefs.close());

  Future<BuildContext> host(
    WidgetTester tester, {
    bool withPrefs = true,
    bool timeModule = false,
  }) async {
    late BuildContext context;
    final probe = Builder(
      builder: (c) {
        context = c;
        return const SizedBox();
      },
    );
    final withConfig = timeModule
        ? BlocProvider<AppConfigBloc>(
            create: (_) => FakeAppConfig(),
            child: probe,
          )
        : probe;
    await tester.pumpWidget(
      withPrefs
          ? BlocProvider<ViewPreferencesCubit>.value(
              value: prefs,
              child: withConfig,
            )
          : withConfig,
    );
    return context;
  }

  testWidgets('the time entry opens the page last looked at', (tester) async {
    prefs.adopt({'time:view': 'calendar', 'shifts:view': 'events'});
    final context = await host(tester);

    expect(rememberedRoute(context, '/time'), '/time/calendar');
    expect(rememberedRoute(context, '/shifts'), '/shifts/events');
    expect(rememberedRoute(context, '/issues'), '/issues');
  });

  testWidgets('without a choice, or with one that may be gone, the entry '
      'keeps its route', (tester) async {
    final context = await host(tester);
    expect(rememberedRoute(context, '/time'), '/time');

    prefs.adopt({'time:view': 'approvals', 'shifts:view': 'nonsense'});
    expect(rememberedRoute(context, '/time'), '/time');
    expect(rememberedRoute(context, '/shifts'), '/shifts');
  });

  testWidgets('the reports are not a page the time entry opens on, and their '
      'own entry opens on the tab last picked', (tester) async {
    prefs.adopt({'time:view': 'reports', 'time:reportTab': 'budgets'});
    final context = await host(tester, timeModule: true);

    expect(rememberedRoute(context, '/time'), '/time');
    expect(rememberedRoute(context, '/reports'), '/time/reports?tab=budgets');
  });

  testWidgets('without the time module the reports entry keeps its page', (
    tester,
  ) async {
    prefs.adopt({'time:reportTab': 'budgets'});
    final context = await host(tester);

    expect(rememberedRoute(context, '/reports'), '/reports');
  });

  testWidgets('without the cubit nothing changes', (tester) async {
    final context = await host(tester, withPrefs: false);
    expect(rememberedRoute(context, '/time'), '/time');
  });
}
