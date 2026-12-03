import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/api/api_client.dart';
import '../../core/i18n/i18n.dart';
import '../../core/models/availability_models.dart';
import '../../core/repositories/availability_repository.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/util/dates.dart' show weekdayName;
import '../../core/widgets/glass_popup_menu.dart';
import '../../core/widgets/hive_empty_state.dart';
import '../../core/widgets/hive_loader.dart';
import '../../core/widgets/hive_widgets.dart' show fmtDuration;
import '../sprint/modals/glass_modal.dart';
import 'account_widgets.dart';
import 'working_hours_cubit.dart';
import '../../core/theme/app_type.dart';

/// Settings → Working hours (HIN-91).
///
/// What a person states about themselves for planning: the hours they plan per
/// weekday and the holidays they follow. None of it changes what they can
/// record. A holiday or a day off is marked in the calendar and the list, and
/// time on it is recorded like on any other day (R9).
///
/// The days somebody is away used to be entered here as well. They moved into
/// the time module (HIN-117), beside the calendar they are planned in; this
/// section keeps a way there.
class AvailabilitySection extends StatelessWidget {
  const AvailabilitySection({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) =>
        WorkingHoursCubit(context.read<AvailabilityRepository>()),
    child: const _AvailabilityBody(),
  );
}

class _AvailabilityBody extends StatefulWidget {
  const _AvailabilityBody();

  @override
  State<_AvailabilityBody> createState() => _AvailabilitySectionState();
}

class _AvailabilitySectionState extends State<_AvailabilityBody> {
  /// Half an hour, the step the weekday hours move in.
  static const int _step = 30;

  WorkingSchedule? _schedule;
  List<HolidayCalendar> _calendars = const [];
  bool _loading = true;
  String? _errorKey;

  /// What the reader changed and has not saved; null for "as stored".
  List<int>? _draftMinutes;
  DateTime? _validFrom;

  /// The calendar the pattern follows, null for the default. Starts as the
  /// stored one, so it differs from it only once the reader picks another.
  String? _calendarId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _errorKey = null;
    });
    try {
      final hours = context.read<WorkingHoursCubit>();
      // Side by side: neither answer waits for the other.
      final schedule = hours.schedule();
      final calendars = hours.calendars(size: 100);
      await Future.wait([schedule, calendars]);
      final stored = await schedule;
      final offered = (await calendars).items;
      if (!mounted) return;
      setState(() {
        _calendars = offered;
        _loading = false;
        _adopt(stored);
      });
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorKey = failure.message;
      });
    }
  }

  /// Takes [schedule] as stored and drops whatever was changed over it.
  void _adopt(WorkingSchedule schedule) {
    _schedule = schedule;
    _draftMinutes = null;
    _validFrom = null;
    _calendarId = schedule.current?.holidayCalendarId;
  }

  /// The pattern is only drawn once a schedule is held.
  List<int> get _minutes => _draftMinutes ?? _schedule!.effectiveMinutes;

  bool get _dirty =>
      _draftMinutes != null ||
      _validFrom != null ||
      _calendarId != _schedule?.current?.holidayCalendarId;

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final hours = context.read<WorkingHoursCubit>();
      await hours.saveSchedule(
        validFrom: _validFrom,
        minutesPerWeekday: _minutes,
        holidayCalendarId: _calendarId,
      );
      if (!mounted) return;
      showGlassToast(context, context.t('availability.pattern.saved'));
      // Only the pattern is read again: saving it changes no calendar.
      final schedule = await hours.schedule();
      if (mounted) setState(() => _adopt(schedule));
    } on ApiFailure catch (failure) {
      if (mounted) showGlassErrorToast(context, context.t(failure.message));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickValidFrom() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await showGlassDatePicker(
      context,
      initialDate: _validFrom ?? today,
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 2, 12, 31),
      title: context.t('availability.pattern.validFrom'),
    );
    if (picked == null || !mounted) return;
    setState(() => _validFrom = DateUtils.dateOnly(picked));
  }

  /// The calendar row, which the menu of calendars hangs from.
  final _calendarKey = GlobalKey();

  Future<void> _pickCalendar() async {
    final anchor = anchorRectOf(_calendarKey);
    if (anchor == null) return;
    final chosen = await showGlassMenu<String>(
      context: context,
      anchorRect: anchor,
      width: 260,
      items: [
        GlassMenuItem(
          value: '',
          label: _defaultCalendarLabel(context),
          checked: _calendarId == null || _calendarId!.isEmpty,
        ),
        for (final calendar in _calendars)
          GlassMenuItem(
            value: calendar.id,
            label: calendar.name,
            checked: calendar.id == _calendarId,
          ),
      ],
    );
    if (chosen == null || !mounted) return;
    setState(() => _calendarId = chosen.isEmpty ? null : chosen);
  }

  String _defaultCalendarLabel(BuildContext context) {
    final fallback = _calendars
        .where((calendar) => calendar.defaultCalendar)
        .firstOrNull;
    return fallback == null
        ? context.t('availability.pattern.calendarNone')
        : context.t(
            'availability.pattern.calendarDefault',
            variables: {'name': fallback.name},
          );
  }

  String _calendarLabel(BuildContext context) {
    final id = _calendarId;
    if (id == null) return _defaultCalendarLabel(context);
    return _calendars
            .where((calendar) => calendar.id == id)
            .firstOrNull
            ?.name ??
        _defaultCalendarLabel(context);
  }

  @override
  Widget build(BuildContext context) {
    return AccountSection(
      icon: LucideIcons.calendarClock,
      title: context.t('availability.section.title'),
      subtitle: context.t('availability.section.subtitle'),
      children: [
        if (_loading && _schedule == null)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: HiveLoader(size: 32)),
          )
        else if (_errorKey != null && _schedule == null)
          _failed(context, _errorKey!, _load)
        else
          ..._pattern(context),
        Divider(height: 1, color: AppColors.hairline2),
        // Where the days away are kept now: in the time module, beside the
        // calendar — with the balances, the requests and what was decided.
        SettingRow(
          icon: LucideIcons.calendarOff,
          label: context.t('availability.timeOff.title'),
          description: context.t('availability.timeOff.movedHint'),
          trailing: Icon(
            LucideIcons.chevronRight,
            size: 16,
            color: AppColors.inkSoft,
          ),
          onTap: () => context.go('/time/absences'),
        ),
      ],
    );
  }

  /// What stands where something could not be read: why, and the way to try
  /// again, as on the holidays page.
  Widget _failed(
    BuildContext context,
    String errorKey,
    Future<void> Function() retry,
  ) => HiveEmptyState(
    title: context.t(errorKey),
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
    action: OutlinedButton(
      onPressed: () => unawaited(retry()),
      child: Text(context.t('common.retry')),
    ),
  );

  List<Widget> _pattern(BuildContext context) {
    final minutes = _minutes;
    final total = minutes.fold<int>(0, (sum, day) => sum + day);
    final usingDefault = _schedule?.current == null && _draftMinutes == null;
    return [
      _Label(
        text: context.t('availability.pattern.title'),
        trailing: context.t(
          'availability.pattern.weekTotal',
          variables: {'duration': fmtDuration(context, total)},
        ),
      ),
      if (usingDefault)
        _Hint(text: context.t('availability.pattern.usingDefault')),
      for (var day = 0; day < 7; day++)
        _HoursRow(
          // The pattern starts on Monday, like the list of weekdays.
          label: weekdayName(context, DateTime.monday + day),
          minutes: minutes[day],
          free: context.t('availability.pattern.free'),
          onChanged: (value) =>
              setState(() => _draftMinutes = [...minutes]..[day] = value),
          step: _step,
        ),
      Divider(height: 1, color: AppColors.hairline2),
      SettingRow(
        icon: LucideIcons.calendarCheck2,
        label: context.t('availability.pattern.validFrom'),
        trailing: _PickedValue(
          _validFrom == null
              ? context.t('availability.pattern.today')
              : MaterialLocalizations.of(context).formatMediumDate(_validFrom!),
        ),
        onTap: _pickValidFrom,
      ),
      KeyedSubtree(
        key: _calendarKey,
        child: SettingRow(
          icon: LucideIcons.calendarHeart,
          label: context.t('availability.pattern.calendar'),
          trailing: _PickedValue(_calendarLabel(context)),
          onTap: _pickCalendar,
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                context.t('availability.pattern.validFromHint'),
                style: TextStyle(
                  fontSize: AppType.caption,
                  height: 1.4,
                  color: AppColors.textSecondary,
                ),
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.icon(
              onPressed: _dirty && !_saving ? _save : null,
              icon: _saving
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: HiveLoader(size: 14),
                    )
                  : const Icon(LucideIcons.check, size: 15),
              label: Text(context.t('availability.pattern.save')),
            ),
          ],
        ),
      ),
    ];
  }
}

class _Label extends StatelessWidget {
  const _Label({required this.text, this.trailing});

  final String text;
  final String? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: AppType.label,
              fontWeight: FontWeight.w700,
              color: AppColors.inkSoft,
            ),
          ),
        ),
        if (trailing != null)
          Text(
            trailing!,
            style: TextStyle(
              fontSize: AppType.label,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: AppColors.inkSoft,
            ),
          ),
      ],
    ),
  );
}

class _Hint extends StatelessWidget {
  const _Hint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Text(
      text,
      style: TextStyle(
        fontSize: AppType.caption,
        height: 1.4,
        color: AppColors.textSecondary,
      ),
    ),
  );
}

/// One weekday and its planned hours, stepped by half an hour: a number with a
/// narrow range needs two buttons, not a keyboard and an error state.
class _HoursRow extends StatelessWidget {
  const _HoursRow({
    required this.label,
    required this.minutes,
    required this.free,
    required this.onChanged,
    required this.step,
  });

  final String label;
  final int minutes;
  final String free;
  final ValueChanged<int> onChanged;
  final int step;

  @override
  Widget build(BuildContext context) {
    final down = (minutes - step).clamp(0, 24 * 60);
    final up = (minutes + step).clamp(0, 24 * 60);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: AppType.label, color: AppColors.ink),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(AppTheme.radiusPill),
              border: Border.all(color: AppColors.hairline),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Arrow(
                  icon: LucideIcons.minus,
                  tooltip: context.t(
                    'account.stepper.decrease',
                    variables: {'label': label},
                  ),
                  onTap: down == minutes ? null : () => onChanged(down),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 70),
                  child: Text(
                    minutes == 0 ? free : fmtDuration(context, minutes),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: AppType.label,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: minutes == 0
                          ? AppColors.textSecondary
                          : AppColors.ink,
                    ),
                  ),
                ),
                _Arrow(
                  icon: LucideIcons.plus,
                  tooltip: context.t(
                    'account.stepper.increase',
                    variables: {'label': label},
                  ),
                  onTap: up == minutes ? null : () => onChanged(up),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Semantics(
      button: true,
      enabled: onTap != null,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(
              icon,
              size: 15,
              color: onTap == null ? AppColors.inkFaint : AppColors.inkSoft,
            ),
          ),
        ),
      ),
    ),
  );
}

/// What a picker row currently holds, beside the chevron that says it opens.
class _PickedValue extends StatelessWidget {
  const _PickedValue(this.value);

  final String value;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 220),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: AppType.label,
              fontWeight: FontWeight.w600,
              color: AppColors.inkSoft,
            ),
          ),
        ),
        const SizedBox(width: 4),
        Icon(LucideIcons.chevronDown, size: 14, color: AppColors.inkFaint),
      ],
    ),
  );
}
