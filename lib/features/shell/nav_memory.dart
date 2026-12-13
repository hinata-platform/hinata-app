import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/blocs/app_config_bloc.dart';
import '../../core/blocs/view_preferences_cubit.dart';
import '../../core/view_preferences/view_choice.dart';
import '../../core/view_preferences/view_pref_keys.dart';
import '../shifts/shift_views.dart';
import '../time/reports/time_reports_screen.dart' show ReportTab;
import '../time/time_views.dart';
import 'shell_nav.dart';

/// Where a navigation entry leads (HP-39): a module with pages of its own
/// opens on the one the person last switched to, the reports on the tab they
/// last picked, every other entry where its route says. A link straight to
/// `/time` still shows the list; only the entry remembers.
String rememberedRoute(BuildContext context, String route) {
  final prefs = context.read<ViewPreferencesCubit?>()?.state;
  if (prefs == null) return route;
  if (route == TimeView.list.route) {
    return prefs
        .choice(ViewPrefKeys.timeView, _timeViews, TimeView.list)
        .route;
  }
  if (route == shiftsRoute) {
    return prefs
        .choice(ViewPrefKeys.shiftsView, ShiftsView.values, ShiftsView.mine)
        .route;
  }
  if (route == '/reports') {
    // Only where the reports are the time module's; otherwise `/reports`
    // is a page of its own, without tabs.
    final module =
        context.read<AppConfigBloc?>()?.state.meta?.advancedTimeTracking ??
        false;
    final tab = prefs.choice(
      ViewPrefKeys.timeReportTab,
      ReportTab.values,
      ReportTab.overview,
    );
    if (module && tab != ReportTab.overview) {
      return '${TimeView.reports.route}?tab=${tab.key}';
    }
  }
  return route;
}

/// The time module's pages the Time entry may open on. Not the approvals,
/// which come and go with the operator's switch, and not the reports, which
/// have an entry of their own.
final List<TimeView> _timeViews = [
  for (final view in TimeView.values)
    if (!view.requiresApprovals && view != TimeView.reports) view,
];

/// Remembers [view] as the page the Time entry opens on, when the person
/// switches to it inside the module. A link or a notification that lands on
/// a page is not a choice and goes through no switcher.
void rememberTimeView(BuildContext context, TimeView view) {
  if (!_timeViews.contains(view)) return;
  ViewChoice.write(
    context,
    key: ViewPrefKeys.timeView,
    value: view,
    fallback: TimeView.list,
  );
}

/// The same for the shift planning's pages.
void rememberShiftsView(BuildContext context, ShiftsView view) =>
    ViewChoice.write(
      context,
      key: ViewPrefKeys.shiftsView,
      value: view,
      fallback: ShiftsView.mine,
    );
