import 'dart:async';

import '../../core/docs/docs_links.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/api/api_client.dart';
import '../../core/blocs/time_policy_cubit.dart';
import '../../core/blocs/time_preferences_cubit.dart';
import '../../core/i18n/i18n.dart';
import '../../core/models/account_models.dart';
import '../../core/repositories/time_repository.dart';
import '../../core/responsive/responsive.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/util/dates.dart' show weekdayName;
import '../../core/util/file_download.dart';
import '../../core/util/share_origin.dart';
import '../../core/widgets/hive_widgets.dart' show HiveSwitch, fmtDuration;
import '../sprint/modals/glass_modal.dart'
    show
        GlassToastKind,
        anchorRectOfContext,
        showGlassDurationPicker,
        showGlassOptions,
        showGlassTimePicker,
        showGlassToast;
import '../time/lock_notice.dart' show requestOlderDays;
import '../time/time_privacy_sheet.dart';
import '../time/timer_surface_options.dart';
import '../../core/timer_surfaces/surface_platform.dart';
import 'timer_surfaces_section.dart';
import 'account_widgets.dart';
import 'time_export_cubit.dart';
import '../time/time_requests_cubit.dart';
import '../../core/widgets/folded_hint.dart';
import '../../core/theme/app_type.dart';

/// Settings → Time tracking: the person's own rhythm.
///
/// Five lengths and a switch, and every one of them is theirs. Nothing here is
/// an administrator's to set — an employer prescribing how long somebody's
/// breaks are is precisely what HIN-60's R2/R7 exist to prevent — which is why
/// they live on the account rather than in the server settings.
///
/// Shown only where the module is switched on. There is no point offering to
/// configure a pomodoro on a server that has no pomodoro.
///
/// It also carries the person's data rights for the module (HIN-89): who sees
/// their time, a copy of their own entries, and how a correction is asked for.
/// Here rather than in the account's data section because they are about this
/// module's data, and somebody looking for them looks where the module is.
class TimePreferencesSection extends StatelessWidget {
  const TimePreferencesSection({super.key});

  @override
  Widget build(BuildContext context) => MultiBlocProvider(
    providers: [
      BlocProvider(
        create: (context) => TimeExportCubit(context.read<TimeRepository>()),
      ),
      BlocProvider(
        create: (context) => TimeRequestsCubit(context.read<TimeRepository>()),
      ),
    ],
    child: const _TimePreferencesBody(),
  );
}

class _TimePreferencesBody extends StatelessWidget {
  const _TimePreferencesBody();

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<TimePreferencesCubit>();
    final prefs = cubit.state;
    final stack = context.isCompact;
    Future<void> save(TimePreferences next) async {
      if (await cubit.save(next)) return;
      if (!context.mounted) return;
      showGlassToast(
        context,
        context.t('account.timeTracking.saveFailed'),
        kind: GlassToastKind.error,
      );
    }

    return AccountSection(
      icon: LucideIcons.timer,
      title: context.t('account.timeTracking.title'),
      subtitle: context.t('account.timeTracking.subtitle'),
      children: [
        _GroupLabel(text: context.t('account.timeTracking.pomodoro')),
        _MinutesRow(
          label: context.t('account.timeTracking.work'),
          value: prefs.pomodoroWork,
          min: TimePreferences.minWork,
          max: TimePreferences.maxWork,
          step: 5,
          stack: stack,
          onChanged: (value) => save(prefs.copyWith(pomodoroWork: value)),
        ),
        Divider(height: 1, color: AppColors.hairline2),
        _MinutesRow(
          label: context.t('account.timeTracking.shortBreak'),
          value: prefs.pomodoroShortBreak,
          min: TimePreferences.minBreak,
          max: TimePreferences.maxBreak,
          stack: stack,
          onChanged: (value) => save(prefs.copyWith(pomodoroShortBreak: value)),
        ),
        Divider(height: 1, color: AppColors.hairline2),
        _MinutesRow(
          label: context.t('account.timeTracking.longBreak'),
          value: prefs.pomodoroLongBreak,
          min: TimePreferences.minLongBreak,
          max: TimePreferences.maxLongBreak,
          step: 5,
          stack: stack,
          onChanged: (value) => save(prefs.copyWith(pomodoroLongBreak: value)),
        ),
        Divider(height: 1, color: AppColors.hairline2),
        _StepperRow(
          label: context.t('account.timeTracking.cycles'),
          value: prefs.pomodoroCycles,
          min: TimePreferences.minCycles,
          max: TimePreferences.maxCycles,
          step: 1,
          stack: stack,
          format: (value) =>
              context.t('account.timeTracking.intervals', count: value),
          onChanged: (value) => save(prefs.copyWith(pomodoroCycles: value)),
        ),
        Divider(height: 1, color: AppColors.hairline2),
        _GroupLabel(text: context.t('account.timeTracking.countdown')),
        _MinutesRow(
          label: context.t('account.timeTracking.countdownLength'),
          value: prefs.countdownMinutes,
          min: TimePreferences.minCountdown,
          max: TimePreferences.maxCountdown,
          step: 5,
          stack: stack,
          onChanged: (value) => save(prefs.copyWith(countdownMinutes: value)),
        ),
        Divider(height: 1, color: AppColors.hairline2),
        SettingRow(
          label: context.t('account.timeTracking.sound'),
          description: context.t('account.timeTracking.soundHint'),
          icon: LucideIcons.volume2,
          trailing: HiveSwitch(
            value: prefs.sound,
            onChanged: (value) => unawaited(save(prefs.copyWith(sound: value))),
          ),
        ),
        Divider(height: 1, color: AppColors.hairline2),
        // HIN-100: right below the lengths, because what happens when one of
        // them runs out is the question these switches answer.
        if (_showsTimerSurfaces(context)) ...[
          _GroupLabel(text: context.t('account.timerSurfaces.title')),
          TimerSurfacesSection(stack: stack),
          Divider(height: 1, color: AppColors.hairline2),
        ],
        _Reminders(prefs: prefs, stack: stack, onSave: save),
        _GroupLabel(text: context.t('account.timeTracking.privacy')),
        SettingRow(
          label: context.t('account.timeTracking.privacyPanel'),
          description: context.t('account.timeTracking.privacyPanelHint'),
          icon: LucideIcons.shieldCheck,
          stack: stack,
          trailing: AccountActionButton(
            label: context.t('account.timeTracking.privacyOpen'),
            icon: LucideIcons.eye,
            onPressed: () => unawaited(showTimePrivacySheet(context)),
          ),
        ),
        Divider(height: 1, color: AppColors.hairline2),
        SettingRow(
          label: context.t('account.timeTracking.exportCsv'),
          description: context.t('account.timeTracking.exportCsvHint'),
          icon: LucideIcons.fileDown,
          stack: stack,
          trailing: AccountActionButton(
            label: context.t('account.timeTracking.exportCsvButton'),
            icon: LucideIcons.download,
            onPressed: () => unawaited(_exportCsv(context)),
          ),
        ),
        Divider(height: 1, color: AppColors.hairline2),
        SettingRow(
          label: context.t('account.timeTracking.correction'),
          description: context.t('account.timeTracking.correctionHint'),
          icon: LucideIcons.messageSquareWarning,
          stack: stack,
          // The one request that has no entry to start from: days the pickers do
          // not offer yet. A correction starts from the entry itself.
          trailing: AccountActionButton(
            label: context.t('account.timeTracking.requestDays'),
            icon: LucideIcons.calendarPlus,
            onPressed: () => unawaited(
              requestOlderDays(
                context,
                requestBackfill: context
                    .read<TimeRequestsCubit>()
                    .requestBackfill,
              ),
            ),
          ),
        ),
        Divider(height: 1, color: AppColors.hairline2),
        SettingRow(
          label: context.t('docs.timeGuide'),
          description: context.t('docs.timeGuideHint'),
          icon: LucideIcons.bookOpen,
          stack: stack,
          trailing: AccountActionButton(
            label: context.t('docs.open'),
            icon: LucideIcons.externalLink,
            onPressed: () =>
                unawaited(openDocs(context, DocsPage.timeTrackingAdvanced)),
          ),
        ),
      ],
    );
  }

  static bool _showsTimerSurfaces(BuildContext context) =>
      maybeTimerSurfacePrefs(context) != null &&
      hasTimerSurfaces(SurfacePlatform.current);

  /// Downloads the person's own entries as CSV.
  ///
  /// Every entry, not a window: the file is the copy Art. 20 DSGVO speaks of, and
  /// a copy that silently stopped at some date would not be one. The server caps
  /// it far beyond any real career of entries.
  static Future<void> _exportCsv(BuildContext context) async {
    final export = context.read<TimeExportCubit>();
    // Read before the first await: the share sheet grows out of the button.
    final origin = shareOriginOf(context);
    try {
      final DownloadResult result;
      var truncated = false;
      if (kIsWeb) {
        final file = await export.csv();
        truncated = file.truncated;
        result = await downloadBytes(
          'time-entries.csv',
          file.bytes,
          'text/csv',
          sharePositionOrigin: origin,
        );
      } else {
        // Straight to disk: a long record of entries runs to tens of megabytes,
        // which a phone should not have to hold in memory to save.
        result = await downloadFile('time-entries.csv', 'text/csv', (
          path,
        ) async {
          truncated = await export.csvTo(path);
        }, sharePositionOrigin: origin);
      }
      if (!context.mounted || result.outcome == DownloadOutcome.dismissed) {
        return;
      }
      final failed = result.outcome == DownloadOutcome.failed;
      showGlassToast(
        context,
        context.t(
          failed
              ? 'account.timeTracking.exportFailed'
              : truncated
              ? 'account.timeTracking.exportTruncated'
              : 'account.timeTracking.exportDone',
        ),
        kind: failed ? GlassToastKind.error : GlassToastKind.success,
      );
    } on ApiFailure catch (failure) {
      if (!context.mounted) return;
      showGlassToast(
        context,
        context.t(failure.message),
        kind: GlassToastKind.error,
      );
    }
  }
}

/// Targets of the person's own, and when to be reminded of them (HIN-92).
///
/// Only while the operator has reminders switched on. The hint says what a
/// person needs to know before setting a target: nobody but them is reminded,
/// and nobody learns whether they reached it. A target starts at what the
/// operator suggests, and the suggestion stays offered when it differs, because
/// taking it over is the person's decision.
class _Reminders extends StatefulWidget {
  const _Reminders({
    required this.prefs,
    required this.stack,
    required this.onSave,
  });

  final TimePreferences prefs;
  final bool stack;
  final Future<void> Function(TimePreferences next) onSave;

  @override
  State<_Reminders> createState() => _RemindersState();
}

class _RemindersState extends State<_Reminders> {
  @override
  void initState() {
    super.initState();
    // Opened straight from a link, nothing may have read the policy yet.
    unawaited(context.read<TimePolicyCubit>().ensureLoaded());
  }

  @override
  Widget build(BuildContext context) {
    // Three fields of the policy: reloading the frozen periods or the opened
    // days must not rebuild a dozen rows.
    final (enabled, suggestedDaily, suggestedWeekly) = context.select(
      (TimePolicyCubit cubit) => (
        cubit.state.targetRemindersEnabled,
        cubit.state.suggestedDailyTargetMinutes,
        cubit.state.suggestedWeeklyTargetMinutes,
      ),
    );
    if (!enabled) return const SizedBox.shrink();
    final prefs = widget.prefs;
    void save(TimePreferences next) => unawaited(widget.onSave(next));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GroupLabel(text: context.t('account.timeTracking.reminders')),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
          child: FoldedHint(
            context.t('account.timeTracking.remindersHint'),
            style: TextStyle(
              fontSize: AppType.caption,
              height: 1.4,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        _TargetGroup(
          label: context.t('account.timeTracking.dailyTarget'),
          hint: context.t('account.timeTracking.dailyTargetHint'),
          icon: LucideIcons.target,
          target: prefs.dailyTargetMinutes,
          maxMinutes: TimePreferences.maxDailyTarget,
          startsAt: suggestedDaily ?? TimePreferences.fallbackDailyTarget,
          suggested: suggestedDaily,
          remindAt: prefs.dailyReminderAt,
          stack: widget.stack,
          onTarget: (minutes) => save(
            minutes == null
                ? prefs.copyWith(clearDailyTarget: true)
                : prefs.copyWith(dailyTargetMinutes: minutes),
          ),
          onRemindAt: (minute) => save(prefs.copyWith(dailyReminderAt: minute)),
        ),
        _TargetGroup(
          label: context.t('account.timeTracking.weeklyTarget'),
          hint: context.t('account.timeTracking.weeklyTargetHint'),
          icon: LucideIcons.calendarRange,
          target: prefs.weeklyTargetMinutes,
          maxMinutes: TimePreferences.maxWeeklyTarget,
          startsAt: suggestedWeekly ?? TimePreferences.fallbackWeeklyTarget,
          suggested: suggestedWeekly,
          remindAt: prefs.weeklyReminderAt,
          stack: widget.stack,
          onTarget: (minutes) => save(
            minutes == null
                ? prefs.copyWith(clearWeeklyTarget: true)
                : prefs.copyWith(weeklyTargetMinutes: minutes),
          ),
          onRemindAt: (minute) =>
              save(prefs.copyWith(weeklyReminderAt: minute)),
          weekday: prefs.weeklyReminderDay,
          onWeekday: (day) => save(prefs.copyWith(weeklyReminderDay: day)),
        ),
      ],
    );
  }
}

/// One target: its switch, its length, when to be reminded and the operator's
/// suggestion. The daily and the weekly group differ only in the weekday the
/// weekly one also asks for.
class _TargetGroup extends StatelessWidget {
  const _TargetGroup({
    required this.label,
    required this.hint,
    required this.icon,
    required this.target,
    required this.maxMinutes,
    required this.startsAt,
    required this.suggested,
    required this.remindAt,
    required this.stack,
    required this.onTarget,
    required this.onRemindAt,
    this.weekday,
    this.onWeekday,
  });

  final String label;
  final String hint;
  final IconData icon;

  /// The target in minutes, or null while it is switched off.
  final int? target;
  final int maxMinutes;

  /// What a target switched on starts at.
  final int startsAt;
  final int? suggested;

  /// Minute of the day, on the person's own clock.
  final int remindAt;
  final bool stack;

  /// A new target, or null to switch it off.
  final ValueChanged<int?> onTarget;
  final ValueChanged<int> onRemindAt;
  final int? weekday;
  final ValueChanged<int>? onWeekday;

  Future<void> _pickTarget(BuildContext context, int current) async {
    final picked = await showGlassDurationPicker(
      context,
      initialMinutes: current,
      title: context.t('account.timeTracking.target'),
      maxHours: maxMinutes ~/ 60,
    );
    if (picked != null) onTarget(picked.clamp(1, maxMinutes));
  }

  Future<void> _pickTime(BuildContext context) async {
    final picked = await showGlassTimePicker(
      context,
      initial: TimeOfDay(hour: remindAt ~/ 60, minute: remindAt % 60),
      title: context.t('account.timeTracking.remindAt'),
    );
    if (picked != null) onRemindAt(picked.hour * 60 + picked.minute);
  }

  Future<void> _pickWeekday(BuildContext context, Rect? anchor) async {
    final picked = await showGlassOptions<int>(
      context,
      anchorRect: anchor,
      title: context.t('account.timeTracking.remindOn'),
      options: [
        for (var day = DateTime.monday; day <= DateTime.sunday; day++)
          (value: day, child: Text(weekdayName(context, day))),
      ],
    );
    if (picked != null) onWeekday?.call(picked);
  }

  @override
  Widget build(BuildContext context) {
    final divider = Divider(height: 1, color: AppColors.hairline2);
    final current = target;
    final day = weekday;
    final offer = suggested;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingRow(
          label: label,
          description: hint,
          icon: icon,
          trailing: HiveSwitch(
            value: current != null,
            onChanged: (on) => onTarget(on ? startsAt : null),
          ),
        ),
        if (current != null) ...[
          divider,
          _PickRow(
            label: context.t('account.timeTracking.target'),
            value: fmtDuration(context, current),
            icon: LucideIcons.hourglass,
            stack: stack,
            onTap: (_) => unawaited(_pickTarget(context, current)),
          ),
          if (day != null && onWeekday != null) ...[
            divider,
            _PickRow(
              label: context.t('account.timeTracking.remindOn'),
              value: weekdayName(context, day),
              icon: LucideIcons.calendarDays,
              stack: stack,
              onTap: (anchor) => unawaited(_pickWeekday(context, anchor)),
            ),
          ],
          divider,
          _PickRow(
            label: context.t('account.timeTracking.remindAt'),
            value: MaterialLocalizations.of(context).formatTimeOfDay(
              TimeOfDay(hour: remindAt ~/ 60, minute: remindAt % 60),
              alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(
                context,
              ),
            ),
            icon: LucideIcons.clock,
            stack: stack,
            onTap: (_) => unawaited(_pickTime(context)),
          ),
          if (offer != null && offer != current) ...[
            divider,
            SettingRow(
              label: context.t(
                'account.timeTracking.suggested',
                variables: {'duration': fmtDuration(context, offer)},
              ),
              stack: stack,
              trailing: AccountActionButton(
                label: context.t('account.timeTracking.useSuggestion'),
                icon: LucideIcons.check,
                onPressed: () => onTarget(offer),
              ),
            ),
          ],
        ],
        divider,
      ],
    );
  }
}

/// A row whose value opens a glass picker: never an inline wheel.
class _PickRow extends StatelessWidget {
  const _PickRow({
    required this.label,
    required this.value,
    required this.icon,
    required this.stack,
    required this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final bool stack;

  /// Opens the picker, with the button's rectangle for an anchored one.
  final ValueChanged<Rect?> onTap;

  @override
  Widget build(BuildContext context) => SettingRow(
    label: label,
    stack: stack,
    trailing: Builder(
      builder: (button) => AccountActionButton(
        label: value,
        icon: icon,
        onPressed: () => onTap(anchorRectOfContext(button)),
      ),
    ),
  );
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 14, 2, 4),
    child: Text(
      text,
      style: TextStyle(
        fontSize: AppType.caption,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.6,
        color: AppColors.inkFaint,
      ),
    ),
  );
}

/// A stepper whose value happens to be minutes.
class _MinutesRow extends StatelessWidget {
  const _MinutesRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.stack,
    required this.onChanged,
    this.step = 1,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final int step;
  final bool stack;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => _StepperRow(
    label: label,
    value: value,
    min: min,
    max: max,
    step: step,
    stack: stack,
    format: (value) => context.t('account.timeTracking.minutes', count: value),
    onChanged: onChanged,
  );
}

/// Minus, a number, plus.
///
/// A stepper rather than a text field: every one of these is a small whole
/// number with a narrow range, and a field would need a keyboard, a parser and
/// an error state to express what two buttons express by not offering the
/// wrong answer at all. The bounds are the server's, stated in
/// [TimePreferences] — an arrow that offered a number the server refuses would
/// be a 400 the reader cannot make sense of.
class _StepperRow extends StatelessWidget {
  const _StepperRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.stack,
    required this.format,
    required this.onChanged,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final int step;
  final bool stack;
  final String Function(int value) format;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    // Clamped to the bounds rather than stepped past them, so holding the arrow
    // at the edge lands on the edge instead of doing nothing one press early.
    final down = (value - step).clamp(min, max);
    final up = (value + step).clamp(min, max);
    return SettingRow(
      label: label,
      stack: stack,
      trailing: Container(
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
              onTap: down == value ? null : () => onChanged(down),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 74),
              child: Text(
                format(value),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppType.label,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: AppColors.ink,
                ),
              ),
            ),
            _Arrow(
              icon: LucideIcons.plus,
              tooltip: context.t(
                'account.stepper.increase',
                variables: {'label': label},
              ),
              onTap: up == value ? null : () => onChanged(up),
            ),
          ],
        ),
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
            padding: const EdgeInsets.all(9),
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
