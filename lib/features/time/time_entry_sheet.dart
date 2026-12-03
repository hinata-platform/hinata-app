import 'budget/entry_budget_notes.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/blocs/time_policy_cubit.dart';
import '../../core/blocs/timer_cubit.dart';
import '../../core/api/api_client.dart';
import '../../core/i18n/i18n.dart';
import '../../core/models/time_models.dart';
import '../../core/models/time_approval_models.dart';
import '../../core/models/time_policy_models.dart';
import '../../core/models/work_models.dart';
import '../../core/repositories/issue_repository.dart';
import '../../core/repositories/project_repository.dart';
import '../../core/repositories/time_repository.dart';
import '../../core/blocs/auth_bloc.dart';
import '../../core/models/core_models.dart' show DirectoryUser;
import '../../core/widgets/person_picker.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/glass_field.dart';
import '../../core/util/duration_input.dart';
import '../../core/widgets/field_button.dart';
import '../../core/widgets/hive_widgets.dart';
import '../account/account_widgets.dart' show SettingRow;
import '../sprint/modals/glass_modal.dart';
import 'approval_actions.dart';
import 'correction_requests.dart' show OwnCorrectionRequests;
import 'lock_notice.dart';
import 'placement_picker.dart';
import 'placement_picker_cubit.dart';
import 'tag_picker.dart';
import 'time_entry_sheet_cubit.dart';
import 'shares/share_entry_sheet.dart';
import 'time_requests_cubit.dart';
import '../../core/theme/app_type.dart';

/// Creates or edits one time entry.
///
/// The sheet is built around the two shapes an entry actually comes in, because
/// they are two different acts. **Duration** is what a person types when they
/// are recording that they worked ninety minutes on something yesterday; the
/// hours it occupied are not known and inventing them would be a lie. **Start
/// and end** is what a stopped timer leaves, and what somebody corrects when
/// the clock was running for the wrong twenty minutes. Offering only the second
/// forces the first to be fabricated, and offering only the first throws away
/// what a timer knew.
///
/// A third act shares the form: **finishing a running timer**. Pass [timer]
/// with the [span] it measured and the sheet collects what the operator's policy
/// asks for that the timer does not carry, then stops it with the answers — one
/// request, so the entry is still the one the timer files under its own id. The
/// interval is shown and not edited: it came off the clock, which is the whole
/// point of having run one.
///
/// Asks, then removes one entry. True when it is gone.
///
/// One implementation for the two places that offer it — the row menu in the
/// list and the sheet itself — because they are the same act and a second copy
/// is how the confirmation wording and the error handling start to disagree.
/// The caller reloads; this only decides whether there is anything to reload.
///
/// [delete] is the caller's cubit doing the removal, read from its own tree.
Future<bool> confirmAndDeleteTimeEntry(
  BuildContext context,
  WorkItem entry, {
  required Future<void> Function(String entryId) delete,
}) async {
  final confirmed = await showGlassConfirm(
    context,
    icon: LucideIcons.trash2,
    title: context.t('time.deleteTitle'),
    message: context.t('time.deleteMessage'),
    confirmLabel: context.t('common.delete'),
    destructive: true,
  );
  if (confirmed != true || !context.mounted) return false;
  try {
    await delete(entry.id);
    return true;
  } catch (failure) {
    if (context.mounted) {
      showGlassToast(
        context,
        context.t(failure.toString()),
        kind: GlassToastKind.error,
      );
    }
    return false;
  }
}

/// Resolves to the saved entry, or null if dismissed.
///
/// [placement] files a new entry where the sheet was opened from, an issue's
/// time card for instance, so the field starts on that issue instead of asking
/// for it again. An [entry] or a [timer] brings its own placement; with one,
/// [placement] only supplies the names the caller already has for those ids
/// (the list's project name), so the sheet need not read them again.
///
/// [event] takes one of the reader's calendar events over (HIN-94): its times
/// are shown and not edited, its title starts as the description, and the save
/// is the takeover, so the entry remembers which event it came from.
Future<SavedTimeEntry?> showTimeEntrySheet(
  BuildContext context, {
  WorkItem? entry,
  ({DateTime start, DateTime end})? span,
  RunningTimer? timer,
  TimePlacement? placement,
  CalendarEventSuggestion? event,
  VoidCallback? onDeleted,
}) {
  // The sheet rides the root navigator, outside the app's provider scope, so
  // what it reads has to be carried across. Three repositories by name rather
  // than `domainRepositoryProviders`: that helper exists for modals whose
  // widget tree is open-ended, and this one's is not — naming them keeps the
  // sheet's dependencies visible and lets it be tested without standing up the
  // whole domain layer.
  final providers = [
    RepositoryProvider<TimeRepository>.value(
      value: context.read<TimeRepository>(),
    ),
    RepositoryProvider<ProjectRepository>.value(
      value: context.read<ProjectRepository>(),
    ),
    RepositoryProvider<IssueRepository>.value(
      value: context.read<IssueRepository>(),
    ),
  ];
  // Who is reading, so only one's own entry offers to be shared: the server
  // answers anyone else's with not-found.
  final meId = _signedInId(context);
  // The policy travels the same way and for the same reason: the sheet marks
  // required fields and greys out a frozen day, and it is above the navigator
  // this modal rides on.
  final policy = context.read<TimePolicyCubit>();
  unawaited(policy.ensureLoaded());
  // And the timer cubit where there is a timer to finish, for the same reason:
  // the stop is the sheet's save, and the cubit is what owns that transition —
  // going around it would leave a bar counting a timer the server has ended.
  final timerCubit = timer == null ? null : context.read<TimerCubit>();
  return showGlassModal<SavedTimeEntry>(
    context,
    adaptive: true,
    width: 480,
    builder: (_) {
      final form = _TimeEntryForm(
        entry: entry,
        span: span,
        timer: timer,
        placement: placement,
        event: event,
        onDeleted: onDeleted,
        meId: meId,
      );
      return MultiRepositoryProvider(
        providers: providers,
        child: MultiBlocProvider(
          providers: [
            BlocProvider<TimePolicyCubit>.value(value: policy),
            // Inside the carried repositories, so it reads the same ones the
            // pickers and the lock notice in the sheet read.
            BlocProvider(
              create: (context) =>
                  TimeEntrySheetCubit(context.read<TimeRepository>()),
            ),
            // The names of the project and the issue an entry carries as ids.
            BlocProvider(
              create: (context) => PlacementPickerCubit(
                context.read<ProjectRepository>(),
                context.read<IssueRepository>(),
              ),
            ),
            BlocProvider(
              create: (context) =>
                  TimeRequestsCubit(context.read<TimeRepository>()),
            ),
          ],
          child: timerCubit == null
              ? form
              : BlocProvider<TimerCubit>.value(value: timerCubit, child: form),
        ),
      );
    },
  );
}

/// The signed-in person's id, or null where no session is in scope — a test,
/// a preview — which then offers nothing to share.
String? _signedInId(BuildContext context) {
  try {
    return context.read<AuthBloc>().state.user?.id;
  } on ProviderNotFoundException {
    return null;
  }
}

/// Which of the two shapes the form is editing.
enum _EntryMode { interval, duration }

class _TimeEntryForm extends StatefulWidget {
  const _TimeEntryForm({
    this.entry,
    this.span,
    this.timer,
    this.placement,
    this.event,
    this.onDeleted,
    this.meId,
  });

  final WorkItem? entry;

  /// The signed-in person. See [showTimeEntrySheet].
  final String? meId;

  /// The calendar event this sheet takes over. See [showTimeEntrySheet].
  final CalendarEventSuggestion? event;

  /// Where a new entry starts out filed; with an [entry] or a [timer], only the
  /// names for the ids they carry. See [showTimeEntrySheet].
  final TimePlacement? placement;

  /// Hours swept out on the calendar, for a new entry. Opens the form on its
  /// interval side with those hours already in it — the drag was the answer to
  /// "when", and asking again would be asking twice.
  final ({DateTime start, DateTime end})? span;

  /// The running timer this sheet is finishing. See [showTimeEntrySheet].
  final RunningTimer? timer;

  /// Told when the entry has been removed from here, so the page behind can
  /// reload. Deleting resolves the sheet to null like a dismissal does — there
  /// is no saved entry to hand back — which is why it is a callback rather than
  /// a second shape of the result.
  final VoidCallback? onDeleted;

  @override
  State<_TimeEntryForm> createState() => _TimeEntryFormState();
}

class _TimeEntryFormState extends State<_TimeEntryForm> {
  /// The project and issue rows, so the pickers they open hang off them.
  final _projectKey = GlobalKey();
  final _issueKey = GlobalKey();

  /// The same, for the tag row.
  final _tagsKey = GlobalKey();

  late final TextEditingController _description = TextEditingController(
    text:
        widget.entry?.description ??
        widget.timer?.description ??
        widget.event?.summary ??
        '',
  );
  late final TextEditingController _duration = TextEditingController(
    text: formatDurationInput(widget.entry?.durationMinutes ?? 60),
  );

  late _EntryMode _mode =
      widget.span != null ||
          widget.event != null ||
          (widget.entry?.startedAt != null && widget.entry?.endedAt != null)
      ? _EntryMode.interval
      : _EntryMode.duration;

  late DateTime _day = widget.span != null
      ? DateTime(
          widget.span!.start.year,
          widget.span!.start.month,
          widget.span!.start.day,
        )
      : _dayOf(widget.entry);
  late DateTime _start =
      widget.event?.start ??
      widget.span?.start ??
      widget.entry?.startedAt ??
      _defaultStart();
  late DateTime _end =
      widget.event?.end ??
      widget.span?.end ??
      widget.entry?.endedAt ??
      _defaultStart().add(const Duration(hours: 1));

  /// An entry or a timer brings its own; a new entry starts wherever the sheet
  /// was opened from, and unfiled when that was nowhere in particular.
  late TimePlacement _placement = widget.entry != null || widget.timer != null
      ? TimePlacement(
          projectId: widget.entry?.projectId ?? widget.timer?.projectId,
          issueId: widget.entry?.issueId ?? widget.timer?.issueId,
        )
      : widget.placement ?? TimePlacement.unfiled;

  /// The names the two placement rows show. A caller that already knows them —
  /// the list, which has named the entry's project; an issue's time card —
  /// hands them in with [_TimeEntryForm.placement]; whatever is still missing is
  /// read once the sheet is open.
  late String? _projectLabel =
      widget.placement?.projectId == _placement.projectId
      ? widget.placement?.projectLabel
      : null;
  late String? _issueLabel = widget.placement?.issueId == _placement.issueId
      ? widget.placement?.issueLabel
      : null;

  /// Whether this edit files the entry somewhere else than it was. Only then
  /// does the save mention the placement — the server leaves it alone
  /// otherwise, which keeps an entry editable after its owner left the project
  /// it is filed under.
  bool get _placementMoved {
    final entry = widget.entry;
    return entry != null &&
        (entry.projectId != _placement.projectId ||
            entry.issueId != _placement.issueId);
  }

  /// Whether this sheet decides where the entry sits: a create always does, an
  /// edit only when it moves the entry.
  bool get _placesEntry => !_isEdit || _placementMoved;

  /// The default of the project the edited entry sat in, once read; see
  /// [TimePolicySnapshot.billableAfterMove] for why a record.
  ({bool? value})? _entryProjectDefault;

  late List<String> _tags = List.of(
    widget.entry?.tags ?? widget.timer?.tags ?? const <String>[],
  );

  /// Whether the tag field was opened and confirmed.
  ///
  /// A patch that mentions tags is an instruction to replace them, so an edit
  /// that only changes the duration must not mention them. Re-sending what was
  /// loaded looks harmless and is not: on an instance where only administrators
  /// may coin a word, an entry carrying a label from before the catalogue
  /// existed would be refused — its owner told to fix a tag they never touched,
  /// with no way through but to delete the label off their own record.
  bool _tagsTouched = false;

  /// What the billable switch was set to, or null while nobody touched it.
  ///
  /// Untouched, the save does not mention it, and the server applies the
  /// project's default (HIN-158) — the same rule [_tagsTouched] follows, and
  /// for the same reason: an edit that only fixes the duration must not pin a
  /// flag it never showed being changed.
  bool? _billable;

  /// The default of the project the entry is placed in, once read: null while
  /// it is being read, `(value: null)` when the project follows the instance.
  ({bool? value})? _projectDefault;

  /// The project [_projectDefault] belongs to, so a late answer for a project
  /// the person has since left is dropped.
  String? _billableReadFor;

  bool _saving = false;
  String? _error;

  bool get _isEdit => widget.entry != null;

  /// Whether this sheet is the last step of a stop rather than a form of its
  /// own. What differs: the interval is shown and not edited, the save is the
  /// stop, and cancelling leaves the timer running.
  bool get _isTimer => widget.timer != null;

  /// Whether this sheet takes a calendar event over. Like a timer, its
  /// interval is shown and not edited: the event says when, and the entry keeps
  /// pointing at it.
  bool get _isFromEvent => widget.event != null;

  // --- sharing (HIN-95) ------------------------------------------------------

  /// The description field, so the `+` picker hangs off it.
  final _descriptionKey = GlobalKey();

  /// People named with `+`, offered the entry once it is saved.
  final List<DirectoryUser> _mentioned = [];

  /// A `+` was typed while the entry sat on no project, which is where the
  /// people come from.
  bool _mentionNeedsProject = false;

  /// The description's length at the last change, so only typing a `+` opens
  /// the picker — not deleting back to one.
  late int _descriptionLength = _description.text.length;

  /// Whether this sheet may offer the entry to anybody: a new one is the
  /// reader's own, an edited one only when it is theirs.
  bool get _mayShare =>
      !_isEdit || (widget.meId != null && widget.entry!.userId == widget.meId);

  /// The project the people are found in.
  String? get _shareProjectId =>
      _isEdit ? widget.entry!.projectId : _placement.projectId;

  void _onDescriptionChanged(String value) {
    if (context.read<TimePolicyCubit>().state.requiredDescription) {
      _descriptionChanged(value);
    }
    final grew = value.length > _descriptionLength;
    _descriptionLength = value.length;
    final selection = _description.selection;
    final caret = selection.isCollapsed ? selection.baseOffset : -1;
    final typedPlus =
        grew &&
        caret >= 1 &&
        caret <= value.length &&
        value[caret - 1] == '+' &&
        (caret == 1 || value[caret - 2].trim().isEmpty);
    if (!typedPlus) {
      if (_mentionNeedsProject) setState(() => _mentionNeedsProject = false);
      return;
    }
    unawaited(_mention(caret - 1));
  }

  /// Opens the project's people for the `+` at [at], and puts the chosen
  /// name where the `+` was.
  Future<void> _mention(int at) async {
    if (!_mayShare) return;
    final projectId = _shareProjectId;
    if (projectId == null) {
      setState(() => _mentionNeedsProject = true);
      return;
    }
    final entries = context.read<TimeEntrySheetCubit>();
    final picked = await showPersonPicker(
      context,
      anchorRect: anchorRectOf(_descriptionKey) ?? Rect.zero,
      search: (query, page, size) =>
          entries.shareCandidates(projectId, query, page, size),
    );
    if (picked == null || !mounted) return;
    final text = _description.text;
    // Typed on while the picker was open: the `+` is not where it was.
    if (at >= text.length || text[at] != '+') return;
    final name = picked.displayName.isEmpty
        ? picked.username
        : picked.displayName;
    final replaced = text.replaceRange(at, at + 1, '$name ');
    _description.value = TextEditingValue(
      text: replaced,
      selection: TextSelection.collapsed(offset: at + name.length + 1),
    );
    _descriptionLength = replaced.length;
    if (context.read<TimePolicyCubit>().state.requiredDescription) {
      _descriptionChanged(replaced);
    }
    setState(() {
      if (!_mentioned.any((person) => person.id == picked.id)) {
        _mentioned.add(picked);
      }
    });
  }

  /// Offers the saved [entry] to the people named with `+`. The entry is saved
  /// either way; a refusal here is said, and the sheet closes regardless.
  Future<void> _shareMentioned(WorkItem entry) async {
    if (_mentioned.isEmpty || entry.projectId == null) return;
    final count = _mentioned.length;
    try {
      await context.read<TimeEntrySheetCubit>().share(entry.id, [
        for (final person in _mentioned) person.id,
      ]);
      if (!mounted) return;
      showGlassToast(
        context,
        context.t('time.share.sentCount', count: count),
        kind: GlassToastKind.success,
      );
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      showGlassToast(
        context,
        context.t(failure.message),
        kind: GlassToastKind.error,
      );
    }
  }

  Future<void> _openShare() async {
    final sent = await showShareEntrySheet(context, entry: widget.entry!);
    if (sent != true || !mounted) return;
    showGlassToast(
      context,
      context.t('time.share.sentToast'),
      kind: GlassToastKind.success,
    );
  }

  TimePolicySnapshot get _policy => context.watch<TimePolicyCubit>().state;

  @override
  void initState() {
    super.initState();
    _readProjectBillable();
    _readPlacementLabels();
  }

  /// Names the project and the issue the sheet opened on, where nobody handed
  /// them in.
  void _readPlacementLabels() {
    final projectId = _projectLabel == null ? _placement.projectId : null;
    final issueId = _issueLabel == null ? _placement.issueId : null;
    if (projectId == null && issueId == null) return;
    final asked = _placement;
    unawaited(
      context
          .read<PlacementPickerCubit>()
          .placementLabels(projectId: projectId, issueId: issueId)
          .then((names) {
            // Moved on in the meantime: these names are for where it was.
            if (!mounted || _placement != asked) return;
            setState(() {
              _projectLabel ??= names.project;
              _issueLabel ??= names.issue;
            });
          }),
    );
  }

  /// Reads the default of the project a new entry or a finishing timer is
  /// filed in. Not where the switch would not show it: an edit shows the
  /// entry's own flag, a timer still filed where it ran shows its own, and an
  /// event has no switch.
  void _readProjectBillable() {
    final projectId = _placement.projectId;
    _billableReadFor = projectId;
    _projectDefault = null;
    final entries = context.read<TimeEntrySheetCubit>();
    if (_isEdit) {
      final from = widget.entry!.projectId;
      // An edit in place shows the entry's own flag; only a move asks. The
      // cubit holds each project's answer, so asking again costs nothing.
      if (projectId == from) return;
      if (from != null && _entryProjectDefault == null) {
        unawaited(
          entries.projectDefaultBillable(from).then((billable) {
            if (!mounted) return;
            setState(() => _entryProjectDefault = (value: billable));
          }),
        );
      }
    }
    if (projectId == null) return;
    if (_timerFlagApplies) return;
    unawaited(
      entries.projectDefaultBillable(projectId).then((billable) {
        if (!mounted || _billableReadFor != projectId) return;
        setState(() => _projectDefault = (value: billable));
      }),
    );
  }

  /// What the switch shows: the person's choice, else what the server will
  /// store without one — the entry's flag on an edit, the timer's when
  /// somebody set it or while it is filed where it ran, otherwise the
  /// project's default or the instance's.
  bool _billableShown(TimePolicySnapshot policy) {
    final chosen = _billable;
    if (chosen != null) return chosen;
    final entry = widget.entry;
    if (entry != null) {
      return policy.billableAfterMove(
        entryBillable: entry.billable,
        fromProjectId: entry.projectId,
        toProjectId: _placement.projectId,
        fromDefault: _entryProjectDefault,
        toDefault: _projectDefault,
      );
    }
    return _timerFlagApplies
        ? widget.timer!.billable
        : _projectDefault?.value ?? policy.defaultBillable;
  }

  /// Whether the timer's own flag stands for this entry: somebody set it, or
  /// the entry is still filed where the timer ran. The project's default is
  /// then neither read nor shown.
  bool get _timerFlagApplies {
    final timer = widget.timer;
    return timer != null &&
        (timer.billableChosen || timer.projectId == _placement.projectId);
  }

  /// The day this entry will be filed on — the interval's start day when there
  /// is one, the picked day otherwise. The same rule the save applies, so the
  /// lock is judged against the day the server will judge.
  DateTime get _filedOn => _mode == _EntryMode.interval
      ? DateTime(_start.year, _start.month, _start.day)
      : _day;

  /// The i18n key of the first rule this form does not satisfy, or null.
  ///
  /// Shown before the save rather than after it. A required field the server
  /// alone knows about is a save that fails on a form that looked complete, and
  /// the person has to guess which of six fields the sentence is about.
  /// Why this entry cannot be saved at all, or null.
  ///
  /// Separate from [_unmet] because it is a different kind of answer. A missing
  /// tag is fixed by typing; a frozen day is not, and it is the one refusal that
  /// names somebody to ask and an act to perform — so it is rendered as the
  /// shared [LockNotice] rather than as a sentence, and the sheet's save button
  /// reads both.
  /// The freeze the server named when it refused this save, if it did.
  ///
  /// Held rather than shown once: the form stays open, and the reason it cannot be
  /// saved has to stay on it.
  TimeLockInfo? _refusedBy;

  TimeLockInfo? _lock(TimePolicySnapshot policy) {
    final entry = widget.entry;
    // How far back comes first, as it does on the server, and only for a day this
    // sheet is setting: an entry that already sits beyond the limit stays
    // editable in its other fields.
    final filed = _filedOn;
    final today = DateTime.now();
    if ((!_isEdit || !DateUtils.isSameDay(filed, entry?.date)) &&
        !policy.withinReach(filed, today)) {
      return TimeLockInfo(
        reason: 'maxDaysBack',
        lockDate: DateTime(
          today.year,
          today.month,
          today.day - policy.maxDaysBack,
        ),
      );
    }
    // A billed entry is frozen whatever its day (HIN-96).
    if (entry != null && entry.isInvoiced) {
      return TimeLockInfo(reason: 'invoice', entryId: entry.id);
    }
    // Both sides of the change, the way the server's gate is: moving an entry
    // *off* a frozen day or project changes it as surely as moving one onto
    // it. The project decides half the freeze — a period is somebody's hours
    // for one project — so each side is judged with its own.
    final sides = <(DateTime?, String?)>[
      (_filedOn, _placement.projectId),
      if (entry != null) (entry.date, entry.projectId),
    ];
    for (final (day, projectId) in sides) {
      final lock = policy.lockFor(
        day,
        projectId: projectId,
        entryId: entry?.id,
      );
      if (lock != null) return lock;
    }
    return null;
  }

  String? _unmet(TimePolicySnapshot policy) {
    return policy.unmetBy(
      projectId: _placement.projectId,
      issueId: _placement.issueId,
      description: _description.text,
      tags: _tags,
      // Only a create or a move settles the placement; an edit in place is not
      // held to a rule it never touched. See [TimePolicySnapshot.unmetBy].
      placement: _placesEntry,
    );
  }

  static DateTime _dayOf(WorkItem? entry) {
    final date = entry?.date ?? DateTime.now();
    return DateTime(date.year, date.month, date.day);
  }

  /// The earlier of the first recordable day and the day of [shown], so a
  /// picker opened on an entry older than the limit starts where the entry is
  /// instead of refusing to open.
  static DateTime _earliest(DateTime first, DateTime shown) {
    final day = DateTime(shown.year, shown.month, shown.day);
    return day.isBefore(first) ? day : first;
  }

  /// An hour ago, on the hour — the start somebody correcting a forgotten entry
  /// is most likely to be adjusting from.
  static DateTime _defaultStart() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, now.hour);
  }

  @override
  void dispose() {
    _description.dispose();
    _duration.dispose();
    super.dispose();
  }

  /// The minutes the form currently describes, or null when it describes none.
  int? get _minutes => switch (_mode) {
    _EntryMode.duration => parseDurationInput(_duration.text),
    _EntryMode.interval =>
      _end.isAfter(_start) ? _end.difference(_start).inMinutes : null,
  };

  /// The same number as the summary line says it out loud.
  ///
  /// A timer stopped inside the minute it started measured no whole minute, and
  /// the summary would read "0 min" for an entry the server is about to file as
  /// one: it floors at one, because an entry may not be worth nothing. Showing
  /// the figure that will be stored is the honest half of a form whose length
  /// is not its own to decide.
  int? get _minutesShown => _isTimer && (_minutes ?? 0) < 1 ? 1 : _minutes;

  /// What saving would add to the issue and the project: the whole entry, or
  /// for an edit in place only the difference to what it had (HIN-153).
  int get _pendingMinutes {
    final minutes = _minutesShown ?? 0;
    final before = widget.entry;
    // Moved, all of it lands somewhere new.
    if (before == null || _placementMoved) return minutes;
    return minutes - before.durationMinutes;
  }

  Future<void> _save() async {
    final minutes = _minutes;
    // Not for a timer: its length is the server's arithmetic, and the server
    // floors it at one minute. Judged here, a timer started and stopped inside
    // the same minute would be refused by a form that cannot change what it is
    // refusing — with the clock still running behind it.
    if (!_isTimer) {
      if (minutes == null || minutes < 1) {
        setState(
          () => _error = _mode == _EntryMode.duration
              ? 'time.error.duration'
              : 'time.error.interval',
        );
        return;
      }
      if (minutes > 24 * 60) {
        setState(() => _error = 'time.error.tooLong');
        return;
      }
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final entries = context.read<TimeEntrySheetCubit>();
    final interval = _mode == _EntryMode.interval;
    final draft = TimeEntryDraft(
      // A create always places the entry; an edit only when it moves it.
      projectId: _placesEntry ? _placement.projectId : null,
      issueId: _placesEntry ? _placement.issueId : null,
      movesPlacement: _placementMoved,
      // One of the two, never both: sending a duration alongside an interval
      // would leave the server to pick a winner, and the pair already defines
      // the length.
      durationMinutes: interval ? null : minutes,
      // The reporting day, always — including for an interval, where it is the
      // day the interval starts on.
      //
      // It used to be omitted here, and the server leaves a field a patch does
      // not mention alone. So moving an entry's hours from the 10th to the 20th
      // left it *filed* on the 10th: the month cell and the timesheet went on
      // counting it there, while the hour canvas — which places a block where
      // its hours are — drew it on neither day. Hours that exist, invisible in
      // the view people check their week in.
      //
      // The start's own day, read off the local wall clock the picker returned,
      // so an interval that crosses midnight files where it began — which is
      // what the running timer does too.
      date: interval ? DateTime(_start.year, _start.month, _start.day) : _day,
      startedAt: interval ? _start : null,
      endedAt: interval ? _end : null,
      description: _description.text.trim(),
      // Only what this sheet was asked to change: see [_tagsTouched]. On a
      // create every field is mentioned anyway.
      tags: _isEdit && !_tagsTouched ? null : _tags,
      billable: _billable,
    );
    try {
      final saved = _isTimer
          ? await _stopTimer()
          : _isFromEvent
          ? SavedTimeEntry(
              entry: await entries.convert(
                widget.event!.id,
                CalendarConversion(
                  projectId: _placement.projectId,
                  issueId: _placement.issueId,
                  tags: _tags,
                  billable: _billable,
                  description: _description.text.trim(),
                ),
              ),
            )
          : _isEdit
          ? await entries.update(widget.entry!.id, draft)
          : await entries.create(draft);
      if (!mounted) return;
      // A stop that the server refused answered null and said why in the cubit;
      // the sheet stays open with the sentence rather than closing on nothing.
      if (saved == null) return;
      await _shareMentioned(saved.entry);
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } catch (failure) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        // A refusal that names a freeze becomes the notice, not a sentence at the
        // bottom of the form: the app's own copy of the rules can be a moment out
        // of date — somebody else's approval landing between the last policy read
        // and this save — and then the server's answer is the authority, and it
        // carries who can lift it and the way back.
        _refusedBy = failure is ApiFailure
            ? lockFromFailure(failure, entryId: widget.entry?.id)
            : null;
        _error = _refusedBy != null ? null : failure.toString();
      });
    }
  }

  /// Ends the running timer with what this form collected.
  ///
  /// One request, not a create followed by a discard: the entry a timer files
  /// carries the timer's own id, which is what makes a retried stop answer with
  /// the entry the first attempt made instead of writing a second one. Filing it
  /// by hand and then throwing the timer away would give that up — and would
  /// leave a duplicate behind whenever the second of the two calls failed.
  ///
  /// Billable only once the switch was touched, so an untouched one leaves the
  /// server to apply the timer's own flag or the default of where it is filed.
  Future<SavedTimeEntry?> _stopTimer() async {
    final cubit = context.read<TimerCubit>();
    final saved = await cubit.stop(
      // The end this form is showing, which is when stop was pressed — not when
      // the last required field was finally typed.
      endedAt: _end,
      projectId: _placement.projectId,
      issueId: _placement.issueId,
      description: _description.text.trim(),
      // Only what this sheet was asked to change, as on an edit. Sent, the
      // timer's own tags go back through the catalogue on the way out — and
      // that is the one thing that could make a timer *unstoppable*: a
      // required field can refuse a stop too, but that refusal names a field
      // and this form can answer it, while a tag deleted from the catalogue
      // mid-run refuses every stop with no way to answer at all. The timer
      // resolved them when it started; re-resolving them buys nothing.
      tags: _tagsTouched ? _tags : null,
      billable: _billable,
    );
    if (saved == null && mounted) {
      // Inline, although [TimerSignals] toasts the same sentence app-wide. A
      // modal that stays open owes an answer inside itself: the toast lands
      // behind the sheet's own blur, and a refusal has to be readable next to
      // the field it is about.
      setState(() {
        _saving = false;
        _error = cubit.state.errorMessage ?? 'errors.unexpected';
      });
    }
    return saved;
  }

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final policy = _policy;
    final unmet = _unmet(policy);
    // The server's answer wins over the app's: it is later, and it is the one
    // that actually refused.
    final lock = _refusedBy ?? _lock(policy);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlassModalHeader(
          icon: _isTimer
              ? LucideIcons.square
              : _isFromEvent
              ? LucideIcons.calendarCheck
              : LucideIcons.clock,
          title: context.t(
            _isTimer
                ? 'time.timer.finish'
                : _isFromEvent
                ? 'time.calendarEvents.takeOverTitle'
                : _isEdit
                ? 'time.entry.edit'
                : 'time.entry.new',
          ),
          subtitle: context.t(
            _isTimer
                ? 'time.timer.finishHint'
                : _isFromEvent
                ? 'time.calendarEvents.takeOverHint'
                : 'time.entry.subtitle',
          ),
          // Deleting lives in the header rather than beside Save.
          //
          // It is here at all because this sheet is the *only* way into an entry
          // from the calendar: the grid has no row menu, so a block opened there
          // could be corrected in every way except undone. And it is here rather
          // than in the footer because a destructive action next to the button
          // people press without reading is how the wrong one gets pressed —
          // and because one icon in a row that already exists needs no room of
          // its own, which is what makes it survive a phone.
          //
          // Off entirely while a timer is being finished: there is no entry yet
          // to remove, and the way out of that sheet is Cancel.
          actions: [
            // Sharing (HIN-95): one's own entry on a project, which is where
            // the people it may go to come from.
            if (_isEdit &&
                !_isTimer &&
                _mayShare &&
                widget.entry!.projectId != null)
              IconButton(
                tooltip: context.t('time.share.action'),
                icon: Icon(
                  LucideIcons.userPlus,
                  size: 19,
                  color: _saving ? AppColors.inkFaint : AppColors.inkSoft,
                ),
                onPressed: _saving ? null : () => unawaited(_openShare()),
              ),
            if (_isEdit && !_isTimer)
              IconButton(
                tooltip: lock == null
                    ? context.t('common.delete')
                    : LockNotice.reasonOf(context, lock),
                icon: Icon(
                  LucideIcons.trash2,
                  size: 19,
                  // Grey rather than red when it cannot be pressed: a red
                  // disabled button reads as a warning about what just happened
                  // instead of a door that is shut.
                  color: lock == null && !_saving
                      ? AppColors.danger
                      : AppColors.inkFaint,
                ),
                // The same gate the server applies — `delete` goes through
                // `assertWritable` like every other write — so a frozen day
                // refuses here instead of after the confirmation.
                onPressed: _saving || lock != null ? null : _delete,
              ),
          ],
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                KeyedSubtree(
                  key: _descriptionKey,
                  child: TextField(
                    controller: _description,
                    // Not for an event: its title is already here, and a
                    // keyboard would cover the placement it is opened to choose.
                    autofocus: !_isEdit && !_isFromEvent,
                    maxLength: 2000,
                    maxLines: 2,
                    minLines: 1,
                    // The save gate depends on whether this is empty — not on
                    // what it says — so the form is rebuilt when that flips and
                    // not once per keystroke. A typed `+` opens the people of
                    // the entry's project (HIN-95).
                    onChanged: _onDescriptionChanged,
                    decoration: InputDecoration(
                      labelText: _required(
                        context.t('time.entry.description'),
                        policy.requiredDescription,
                      ),
                      // Said only where it works: one's own entry on a project.
                      helperText: _mayShare && _shareProjectId != null
                          ? context.t('time.share.mentionHint')
                          : null,
                      helperMaxLines: 2,
                      counterText: '',
                    ),
                  ),
                ),
                if (_mentionNeedsProject) ...[
                  const SizedBox(height: 8),
                  _PolicyNote(
                    text: context.t('time.share.mentionNeedsProject'),
                  ),
                ],
                if (_mentioned.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    context.t('time.share.mentioned'),
                    style: TextStyle(
                      fontSize: AppType.caption,
                      fontWeight: FontWeight.w600,
                      color: AppColors.inkSoft,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final person in _mentioned)
                        InputChip(
                          label: Text(
                            person.displayName.isEmpty
                                ? person.username
                                : person.displayName,
                          ),
                          deleteButtonTooltipMessage: context.t(
                            'time.share.removePerson',
                          ),
                          onDeleted: _saving
                              ? null
                              : () => setState(() => _mentioned.remove(person)),
                        ),
                    ],
                  ),
                ],
                // Where the entry is filed, in two rows because they are two
                // questions: the project, and optionally an issue inside it.
                // On every shape of the sheet — an entry the timer filed
                // unfiled is assigned afterwards right here.
                const SizedBox(height: 14),
                KeyedSubtree(
                  key: _projectKey,
                  child: FieldButton(
                    // One icon per field, whatever it holds: the icon says
                    // which field this is, the text what is in it.
                    icon: LucideIcons.folder,
                    label: _required(
                      context.t('time.entry.project'),
                      policy.requiresPlacement,
                    ),
                    value: _placement.projectId == null
                        ? context.t('time.placement.none')
                        : _projectLabel ?? context.t('time.placement.assigned'),
                    empty: _placement.projectId == null,
                    onTap: _pickProject,
                  ),
                ),
                const SizedBox(height: 12),
                KeyedSubtree(
                  key: _issueKey,
                  child: FieldButton(
                    icon: LucideIcons.circleCheckBig,
                    label: _required(
                      context.t('time.entry.issue'),
                      policy.requiredIssue,
                    ),
                    value: _placement.issueId == null
                        ? context.t('time.placement.noIssue')
                        : _issueLabel ?? context.t('time.placement.assigned'),
                    empty: _placement.issueId == null,
                    onTap: _pickIssue,
                  ),
                ),
                const SizedBox(height: 14),
                // A timer's interval is not a field. It came off the clock, and
                // the two shapes below are the choice between typing a length
                // and typing hours — neither of which is what just happened.
                // Correcting it afterwards is what the entry's own editor is
                // for, where the times can move without the stop having to.
                if (_isTimer || _isFromEvent) ...[
                  _MeasuredInterval(
                    start: _start,
                    end: _end,
                    labelKey: _isFromEvent
                        ? 'time.calendarEvents.fromCalendar'
                        : 'time.entry.measured',
                  ),
                ] else ...[
                  _ModeToggle(
                    mode: _mode,
                    onChanged: (mode) => setState(() {
                      _mode = mode;
                      _error = null;
                    }),
                  ),
                  const SizedBox(height: 12),
                  if (_mode == _EntryMode.duration) ...[
                    FieldButton(
                      icon: LucideIcons.calendar,
                      label: context.t('time.entry.day'),
                      value: localizations.formatFullDate(_day),
                      onTap: _pickDay,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _duration,
                            textInputAction: TextInputAction.done,
                            onChanged: (_) => setState(() => _error = null),
                            decoration: InputDecoration(
                              labelText: context.t('time.entry.duration'),
                              // The parser accepts far more than this, but a hint
                              // has to fit: these three are the notations people
                              // reach for first.
                              hintText: '1h 30m · 90m · 1:30',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: context.t('time.entry.pickDuration'),
                          onPressed: _pickDuration,
                          icon: const Icon(LucideIcons.hourglass, size: 18),
                        ),
                      ],
                    ),
                  ] else ...[
                    FieldButton(
                      icon: LucideIcons.play,
                      label: context.t('time.entry.start'),
                      value: _formatMoment(context, _start),
                      onTap: () => _pickMoment(isStart: true),
                    ),
                    const SizedBox(height: 12),
                    FieldButton(
                      icon: LucideIcons.square,
                      label: context.t('time.entry.end'),
                      value: _formatMoment(context, _end),
                      onTap: () => _pickMoment(isStart: false),
                    ),
                  ],
                ],
                const SizedBox(height: 12),
                KeyedSubtree(
                  key: _tagsKey,
                  child: FieldButton(
                    icon: LucideIcons.tag,
                    label: _required(
                      context.t('time.entry.tags'),
                      policy.requiredTag,
                    ),
                    value: _tags.isEmpty
                        ? context.t('time.tags.none')
                        : _tags.join(' · '),
                    onTap: () => _pickTags(policy),
                  ),
                ),
                // Whether the hours count as revenue: the money budget and
                // the billing report read it (HIN-158).
                SettingRow(
                  icon: LucideIcons.banknote,
                  label: context.t('time.billable'),
                  trailing: HiveSwitch(
                    value: _billableShown(policy),
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _billable = value),
                  ),
                ),
                _Summary(minutes: _minutesShown, error: _error),
                // What this entry does to the issue's estimate and the
                // project's budget, before it is saved (HIN-153). Advice only:
                // the save button stays as it is.
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: EntryBudgetNotes(
                    projectId: _placement.projectId,
                    issueId: _placement.issueId,
                    issueLabel: _placement.issueId == null
                        ? null
                        : (_issueLabel ?? context.t('budget.subject.issue')),
                    projectLabel:
                        _projectLabel ?? context.t('budget.subject.project'),
                    pendingMinutes: _pendingMinutes,
                  ),
                ),
                if (lock != null) ...[
                  const SizedBox(height: 14),
                  LockNotice(
                    lock: lock,
                    compact: true,
                    day: _filedOn,
                    // Asking for a correction leaves nothing to save here, so the
                    // sheet closes: keeping it open over a request that changes
                    // nothing reads as if the request had failed. Asking for a
                    // day keeps it open, with what was typed, for another day.
                    onRequested: () => Navigator.of(context).maybePop(),
                  ),
                  if (lock.entryId case final entryId?)
                    OwnCorrectionRequests(entryId: entryId),
                ],
                if (unmet != null) ...[
                  const SizedBox(height: 8),
                  // Under the total, not instead of it: the sheet is asking for a
                  // tag, and the ninety minutes somebody was checking should not
                  // leave the screen to say so.
                  _PolicyNote(text: context.t(unmet)),
                ],
              ],
            ),
          ),
        ),
        GlassModalFooter(
          confirmLabel: context.t(
            _isTimer
                ? 'time.timer.stop'
                : _isFromEvent
                ? 'time.calendarEvents.takeOver'
                : 'common.save',
          ),
          busy: _saving,
          onConfirm: _saving || unmet != null || lock != null ? null : _save,
        ),
      ],
    );
  }

  /// Removes the entry this sheet is editing, then closes.
  ///
  /// The page behind is told through [_TimeEntryForm.onDeleted] rather than
  /// through the result: the sheet resolves to a *saved* entry, and there is no
  /// longer one to hand back. It closes on the way out either way — an entry
  /// that is gone has nothing left to edit.
  Future<void> _delete() async {
    final entry = widget.entry;
    if (entry == null) return;
    final removed = await confirmAndDeleteTimeEntry(
      context,
      entry,
      delete: context.read<TimeEntrySheetCubit>().delete,
    );
    if (!removed || !mounted) return;
    widget.onDeleted?.call();
    Navigator.of(context).pop();
  }

  String _formatMoment(BuildContext context, DateTime moment) {
    final localizations = MaterialLocalizations.of(context);
    return '${localizations.formatMediumDate(moment)} · '
        '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(moment), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}';
  }

  Future<void> _pickProject() async {
    final picked = await showTimeProjectPicker(
      context,
      // The row's own rectangle: on a wide window the picker hangs off the
      // field being edited, on a phone it is a sheet.
      anchorRect: anchorRectOf(_projectKey),
      currentProjectId: _placement.projectId,
    );
    if (picked == null || !mounted) return;
    // Another project lets go of the issue, which belonged to the old one;
    // the same project keeps it.
    _place(
      picked.projectId == _placement.projectId
          ? _placement
          : TimePlacement(projectId: picked.projectId),
      projectLabel: picked.projectId == _placement.projectId
          ? _projectLabel
          : picked.projectLabel,
      issueLabel: picked.projectId == _placement.projectId ? _issueLabel : null,
    );
  }

  Future<void> _pickIssue() async {
    final picked = await showTimeIssuePicker(
      context,
      anchorRect: anchorRectOf(_issueKey),
      // Inside the entry's project when it has one: an issue elsewhere would
      // quietly move the entry along with it.
      projectId: _placement.projectId,
      projectLabel: _projectLabel,
      currentIssueId: _placement.issueId,
    );
    if (picked == null || !mounted) return;
    final sameProject = picked.projectId == _placement.projectId;
    _place(
      TimePlacement(projectId: picked.projectId, issueId: picked.issueId),
      // An issue brings its project; its name is read if the search did not
      // already know it.
      projectLabel: picked.projectLabel ?? (sameProject ? _projectLabel : null),
      issueLabel: picked.issueLabel,
    );
    if (_projectLabel == null && picked.projectId != null) {
      _readPlacementLabels();
    }
  }

  void _place(
    TimePlacement placement, {
    String? projectLabel,
    String? issueLabel,
  }) {
    setState(() {
      // The people named with `+` were found in the project the entry had;
      // another project may not have them.
      final moved = placement.projectId != _placement.projectId;
      if (moved) _mentioned.clear();
      _placement = placement;
      _projectLabel = projectLabel;
      _issueLabel = issueLabel;
      _refusedBy = null;
      if (moved) _readProjectBillable();
    });
  }

  Future<void> _pickTags(TimePolicySnapshot policy) async {
    final picked = await showTimeTagPicker(
      context,
      anchorRect: anchorRectOf(_tagsKey),
      selected: _tags,
      // Whether a new word may be coined here is the operator's decision. The
      // row is absent rather than shown and refused.
      canCreate: !policy.limitTagAccess,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _tags = picked;
      _tagsTouched = true;
    });
  }

  /// A label with the marker that says the operator requires this field.
  static String _required(String label, bool required) =>
      required ? '$label *' : label;

  /// Whether the description was empty at the last rebuild.
  bool _descriptionWasEmpty = true;

  void _descriptionChanged(String value) {
    final empty = value.trim().isEmpty;
    if (empty == _descriptionWasEmpty) return;
    setState(() => _descriptionWasEmpty = empty);
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final policy = context.read<TimePolicyCubit>().state;
    final picked = await showGlassDatePicker(
      context,
      initialDate: _day,
      // The same window the server enforces, so the picker cannot offer a day
      // the save would refuse — including an older span opened for everyone or
      // for this person, with the days in between greyed out.
      firstDate: _earliest(policy.firstRecordableDay(now), _day),
      lastDate: DateTime(now.year, now.month, now.day),
      selectableDayPredicate: (day) => policy.withinReach(day, now),
      // The way to a day the picker does not offer.
      footerAction: GlassPickerAction(
        label: context.t('time.lock.requestOlderDays'),
        icon: LucideIcons.calendarPlus,
        onTap: () => unawaited(
          requestOlderDays(
            context,
            requestBackfill: context.read<TimeRequestsCubit>().requestBackfill,
          ),
        ),
      ),
      title: context.t('time.entry.day'),
    );
    if (picked == null || !mounted) return;
    setState(() => _day = DateTime(picked.year, picked.month, picked.day));
  }

  Future<void> _pickDuration() async {
    final picked = await showGlassDurationPicker(
      context,
      initialMinutes: _minutes ?? 60,
      title: context.t('time.entry.duration'),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _duration.text = formatDurationInput(picked);
      _error = null;
    });
  }

  Future<void> _pickMoment({required bool isStart}) async {
    final now = DateTime.now();
    final picked = await showGlassDateTimePicker(
      context,
      initial: isStart ? _start : _end,
      firstDate: _earliest(
        context.read<TimePolicyCubit>().state.firstRecordableDay(now),
        isStart ? _start : _end,
      ),
      // A day either side of today: an entry may not be in the future, but an
      // end at 00:30 belongs to a start on the previous evening.
      lastDate: DateTime(now.year, now.month, now.day + 1),
      title: context.t(isStart ? 'time.entry.start' : 'time.entry.end'),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        // Moving the start drags the end with it rather than silently making
        // the entry invalid — the length is what the person was keeping.
        final length = _end.difference(_start);
        _start = picked;
        if (!_end.isAfter(_start)) _end = _start.add(length);
      } else {
        _end = picked;
      }
      _error = null;
    });
  }
}

class _ModeToggle extends StatelessWidget {
  const _ModeToggle({required this.mode, required this.onChanged});

  final _EntryMode mode;
  final ValueChanged<_EntryMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _ModeButton(
            icon: LucideIcons.hourglass,
            label: context.t('time.entry.modeDuration'),
            selected: mode == _EntryMode.duration,
            onTap: () => onChanged(_EntryMode.duration),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ModeButton(
            icon: LucideIcons.clock,
            label: context.t('time.entry.modeInterval'),
            selected: mode == _EntryMode.interval,
            onTap: () => onChanged(_EntryMode.interval),
          ),
        ),
      ],
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? AppColors.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(AppTheme.radiusControl),
            border: Border.all(
              color: selected ? AppColors.accentLine : GlassFieldStyle.rim,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: selected ? AppColors.accentInk : AppColors.inkSoft,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.label,
                    fontWeight: FontWeight.w600,
                    color: selected ? AppColors.accentInk : AppColors.inkSoft,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// What the form currently adds up to, or why it does not add up.
/// The rule this sheet cannot satisfy yet, said under the total rather than in
/// place of it.
///
/// A different tone from [_Summary]'s error, deliberately: an unparseable
/// duration is a mistake in what was typed, an unmet policy is the operator's
/// rule arriving at somebody who has done nothing wrong.
class _PolicyNote extends StatelessWidget {
  const _PolicyNote({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(LucideIcons.info, size: 15, color: AppColors.inkSoft),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          text,
          style: TextStyle(fontSize: AppType.label, color: AppColors.inkSoft),
        ),
      ),
    ],
  );
}

class _Summary extends StatelessWidget {
  const _Summary({required this.minutes, this.error});

  final int? minutes;
  final String? error;

  @override
  Widget build(BuildContext context) {
    if (error != null) {
      return Row(
        children: [
          const Icon(
            LucideIcons.triangleAlert,
            size: 15,
            color: AppColors.danger,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              context.t(error!),
              style: TextStyle(
                fontSize: AppType.label,
                color: AppColors.dangerInk,
              ),
            ),
          ),
        ],
      );
    }
    return Row(
      children: [
        Icon(LucideIcons.equal, size: 15, color: AppColors.inkFaint),
        const SizedBox(width: 8),
        Text(
          fmtDuration(context, minutes),
          style: TextStyle(
            fontSize: AppType.label,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
      ],
    );
  }
}

/// The interval a timer measured: shown, not offered for editing.
///
/// A row rather than the two [FieldButton]s the interval mode uses, because
/// those are controls and this is a fact. Nothing here can be changed by the
/// person reading it — the stop carries the timer's own start, so a picker would
/// be a control that closes and changes nothing.
class _MeasuredInterval extends StatelessWidget {
  const _MeasuredInterval({
    required this.start,
    required this.end,
    this.labelKey = 'time.entry.measured',
  });

  final DateTime start;
  final DateTime end;

  /// What the interval is: measured by a timer, or taken from a calendar.
  final String labelKey;

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    String at(DateTime moment) => localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(moment),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: GlassFieldStyle.decoration,
      child: Row(
        children: [
          Icon(LucideIcons.timer, size: 16, color: AppColors.inkSoft),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(context.t(labelKey), style: GlassFieldStyle.caption),
                const SizedBox(height: 2),
                Text(
                  '${localizations.formatMediumDate(start)} · '
                  '${at(start)} – ${at(end)}',
                  style: GlassFieldStyle.value,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
