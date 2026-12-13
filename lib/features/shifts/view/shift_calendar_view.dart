import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/view_preferences/view_choice.dart';
import '../../../core/view_preferences/view_pref_keys.dart';
import '../../shell/nav_memory.dart';
import '../../../core/i18n/i18n.dart';
import '../../../core/models/shift_models.dart';
import '../../../core/repositories/project_repository.dart';
import '../../../core/repositories/shift_repository.dart';
import '../../../core/responsive/responsive.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_type.dart';
import '../../../core/theme/glass_chrome.dart' show GlassCircleButton;
import '../../../core/util/dates.dart' show addDays, weekStartFor;
import '../../../core/widgets/glass_filter_bar.dart'
    show GlassFilterPill, GlassPill, glassLabelWidths, kGlassControlHeight;
import '../../../core/widgets/glass_popup_menu.dart';
import '../../../core/widgets/glass_switch_chip.dart';
import '../../../core/widgets/hive_empty_state.dart';
import '../../../core/widgets/hive_loader.dart';
import '../../../core/widgets/hive_widgets.dart' show GhostButton;
import '../../../core/widgets/project_picker.dart';
import '../../../core/widgets/time_grid/time_day_dots.dart';
import '../../../core/widgets/time_grid/time_grid.dart';
import '../../../core/widgets/time_grid/time_grid_geometry.dart'
    show TimeGridMetrics;
import '../../../core/widgets/time_grid/time_grid_model.dart';
import '../../../core/widgets/time_grid/time_month_grid.dart';
import '../../../core/widgets/time_grid/time_month_layout.dart'
    show dayKey, monthKey;
import '../../../core/widgets/time_grid/time_week_strip.dart';
import '../../shell/page_chrome.dart';
import '../../sprint/modals/glass_modal.dart'
    show
        GlassToastKind,
        anchorRectOfContext,
        showGlassConfirm,
        showGlassOptions,
        showGlassToast;
import '../bloc/shift_calendar_cubit.dart';
import '../shift_texts.dart';
import '../shift_views.dart';
import '../shift_zones.dart';
import '../widgets/shift_visibility.dart';
import '../widgets/series_scope_dialog.dart';
import '../widgets/shift_editor.dart' show showShiftEditor;
import '../widgets/shift_event_editor.dart' show showShiftEventEditor;
import '../widgets/shift_plan_texts.dart';
import '../widgets/shift_sheet.dart';
import '../widgets/shifts_head.dart';

/// What the address of the calendar says: `?project=&span=&date=`.
@immutable
class ShiftCalendarQuery {
  const ShiftCalendarQuery({this.projectId, this.span, this.date});

  factory ShiftCalendarQuery.parse(Map<String, String> query) =>
      ShiftCalendarQuery(
        projectId: (query['project'] ?? '').isEmpty ? null : query['project'],
        span: query['span'] == null
            ? null
            : ShiftCalendarSpan.parse(query['span']),
        date: DateTime.tryParse(query['date'] ?? ''),
      );

  final String? projectId;
  final ShiftCalendarSpan? span;
  final DateTime? date;

  @override
  bool operator ==(Object other) =>
      other is ShiftCalendarQuery &&
      other.projectId == projectId &&
      other.span == span &&
      other.date == date;

  @override
  int get hashCode => Object.hash(projectId, span, date);
}

/// The address of [state], for the route.
String shiftCalendarLocation(ShiftCalendarState state) {
  final f = state.focused;
  String two(int v) => v.toString().padLeft(2, '0');
  return Uri(
    path: ShiftsView.calendar.route,
    queryParameters: {
      'project': ?state.projectId,
      'span': state.span.name,
      'date': '${f.year}-${two(f.month)}-${two(f.day)}',
    },
  ).toString();
}

/// `/shifts/calendar`: provides the calendar's cubit (HIN-160).
class ShiftCalendarPage extends StatelessWidget {
  const ShiftCalendarPage({super.key, this.query = const ShiftCalendarQuery()});

  final ShiftCalendarQuery query;

  @override
  Widget build(BuildContext context) {
    final projects = context.read<ProjectRepository>();
    return BlocProvider(
      create: (_) => ShiftCalendarCubit(
        context.read<ShiftRepository>(),
        focused: query.date ?? DateTime.now(),
        // The address's span, else the one the person last switched to
        // (HP-39), else the week.
        span:
            query.span ??
            ViewChoice.read(
              context,
              key: ViewPrefKeys.shiftsCalendarSpan,
              options: ShiftCalendarSpan.values,
              fallback: ShiftCalendarSpan.week,
            ),
        projectId: query.projectId,
        projectNameOf: (id) async => (await projects.project(id)).name,
      )..start(),
      child: Builder(
        builder: (context) => ShiftVisibilityRelay(
          onVisible: context.read<ShiftCalendarCubit>().setVisible,
          child: ShiftCalendarView(query: query),
        ),
      ),
    );
  }
}

/// A shift's project tint, stable for the project: the time calendar's
/// pastels, picked by the project rather than by the order it was seen in.
Color shiftTint(String projectId) {
  var hash = 0;
  for (final unit in projectId.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return AppColors.pastelFor(hash);
}

/// The calendar of shifts (HIN-160): a week of hours on a wide window, one day
/// of it under the week strip on a phone, or a month of marks. Own shifts carry
/// a check, shifts still short of people a warning triangle and "fehlt 1" in
/// their title; both when both. A planner moves a block by dragging it, which
/// asks first; the editor does the same with fields.
class ShiftCalendarView extends StatefulWidget {
  const ShiftCalendarView({
    super.key,
    this.query = const ShiftCalendarQuery(),
    this.now,
    this.deviceZone,
  });

  final ShiftCalendarQuery query;

  /// Injected in tests.
  final DateTime? now;

  /// The device's zone, injected in tests; read from the platform otherwise.
  final String? deviceZone;

  @override
  State<ShiftCalendarView> createState() => _ShiftCalendarViewState();
}

/// The page a phone's day pager opens on; days are counted from it.
const int _kOriginPage = 100000;

class _ShiftCalendarViewState extends State<ShiftCalendarView> {
  late final DateTime _origin;
  late final PageController _pager;
  int _jump = 0;

  /// The month the month view has scrolled to, at any width: the title, the
  /// month the arrows step from, and whether "Heute" shows.
  DateTime? _visibleMonth;

  /// The docked strip, held so the shell does not re-publish the chrome on
  /// every build (it compares the bar's bottom by identity).
  Widget? _dock;
  Object? _dockKey;
  String? _deviceZone;

  /// Where the last pointer went down, for the sheet to hang off a block.
  Offset? _lastPointer;

  final Map<Object, List<TimeGridLayer>> _layerMemo = {};
  final Map<int, List<DateTime>> _daysMemo = {};
  Object? _memoKey;

  ShiftCalendarCubit get _cubit => context.read<ShiftCalendarCubit>();

  /// Week or month as the person last switched it, kept on the account
  /// (HP-39). Only a switch is a choice: a day tapped in the month opens its
  /// week without changing what the next visit opens on.
  late final ViewChoice<ShiftCalendarSpan> _span;

  void _setSpan(ShiftCalendarSpan span) {
    _span.choose(span);
    _cubit.setSpan(span);
  }

  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _origin = _cubit.state.focused;
    _pager = PageController(initialPage: _kOriginPage);
    _span = ViewChoice.of(
      context,
      key: ViewPrefKeys.shiftsCalendarSpan,
      options: ShiftCalendarSpan.values,
      fallback: ShiftCalendarSpan.week,
      // A link that names its span keeps it, whatever another device chooses.
      onChanged: (span) {
        if (widget.query.span == null) _cubit.setSpan(span);
      },
    );
    _deviceZone = widget.deviceZone;
    if (_deviceZone == null) {
      unawaited(
        ShiftZones.deviceZone().then((zone) {
          if (mounted && zone != null) setState(() => _deviceZone = zone);
        }),
      );
    }
  }

  @override
  void didUpdateWidget(ShiftCalendarView old) {
    super.didUpdateWidget(old);
    final q = widget.query;
    if (q == old.query) return;
    // The address changed from outside (a link, the back button): follow it.
    final cubit = _cubit;
    if (q.projectId != cubit.state.projectId) cubit.setProject(q.projectId);
    if (q.span != null) cubit.setSpan(q.span!);
    if (q.date != null) cubit.focus(q.date!);
  }

  @override
  void dispose() {
    _pager.dispose();
    _span.dispose();
    super.dispose();
  }

  // --- the address ----------------------------------------------------------

  void _syncRoute(ShiftCalendarState state) {
    if (!PageChromeVisibility.of(context)) return;
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    final location = shiftCalendarLocation(state);
    if (router.state.uri.toString() == location) return;
    router.go(location);
  }

  // --- what the grid draws --------------------------------------------------

  void _checkMemo(ShiftCalendarState state) {
    final key = (
      state.revision,
      AppColors.themeKey,
      Localizations.localeOf(context),
      state.plannable.length,
    );
    if (_memoKey != key) {
      _memoKey = key;
      _layerMemo.clear();
    }
  }

  List<DateTime> _dayList(DateTime day) =>
      _daysMemo[dayKey(day)] ??= [DateTime(day.year, day.month, day.day)];

  List<DateTime> _weekOf(DateTime day) {
    final start = weekStartFor(context, day);
    return _daysMemo[-dayKey(start)] ??= [
      for (var i = 0; i < 7; i++) addDays(start, i),
    ];
  }

  List<TimeGridLayer> _layersFor(List<DateTime> days) {
    final state = _cubit.state;
    _checkMemo(state);
    final key = (dayKey(days.first), days.length);
    return _layerMemo[key] ??= _buildLayers(days, state);
  }

  List<TimeGridLayer> _buildLayers(
    List<DateTime> days,
    ShiftCalendarState state,
  ) {
    final cubit = _cubit;
    final others = <TimeGridItem>[];
    final short = <TimeGridItem>[];
    final mine = <TimeGridItem>[];
    final seen = <String>{};
    for (
      var d = addDays(days.first, -1);
      !d.isAfter(addDays(days.last, 1));
      d = addDays(d, 1)
    ) {
      for (final shift in cubit.shiftsOn(d)) {
        if (!seen.add(shift.id)) continue;
        final item = _item(shift, state);
        if (shift.mine) {
          mine.add(item);
        } else if (shift.isShort) {
          short.add(item);
        } else {
          others.add(item);
        }
      }
    }
    return [
      TimeGridLayer(id: 'others', items: others, edge: false),
      TimeGridLayer(
        id: 'understaffed',
        items: short,
        edge: false,
        glyph: LucideIcons.triangleAlert,
      ),
      TimeGridLayer(
        id: 'mine',
        items: mine,
        edge: false,
        glyph: LucideIcons.check,
      ),
    ];
  }

  TimeGridItem _item(Shift shift, ShiftCalendarState state) {
    final short = shift.isShort;
    return TimeGridItem(
      id: shift.id,
      start: shift.startsAt,
      end: shift.endsAt,
      title: short
          ? context.t(
              'shifts.calendar.blockMissing',
              count: shift.coverage.missing,
              variables: {'title': shift.title},
            )
          : shift.title,
      subtitle: shift.cancelled
          ? context.t('shifts.event.cancelled')
          : coverageFigure(context, shift.coverage),
      tint: shiftTint(shift.projectId),
      movable: state.canPlan(shift.projectId) && !shift.cancelled,
      data: shift,
      glyph: shift.mine && short ? LucideIcons.triangleAlert : null,
    );
  }

  /// The month marks a day from its counts; the week strip from the shifts
  /// it already holds.
  TimeDayDots? _dotsOn(DateTime day) {
    final cubit = _cubit;
    if (cubit.state.span == ShiftCalendarSpan.month) {
      final marks = cubit.marksOn(day);
      if (marks == null) return null;
      return _dots(
        dot: !cubit.state.understaffedOnly && marks.mine > 0,
        ring: marks.understaffed > 0,
      );
    }
    final shifts = cubit.shiftsOn(day);
    if (shifts.isEmpty) return null;
    final dot = shifts.any((s) => s.mine);
    final ring = shifts.any((s) => !s.mine && s.isShort);
    return _dots(dot: dot, ring: ring);
  }

  TimeDayDots? _dots({required bool dot, required bool ring}) {
    if (!dot && !ring) return null;
    return TimeDayDots(
      dot: dot,
      ring: ring,
      label: [
        if (dot) context.t('shifts.calendar.dotMine'),
        if (ring) context.t('shifts.calendar.dotOpen'),
      ].join(', '),
    );
  }

  // --- acting on it ---------------------------------------------------------

  Rect? get _pointerRect {
    final p = _lastPointer;
    return p == null ? null : Rect.fromCenter(center: p, width: 2, height: 2);
  }

  void _openShift(TimeGridItem item) {
    final shift = item.data;
    if (shift is! Shift) return;
    unawaited(
      showShiftSheet(
        context,
        shiftId: shift.id,
        anchorRect: _pointerRect,
        onOpenEvent: () =>
            context.push('${ShiftsView.events.route}/${shift.eventId}'),
      ),
    );
  }

  Future<void> _moved(TimeGridItem item, TimeGridSpan span) async {
    final shift = item.data;
    if (shift is! Shift) return;
    final message = context.t(
      'shifts.plan.move.message',
      variables: {
        'title': shift.title,
        'when':
            '${dayLabel(context, span.start)}, '
            '${spanLabel(context, span.start, span.end)}',
      },
    );
    final event = _cubit.eventOf(shift);
    ShiftScope? scope;
    if (event != null && event.inSeries) {
      // On an occurrence of a series the scope question is the confirmation.
      scope = await askSeriesScope(
        context,
        write: SeriesWrite.move,
        day: shift.startsLocal,
        recurrenceLabel: event.recurrenceLabel,
        note: message,
      );
      if (scope == null || !mounted) return;
    } else {
      final ok = await showGlassConfirm(
        context,
        icon: LucideIcons.move,
        title: context.t('shifts.plan.move.title'),
        message: message,
        confirmLabel: context.t('shifts.plan.move.confirm'),
        confirmIcon: LucideIcons.move,
      );
      if (ok != true || !mounted) return;
    }
    final outcome = await _cubit.move(
      shift,
      span.start,
      span.end,
      scope: scope,
    );
    if (!mounted) return;
    if (!outcome.ok) {
      showGlassToast(
        context,
        planErrorText(context, outcome.errorKey!),
        kind: GlassToastKind.error,
      );
      return;
    }
    final overlaps = overlapNotice(context, outcome.edit?.warnings ?? const []);
    showGlassToast(
      context,
      overlaps ?? context.t('shifts.plan.done.moved'),
      kind: overlaps == null ? GlassToastKind.success : GlassToastKind.warning,
    );
  }

  // --- planning on the calendar (HIN-166) ----------------------------------

  /// A span swept out, or double clicked, on empty canvas: the shift editor
  /// on the event it falls into, after a choice where that is not one.
  Future<void> _createFrom(TimeGridSpan span) async {
    // The grid reports the sweep while the pointer's release is still being
    // handed out; the listener above it records where that was right after.
    await Future<void>.value();
    if (!mounted) return;
    final anchor = _pointerRect;
    final target = await _cubit.resolveTarget(span.start, span.end);
    if (!mounted) return;
    await _place(target, anchor);
  }

  /// Puts a new shift where [target] says: straight into the editor on its
  /// one event, or through a choice between the events, or a new event.
  Future<void> _place(ShiftCreateTarget target, Rect? anchor) async {
    final only = target.only;
    if (only != null) return _openShiftEditor(only, target.spanFor(only));
    // The projects are named for the choice alone, so only now.
    await _cubit.nameProjects(target.events.map((event) => event.projectId));
    if (!mounted) return;
    final state = _cubit.state;
    final picked = await showGlassOptions<Object>(
      context,
      title: context.t('shifts.calendar.whichEvent'),
      anchorRect: anchor,
      options: [
        for (final event in target.events)
          (
            value: event,
            child: _ChoiceRow(
              icon: LucideIcons.calendarDays,
              title: event.title,
              subtitle: [
                ?state.projectNames[event.projectId],
                spanLabel(context, event.startsAt, event.endsAt),
              ].join(' · '),
            ),
          ),
        (
          value: const _NewEventChoice(),
          child: _ChoiceRow(
            icon: LucideIcons.calendarPlus,
            title: context.t('shifts.calendar.newEventAt'),
            subtitle: spanLabel(context, target.start, target.end),
          ),
        ),
      ],
    );
    if (!mounted || picked == null) return;
    if (picked is ShiftEventSummary) {
      return _openShiftEditor(picked, target.spanFor(picked));
    }
    await _newEventThenShift((start: target.start, end: target.end));
  }

  /// The shift editor on [event] with [span], turned into the event's own
  /// wall clock: the calendar draws on the device's.
  Future<void> _openShiftEditor(
    ShiftEventSummary event,
    TimeGridSpan span,
  ) async {
    final zone = event.timezone;
    if (zone != null && zone != _deviceZone) await ShiftZones.ensureLoaded();
    if (!mounted) return;
    await showShiftEditor(
      context,
      event: event,
      wallSpan: (
        start: ShiftZones.toWall(span.start, zone, _deviceZone),
        end: ShiftZones.toWall(span.end, zone, _deviceZone),
      ),
    );
  }

  /// "Neues Event mit dieser Zeit": the event editor on [span], and once the
  /// event is saved, its first shift with the same time.
  Future<void> _newEventThenShift(TimeGridSpan span) async {
    final saved = await _newEvent(span: span);
    if (saved == null || !mounted) return;
    await _openShiftEditor(saved, span);
  }

  /// The event editor for a new event, narrowed to the calendar's project
  /// when it is one the caller plans. Resolves to the event saved.
  /// [span] is on the device's clock, as the calendar draws.
  Future<ShiftEventSummary?> _newEvent({
    DateTime? day,
    TimeGridSpan? span,
  }) async {
    final cubit = _cubit;
    final state = cubit.state;
    final plannable = state.plannableInScope;
    final saved = await showShiftEventEditor(
      context,
      projectId: state.projectId != null && plannable.contains(state.projectId)
          ? state.projectId
          : null,
      projectName: state.projectName,
      plannable: plannable,
      day: day,
      deviceSpan: span,
    );
    if (saved == null || !mounted) return null;
    final event = saved.event?.summary;
    if (event != null) {
      cubit.adoptEvent(event);
      return event;
    }
    // A new series answers with the series: its first occurrence is read.
    final id = saved.eventId;
    return id == null ? null : cubit.readEvent(id);
  }

  /// The "+" of the week, the day and the month, and a day's menu: a new
  /// event, or a shift on [day] (the day in focus without one) at the next
  /// full hour for an hour, placed like a sweep. The way to plan without
  /// dragging, for a keyboard and a screen reader.
  Future<void> _addMenu(Rect? anchor, {DateTime? day}) async {
    final picked = await showGlassOptions<String>(
      context,
      title: context.t('shifts.calendar.add'),
      anchorRect: anchor,
      options: [
        (
          value: 'event',
          child: _ChoiceRow(
            icon: LucideIcons.calendarPlus,
            title: context.t('shifts.calendar.newEvent'),
          ),
        ),
        (
          value: 'shift',
          child: _ChoiceRow(
            icon: LucideIcons.clockPlus,
            title: context.t('shifts.calendar.newShift'),
          ),
        ),
      ],
    );
    if (picked == null || !mounted) return;
    final on = day ?? _cubit.state.focused;
    if (picked == 'event') {
      await _newEvent(day: on);
      return;
    }
    if (_cubit.state.span == ShiftCalendarSpan.month) {
      // The month holds counts, not events: the shift is planned in the day,
      // which opens with its shifts and events.
      await _cubit.openDayHeld(on);
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) => _jumpPager(on));
    }
    // Today the next full hour; any other day 9:00. "Next full hour" on a
    // later day read the clock of now, and at 21:55 offered a shift at 22:00.
    final hour = dayKey(on) == dayKey(_now) ? (_now.hour + 1).clamp(0, 23) : 9;
    final start = DateTime(on.year, on.month, on.day, hour);
    final target = await _cubit.resolveTarget(
      start,
      start.add(const Duration(hours: 1)),
      wholeDay: true,
    );
    if (!mounted) return;
    await _place(target, anchor);
  }

  Future<void> _pickProject(Rect? anchor) async {
    if (anchor == null) return;
    final cubit = _cubit;
    if (cubit.state.projectId != null) {
      final choice = await showGlassMenu<String>(
        context: context,
        anchorRect: anchor,
        items: [
          GlassMenuItem(
            value: 'all',
            label: context.t('shifts.events.allProjects'),
            leading: Icon(
              LucideIcons.layers,
              size: 16,
              color: AppColors.inkSoft,
            ),
          ),
          GlassMenuItem(
            value: 'pick',
            label: context.t('shifts.events.pickProject'),
            leading: Icon(
              LucideIcons.folder,
              size: 16,
              color: AppColors.inkSoft,
            ),
          ),
        ],
      );
      if (choice == null || !mounted) return;
      if (choice == 'all') return cubit.setProject(null);
    }
    if (!mounted) return;
    final picked = await showProjectPicker(
      context,
      anchorRect: anchor,
      selected: {?cubit.state.projectId},
      titleKey: 'shifts.events.pickProject',
      multi: false,
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    cubit.setProject(picked.first.id, name: picked.first.name);
  }

  /// The bar's title on a phone: the month in view (see [_monthInView]), with
  /// the year only when it is not this one.
  String _monthTitle(ShiftCalendarState state) {
    final month = state.span == ShiftCalendarSpan.month
        ? _monthInView(state)
        : state.focused;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final name = DateFormat.MMMM(locale).format(month);
    return month.year == _now.year ? name : '$name ${month.year}';
  }

  /// The day in focus written out above a phone's hours.
  String _dayHeading(DateTime day) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    return DateFormat.yMMMMEEEEd(locale).format(day);
  }

  /// What a phone docks under the title: the week strip with its marks, or
  /// the weekday letters over the month.
  Widget _dockFor(ShiftCalendarState state) {
    final key = Object.hash(
      state.span,
      dayKey(state.focused),
      dayKey(_now),
      state.revision,
      state.marks.length,
      AppColors.themeKey,
    );
    if (_dockKey == key && _dock != null) return _dock!;
    _dockKey = key;
    return _dock = state.span == ShiftCalendarSpan.month
        ? const Align(
            alignment: Alignment.bottomCenter,
            child: MonthWeekdayHeader(height: _kWeekdayRow - 4),
          )
        : Padding(
            padding: EdgeInsets.symmetric(horizontal: context.pageGutter),
            child: TimeWeekStrip(
              days: _weekOf(state.focused),
              focused: state.focused,
              today: _now,
              onTap: _focusDay,
              dotsOn: _dotsOn,
            ),
          );
  }

  /// The phone calendar's menu behind its title: the three views, week or
  /// month, today, and the filters that sat in pills on the page.
  Future<void> _calendarMenu(Rect? anchor) async {
    if (anchor == null) return;
    final state = _cubit.state;
    Icon glyph(IconData icon) => Icon(icon, size: 16, color: AppColors.inkSoft);
    final picked = await showGlassMenu<String>(
      context: context,
      anchorRect: anchor,
      width: 260,
      items: [
        for (final view in ShiftsView.values)
          GlassMenuItem(
            value: view.name,
            label: context.t(view.labelKey),
            leading: glyph(view.icon),
            checked: view == ShiftsView.calendar,
          ),
        GlassMenuItem(
          value: 'week',
          label: context.t('shifts.calendar.week'),
          leading: glyph(LucideIcons.calendarDays),
          checked: state.span == ShiftCalendarSpan.week,
          dividerAbove: true,
        ),
        GlassMenuItem(
          value: 'month',
          label: context.t('shifts.calendar.month'),
          leading: glyph(LucideIcons.calendar),
          checked: state.span == ShiftCalendarSpan.month,
        ),
        GlassMenuItem(
          value: 'today',
          label: context.t('shifts.calendar.today'),
          leading: glyph(LucideIcons.locateFixed),
        ),
        GlassMenuItem(
          value: 'project',
          label: state.projectId == null
              ? context.t('shifts.events.allProjects')
              : state.projectName ?? context.t('shifts.calendar.oneProject'),
          leading: glyph(LucideIcons.folder),
          trailing: Icon(
            LucideIcons.chevronRight,
            size: 16,
            color: AppColors.inkSoft,
          ),
          dividerAbove: true,
        ),
        GlassMenuItem(
          value: 'short',
          label: context.t('shifts.event.onlyUnderstaffed'),
          leading: glyph(LucideIcons.triangleAlert),
          toggled: state.understaffedOnly,
        ),
      ],
    );
    if (picked == null || !mounted) return;
    switch (picked) {
      case 'week':
        _setSpan(ShiftCalendarSpan.week);
      case 'month':
        _setSpan(ShiftCalendarSpan.month);
      case 'today':
        _today();
      case 'project':
        await _pickProject(anchor);
      case 'short':
        _cubit.toggleUnderstaffed();
      default:
        final view = ShiftsView.values.where((v) => v.name == picked);
        if (view.isNotEmpty && view.first != ShiftsView.calendar) {
          rememberShiftsView(context, view.first);
          context.go(view.first.route);
        }
    }
  }

  void _focusDay(DateTime day) {
    _cubit.focus(day);
    _jumpPager(day);
  }

  void _jumpPager(DateTime day) {
    if (!_pager.hasClients) return;
    final page =
        _kOriginPage +
        DateTime.utc(day.year, day.month, day.day)
            .difference(DateTime.utc(_origin.year, _origin.month, _origin.day))
            .inDays;
    if (_pager.page?.round() != page) _pager.jumpToPage(page);
  }

  DateTime _dayOfPage(int page) => addDays(_origin, page - _kOriginPage);

  void _step(int direction, {required bool compact}) {
    final cubit = _cubit;
    if (cubit.state.span == ShiftCalendarSpan.month) {
      // From the month on screen, not from the one last jumped to: the month
      // scrolls, and after a scroll those are different months.
      cubit.step(direction, byDay: false, from: _monthInView(cubit.state));
      final focused = cubit.state.focused;
      setState(() {
        _visibleMonth = DateTime(focused.year, focused.month);
        _jump++;
      });
      return;
    }
    cubit.step(direction, byDay: compact);
    if (compact) _jumpPager(cubit.state.focused);
  }

  /// The month the month view shows: where it has been scrolled to, else the
  /// one in focus.
  DateTime _monthInView(ShiftCalendarState state) {
    final month = _visibleMonth ?? state.focused;
    return DateTime(month.year, month.month);
  }

  /// Whether today is on screen, which is when "Heute" has nothing to do.
  bool _isCurrent(ShiftCalendarState state) {
    if (state.span == ShiftCalendarSpan.month) {
      final month = _monthInView(state);
      return month.year == _now.year && month.month == _now.month;
    }
    return _weekOf(state.focused).any((day) => DateUtils.isSameDay(day, _now));
  }

  /// Week or month, as the time calendar switches them.
  Widget _spanSwitcher(ShiftCalendarState state, _HeadNaming naming) {
    const spans = <({ShiftCalendarSpan span, String labelKey, IconData icon})>[
      (
        span: ShiftCalendarSpan.week,
        labelKey: 'shifts.calendar.week',
        icon: LucideIcons.calendarRange,
      ),
      (
        span: ShiftCalendarSpan.month,
        labelKey: 'shifts.calendar.month',
        icon: LucideIcons.calendarDays,
      ),
    ];
    return GlassSwitchBar(
      // The height follows the window, as the time calendar's does.
      compact: !context.isExpanded,
      maxWidth: _kSwitcherMax,
      chips: [
        for (final each in spans) ...[
          if (each != spans.first) const SizedBox(width: _kChipGap),
          GlassSwitchChip(
            label: context.t(each.labelKey),
            icon: each.icon,
            active: state.span == each.span,
            iconOnly: switch (naming) {
              _HeadNaming.all || _HeadNaming.glyphFilters => false,
              _HeadNaming.activeSpan => state.span != each.span,
              _HeadNaming.none => true,
            },
            onTap: each.span == state.span ? null : () => _setSpan(each.span),
          ),
        ],
      ],
    );
  }

  void _today() {
    _cubit.today(_now);
    setState(() {
      _visibleMonth = DateTime(_now.year, _now.month);
      _jump++;
    });
    _jumpPager(_now);
  }

  // --- the page -------------------------------------------------------------

  String _projectLabel(ShiftCalendarState state) => state.projectId == null
      ? context.t('shifts.events.allProjects')
      : state.projectName ?? context.t('shifts.calendar.oneProject');

  Widget _projectPill(ShiftCalendarState state, {bool iconOnly = false}) =>
      GlassFilterPill(
        icon: LucideIcons.folder,
        label: _projectLabel(state),
        active: state.projectId != null,
        iconOnly: iconOnly,
        onTap: (anchor) => unawaited(_pickProject(anchor)),
      );

  /// How wide the second line's filters and switcher stand at each naming,
  /// from the sizes [GlassFilterPill] and [GlassSwitchChip] draw at; [_NavRow]
  /// takes the first naming that fits. The labels are measured once per
  /// build. A naming whose switcher would pass [_kSwitcherMax] does not fit:
  /// the bar would scroll its chips inside and clip a name.
  Map<_HeadNaming, double> _filtersWidths(ShiftCalendarState state) {
    final widths = glassLabelWidths(context, [
      _projectLabel(state),
      context.t('shifts.event.onlyUnderstaffed'),
      context.t('shifts.calendar.week'),
      context.t('shifts.calendar.month'),
    ]);
    // A point of slack per named control, against a rounding that would clip
    // the last letter.
    const pill = GlassFilterPill.namedChrome + 1;
    const chip = GlassSwitchChip.namedChrome + 1;
    final named =
        pill +
        math.min(widths[0], GlassFilterPill.maxLabelWidth) +
        GlassFilterPill.chevronWidth +
        pill +
        widths[1];
    const glyphs = 2 * GlassFilterPill.glyphWidth;
    final active = state.span == ShiftCalendarSpan.week ? 2 : 3;
    double switcher(_HeadNaming naming) {
      final width =
          GlassSwitchBar.inset +
          _kChipGap +
          switch (naming) {
            _HeadNaming.all ||
            _HeadNaming.glyphFilters => 2 * chip + widths[2] + widths[3],
            _HeadNaming.activeSpan =>
              chip + widths[active] + GlassSwitchChip.glyphWidth,
            _HeadNaming.none => 2 * GlassSwitchChip.glyphWidth,
          };
      return width <= _kSwitcherMax ? width : double.infinity;
    }

    return {
      for (final naming in _HeadNaming.values)
        naming:
            (naming == _HeadNaming.all ? named : glyphs) +
            switcher(naming) +
            2 * _kControlGap,
    };
  }

  @override
  Widget build(BuildContext context) {
    final compact = context.isCompact;
    return BlocConsumer<ShiftCalendarCubit, ShiftCalendarState>(
      listenWhen: (a, b) =>
          a.span != b.span ||
          dayKey(a.focused) != dayKey(b.focused) ||
          a.projectId != b.projectId,
      listener: (context, state) => _syncRoute(state),
      buildWhen: (a, b) =>
          a.revision != b.revision ||
          a.span != b.span ||
          a.focused != b.focused ||
          a.projectId != b.projectId ||
          a.projectName != b.projectName ||
          a.understaffedOnly != b.understaffedOnly ||
          a.loading.isEmpty != b.loading.isEmpty ||
          a.marksLoading.isEmpty != b.marksLoading.isEmpty ||
          a.plannable != b.plannable,
      builder: (context, state) => PageChrome(
        // On a phone the "+" sits in the bar's glass beside the bell, as on
        // the events page; the bar then writes the title on the leading edge.
        actions: compact && state.canCreate
            ? [
                PageAction(
                  icon: LucideIcons.plus,
                  label: context.t('shifts.calendar.add'),
                  primary: true,
                  onTap: (anchor) => unawaited(_addMenu(anchor)),
                ),
              ]
            : const [],
        // A phone's bar works like the time calendar's: the month as title,
        // which opens the calendar's menu (views, span, today, filters), and
        // only the week strip docked under it. The rows of pills and arrows
        // that stood above the hours gave the canvas a third of the screen.
        title: compact ? _monthTitle(state) : null,
        titleLeading: compact,
        onTitleTap: compact
            ? (anchor) => unawaited(_calendarMenu(anchor))
            : null,
        bottom: compact ? _dockFor(state) : null,
        bottomHeight: compact
            ? (state.span == ShiftCalendarSpan.month
                  ? _kWeekdayRow
                  : kTimeWeekStripWithDots)
            : 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Two lines on a wide window, as in the time calendar: the
            // module's name with its views and the "+" on the first, the
            // window on screen and its filters on the second.
            if (!compact)
              ShiftsHead(
                current: ShiftsView.calendar,
                inline: true,
                actions: [
                  if (state.canCreate)
                    _AddPill(onTap: (anchor) => unawaited(_addMenu(anchor))),
                ],
                filters: _NavRow(
                  label: _rangeLabel(state, false),
                  onPrevious: () => _step(-1, compact: false),
                  onNext: () => _step(1, compact: false),
                  onToday: _isCurrent(state) ? null : _today,
                  previousLabel: context.t(
                    state.span == ShiftCalendarSpan.month
                        ? 'shifts.calendar.previousMonth'
                        : 'shifts.calendar.previousWeek',
                  ),
                  nextLabel: context.t(
                    state.span == ShiftCalendarSpan.month
                        ? 'shifts.calendar.nextMonth'
                        : 'shifts.calendar.nextWeek',
                  ),
                  trailingWidth: _filtersWidths(state),
                  trailing: (naming) => [
                    _projectPill(state, iconOnly: naming != _HeadNaming.all),
                    // The filter lights while it holds.
                    GlassFilterPill(
                      icon: LucideIcons.triangleAlert,
                      label: context.t('shifts.event.onlyUnderstaffed'),
                      active: state.understaffedOnly,
                      chevron: false,
                      iconOnly: naming != _HeadNaming.all,
                      onTap: (_) => _cubit.toggleUnderstaffed(),
                    ),
                    _spanSwitcher(state, naming),
                  ],
                ),
              ),
            if (compact) SizedBox(height: context.topGutter + 4),
            ..._notices(state, compact),
            if (compact && state.span == ShiftCalendarSpan.week)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  _dayHeading(state.focused),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppType.label,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
            if (!compact && state.span == ShiftCalendarSpan.month)
              Padding(
                // Wide, the month keeps the page's gutter like the week does;
                // on a phone it runs edge to edge, as the time calendar's.
                padding: EdgeInsets.fromLTRB(
                  compact ? 0 : context.pageGutter,
                  0,
                  compact ? 0 : context.pageGutter,
                  4,
                ),
                child: const MonthWeekdayHeader(),
              ),
            Expanded(
              child: Listener(
                onPointerDown: (e) => _lastPointer = e.position,
                // Where a sweep was let go: the choice of event hangs there.
                onPointerUp: (e) => _lastPointer = e.position,
                child: _body(state, compact),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _notices(ShiftCalendarState state, bool compact) {
    final months = state.span == ShiftCalendarSpan.month
        ? [DateTime(state.focused.year, state.focused.month)]
        : {
            for (final d in _weekOf(state.focused)) DateTime(d.year, d.month),
          }.toList();
    final notes = <Widget>[
      // The month draws counts, which are never cut.
      if (state.span == ShiftCalendarSpan.week && state.truncatedAny(months))
        _Notice(
          icon: LucideIcons.info,
          text: context.t('shifts.calendar.truncated'),
        ),
      if (state.zoneDiffers(_deviceZone))
        _Notice(
          icon: LucideIcons.globe,
          text: context.t('shifts.calendar.ownZone'),
        ),
    ];
    return [
      for (final note in notes)
        Padding(
          padding: EdgeInsets.fromLTRB(
            context.pageGutter,
            0,
            context.pageGutter,
            8,
          ),
          child: note,
        ),
    ];
  }

  String _rangeLabel(ShiftCalendarState state, bool compact) {
    final f = state.focused;
    if (state.span == ShiftCalendarSpan.month) {
      return MaterialLocalizations.of(
        context,
      ).formatMonthYear(_monthInView(state));
    }
    if (compact) return dayLabel(context, f);
    final week = _weekOf(f);
    return context.t(
      'shifts.time.span',
      variables: {
        'from': dayLabel(context, week.first),
        'to': dayLabel(context, week.last),
      },
    );
  }

  Widget _body(ShiftCalendarState state, bool compact) {
    final monthSpan = state.span == ShiftCalendarSpan.month;
    final nothingHeld = monthSpan ? state.marks.isEmpty : state.months.isEmpty;
    final failed = monthSpan ? state.marksFailed : state.failed;
    if (nothingHeld &&
        (monthSpan ? state.marksLoading : state.loading).isNotEmpty) {
      return const Center(child: HiveLoader(size: 44));
    }
    final failure = failed[monthKey(state.focused)];
    if (nothingHeld && failure != null) {
      return ListView(
        padding: context.pagePadding,
        children: [
          HiveEmptyState(
            title: context.t('shifts.loadFailed'),
            message: context.t(failure),
            action: GhostButton(
              label: context.t('common.retry'),
              icon: LucideIcons.refreshCw,
              onPressed: () => unawaited(_cubit.retry(state.focused)),
            ),
          ),
        ],
      );
    }
    if (state.span == ShiftCalendarSpan.month) {
      return Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 0 : context.pageGutter,
        ),
        child: TimeMonthScroller(
          anchor: DateTime(state.focused.year, state.focused.month),
          jump: _jump,
          revision: state.revision,
          now: _now,
          itemsForDay: (_) => const [],
          marksOnly: true,
          dotsOn: _dotsOn,
          failureFor: (key) => state.marksFailed[key],
          onNeedMonths: (months) => unawaited(_cubit.ensureMonths(months)),
          onMonthChanged: (month) {
            if (_visibleMonth != null &&
                monthKey(_visibleMonth!) == monthKey(month)) {
              return;
            }
            setState(() => _visibleMonth = month);
          },
          onTapDay: (day) {
            _cubit.openDay(day);
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => _jumpPager(day),
            );
          },
          onRetryMonth: (month) => unawaited(_cubit.retry(month)),
          // A planner's "+" in the day, shown on hover where there is a
          // pointer to hover with; held or right-clicked, the same menu.
          onDayMenu: state.canCreate
              ? (day, anchor) => unawaited(_addMenu(anchor, day: day))
              : null,
          onAddOnDay: state.canCreate && !compact
              ? (day, anchor) => unawaited(_addMenu(anchor, day: day))
              : null,
          addLabel: (day) => context.t(
            'shifts.calendar.addOn',
            variables: {
              'date': MaterialLocalizations.of(context).formatFullDate(day),
            },
          ),
        ),
      );
    }
    final grid = compact
        ? PageView.builder(
            controller: _pager,
            onPageChanged: (page) => _cubit.focus(_dayOfPage(page)),
            itemBuilder: (context, page) {
              final day = _dayOfPage(page);
              return _grid(_dayList(day), state, single: true);
            },
          )
        : _grid(_weekOf(state.focused), state, single: false);
    final empty =
        !state.loading.contains(monthKey(state.focused)) &&
        _weekOf(state.focused).every((d) => _cubit.shiftsOn(d).isEmpty);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        compact ? 0 : context.pageGutter,
        4,
        compact ? 0 : context.pageGutter,
        compact ? 0 : context.pageGutter,
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(
                compact ? 0 : AppTheme.radiusCard,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  // Opaque on purpose. At 78 % the page behind had to be
                  // blended into every scrolled frame of the full grid, which
                  // cost the week about 4 ms raster p90 on a 60 Hz MacBook
                  // (19.9 to 16.2 ms, integration_test/shifts_perf_test.dart).
                  color: AppColors.surface,
                  border: compact
                      ? null
                      : Border.all(color: AppColors.hairline),
                  borderRadius: BorderRadius.circular(
                    compact ? 0 : AppTheme.radiusCard,
                  ),
                ),
                child: grid,
              ),
            ),
          ),
          if (empty)
            Positioned(
              left: 0,
              right: 0,
              // Docked to the top of the scroll area, under the day headings
              // where the week shows them.
              top: compact ? 12 : kTimeGridHeader + 12,
              child: IgnorePointer(
                child: Center(
                  child: _Notice(
                    icon: LucideIcons.calendarX,
                    text: context.t(
                      state.understaffedOnly
                          ? 'shifts.calendar.noneShort'
                          : 'shifts.calendar.none',
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _grid(
    List<DateTime> days,
    ShiftCalendarState state, {
    required bool single,
  }) {
    final planner = state.plannable.isNotEmpty;
    final cubit = _cubit;
    final create = state.canCreate;
    final scope = state.plannableInScope;
    // The week, also under a phone's single day: the day opens where its
    // week does, and swiping within the week does not jump.
    final week = _weekOf(days.first);
    return TimeGrid(
      days: days,
      layers: _layersFor(days),
      now: _now,
      metrics: const TimeGridMetrics(hourExtent: 52),
      showHeadings: !single,
      minColumnWidth: single ? 0 : kTimeGridMinColumn,
      // An hour before the week's first shift, once the week has arrived,
      // and again for every week turned to (HIN-166).
      initialScrollHour: cubit.scrollHourFor(week),
      scrollKey: (dayKey(week.first), cubit.holds(week)),
      onTap: _openShift,
      // Moving is for planners, and only blocks of their projects are movable
      // at all.
      onMoved: planner ? (item, span) => unawaited(_moved(item, span)) : null,
      // Sweeping empty canvas plans a shift, for a planner only (HIN-166).
      onCreate: create ? (span) => unawaited(_createFrom(span)) : null,
      onDayMenu: create && !single
          ? (day, anchor) => unawaited(_addMenu(anchor, day: day))
          : null,
      createTint: scope.length == 1
          ? shiftTint(scope.first)
          : AppColors.accentSoft,
    );
  }
}

/// The "+" of the calendar (HIN-166): a glass pill with the glyph, named
/// "Hinzufügen" as its tooltip and to a screen reader.
class _AddPill extends StatelessWidget {
  const _AddPill({required this.onTap});

  final void Function(Rect? anchor) onTap;

  @override
  Widget build(BuildContext context) {
    final label = context.t('shifts.calendar.add');
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        label: label,
        child: Builder(
          builder: (pill) => GlassPill(
            height: kGlassControlHeight,
            onTap: () => onTap(anchorRectOfContext(pill)),
            child: SizedBox(
              width: kGlassControlHeight,
              child: Icon(LucideIcons.plus, size: 16, color: AppColors.ink),
            ),
          ),
        ),
      ),
    );
  }
}

/// What "Neues Event mit dieser Zeit" answers with in the choice of event.
class _NewEventChoice {
  const _NewEventChoice();
}

/// One row of a choice: a glyph, a title and a line under it.
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({required this.icon, required this.title, this.subtitle});

  final IconData icon;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 16, color: AppColors.inkSoft),
      const SizedBox(width: 10),
      Flexible(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: AppType.body,
                fontWeight: FontWeight.w600,
                color: AppColors.ink,
              ),
            ),
            if (subtitle != null && subtitle!.isNotEmpty)
              Text(
                subtitle!,
                style: TextStyle(
                  fontSize: AppType.caption,
                  color: AppColors.inkSoft,
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

/// The arrows and the gaps beside them on the second line.
const double _kNavArrows = 44 + 6 + 44 + 12 + 12;

/// "Heute" as the theme's text button draws it around its label
/// ([GlassButtons.text]: 14 a side, a 16-point glyph and the 8 between), with
/// the gap before it and a point of slack.
const double _kTodayChrome = 8 + 14 + 16 + 8 + 14 + 1;

/// The least of the window's name kept beside glyphs before they scroll.
const double _kNameMin = 96;

/// The span switcher's widest, and the gaps between its chips and between the
/// controls beside it.
const double _kSwitcherMax = 240;
const double _kChipGap = 2;
const double _kControlGap = 8;

/// How much of the second line is written out, from everything named down to
/// glyphs only — the order the time module's switcher gives up its names in.
enum _HeadNaming { all, glyphFilters, activeSpan, none }

/// The second line of a wide calendar's head: the arrows, the window's name
/// and the way back to today on the leading edge, the [trailing] filters and
/// the span switcher against the trailing one. The filters keep their names
/// while they fit beside the name and "Heute", measured; with less room they
/// become glyphs with the name as a tooltip, then the switcher keeps only its
/// active name, then none. The window's name gives way last, by an ellipsis
/// down to [_kNameMin], and the controls scroll only when not even that
/// leaves the glyphs room.
class _NavRow extends StatelessWidget {
  const _NavRow({
    required this.label,
    required this.onPrevious,
    required this.onNext,
    required this.onToday,
    required this.previousLabel,
    required this.nextLabel,
    required this.trailing,
    required this.trailingWidth,
  });

  final String label;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  /// Null while today is on screen; the button is then left out.
  final VoidCallback? onToday;
  final String previousLabel;
  final String nextLabel;
  final List<Widget> Function(_HeadNaming naming) trailing;
  final Map<_HeadNaming, double> trailingWidth;

  /// What the leading edge needs to write the window's name and "Heute" out
  /// in full, as they are set at the reader's text scale.
  double _leadWidth(BuildContext context) {
    final name = glassLabelWidths(context, [label], style: _labelStyle).first;
    final today = onToday == null
        ? 0.0
        : glassLabelWidths(context, [
                context.t('shifts.calendar.today'),
              ], style: Theme.of(context).textTheme.labelLarge).first +
              _kTodayChrome;
    return _kNavArrows + name + 1 + today;
  }

  TextStyle get _labelStyle => TextStyle(
    fontFamily: AppTheme.fontBrand,
    fontSize: AppType.title,
    fontWeight: FontWeight.w700,
    color: AppColors.ink,
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final lead = _leadWidth(context);
      final room = math.max(0.0, constraints.maxWidth - lead);
      final naming = _HeadNaming.values.firstWhere(
        (each) => trailingWidth[each]! <= room,
        orElse: () => _HeadNaming.none,
      );
      final controls = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (index, control) in trailing(naming).indexed) ...[
            if (index > 0) const SizedBox(width: _kControlGap),
            control,
          ],
        ],
      );
      // Glyphs that do not fit beside the whole name still stand when the
      // name can give way to an ellipsis; only past that do they scroll.
      final fits =
          trailingWidth[naming]! <= room ||
          trailingWidth[naming]! <=
              constraints.maxWidth - _kNavArrows - _kNameMin;
      return Row(
        children: [
          GlassCircleButton(
            icon: LucideIcons.chevronLeft,
            onTap: onPrevious,
            size: 44,
            iconSize: 18,
            tooltip: previousLabel,
          ),
          const SizedBox(width: 6),
          GlassCircleButton(
            icon: LucideIcons.chevronRight,
            onTap: onNext,
            size: 44,
            iconSize: 18,
            tooltip: nextLabel,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Semantics(
                    header: true,
                    liveRegion: true,
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _labelStyle,
                    ),
                  ),
                ),
                if (onToday != null) ...[
                  const SizedBox(width: 8),
                  TextButton.icon(
                    onPressed: onToday,
                    icon: const Icon(LucideIcons.locateFixed, size: 16),
                    label: Text(context.t('shifts.calendar.today')),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          // Unclipped while it fits, so the glass keeps its edge. Past the
          // last fallback, at a text scale no naming fits, it scrolls inside
          // what the name leaves, with the trailing edge in view.
          if (fits)
            controls
          else
            Flexible(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                reverse: true,
                child: controls,
              ),
            ),
        ],
      );
    },
  );
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: AppColors.accentSoft,
      borderRadius: BorderRadius.circular(AppTheme.radiusCard),
      border: Border.all(color: AppColors.accentLine),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Icon(icon, size: 15, color: AppColors.accentInk),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            text,
            style: TextStyle(fontSize: AppType.label, color: AppColors.ink),
          ),
        ),
      ],
    ),
  );
}

/// Height of the weekday letters docked under a phone's title in the month.
const double _kWeekdayRow = 26;
