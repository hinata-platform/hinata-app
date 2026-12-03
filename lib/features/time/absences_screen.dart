/// Days away, where time is planned: the time module's fifth view (HIN-117).
///
/// Absences used to be entered on the account page, a long way from the
/// calendar they show up in. Here they sit beside the list, the calendar and
/// the timesheet: one's own absences with their balances, searchable and in
/// either order; the requests somebody made and what became of them; and the
/// ones waiting for the reader's decision. The calendar opens the same sheet
/// from the day an absence falls on, so this is a list of the same things, not
/// a second place with its own rules.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/router/linked_target.dart';
import '../../core/api/api_client.dart';
import '../../core/blocs/app_config_bloc.dart';
import '../../core/blocs/auth_bloc.dart';
import '../../core/blocs/my_absences_cubit.dart';
import '../../core/blocs/paged_cubit.dart';
import '../../core/blocs/time_policy_cubit.dart';
import '../../core/i18n/i18n.dart';
import '../../core/models/absence_models.dart';
import '../../core/models/absence_request_models.dart';
import '../../core/models/availability_models.dart';
import '../../core/repositories/absence_repository.dart';
import '../../core/repositories/availability_repository.dart';
import '../../core/responsive/responsive.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/glass_filter_bar.dart';
import '../../core/widgets/glass_popup_menu.dart';
import '../../core/widgets/glass_scope_row.dart';
import '../../core/widgets/hive_empty_state.dart';
import '../../core/widgets/hive_loader.dart';
import '../../core/widgets/hive_widgets.dart' show PrimaryButton;
import '../../core/widgets/soft_card.dart';
import '../absences/absence_actions.dart';
import '../absences/absence_balances_panel.dart';
import '../absences/absence_labels.dart';
import '../absences/absence_request_widgets.dart';
import '../absences/team_absence_calendar.dart';
import '../shell/page_chrome.dart';
import '../sprint/modals/glass_modal.dart';
import 'day_marks.dart' show timeOffIcon;
import 'time_absences_cubit.dart';
import 'time_views.dart';
import '../../core/theme/app_type.dart';

/// The reader's own absences.
const String kAbsenceScopeMine = 'mine';

/// The requests the reader made, and what became of each.
const String kAbsenceScopeRequests = 'requests';

/// The requests waiting for the reader's decision.
const String kAbsenceScopeInbox = 'inbox';

/// This year's entitlements, what is taken, what is planned, and the journal
/// behind each number. A list of its own rather than a block above the
/// absences: it is tall, and it pushed the search and the filters of the list
/// it sat on off the screen.
const String kAbsenceScopeBalances = 'balances';

/// Who in a group is away when (HIN-118). Only while the operator switched the
/// team calendar on; otherwise the pill is not there and the scope falls back.
const String kAbsenceScopeTeam = 'team';

class TimeAbsencesScreen extends StatelessWidget {
  const TimeAbsencesScreen({
    super.key,
    this.scope,
    this.requestId,
    this.typeId,
    this.visit,
  });

  /// Which list the page opens on — a notification about somebody's request
  /// links to [kAbsenceScopeInbox], one about the reader's own to
  /// [kAbsenceScopeRequests].
  final String? scope;

  /// The request a link names (`?request=`): its sheet opens over the page.
  final String? requestId;

  /// The absence type a link names (`?type=`): the form for a new request
  /// opens with that type picked.
  final String? typeId;

  /// The navigation that named [requestId] or [typeId] (see [LinkedTarget]).
  final LinkVisit? visit;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => TimeAbsencesCubit(
      context.read<AvailabilityRepository>(),
      context.read<AbsenceRepository>(),
    ),
    child: _TimeAbsencesView(
      scope: scope,
      requestId: requestId,
      typeId: typeId,
      visit: visit,
    ),
  );
}

class _TimeAbsencesView extends StatefulWidget {
  const _TimeAbsencesView({
    this.scope,
    this.requestId,
    this.typeId,
    this.visit,
  });

  final String? scope;
  final String? requestId;
  final String? typeId;
  final LinkVisit? visit;

  @override
  State<_TimeAbsencesView> createState() => _TimeAbsencesViewState();
}

class _TimeAbsencesViewState extends State<_TimeAbsencesView> {
  final _scroll = ScrollController();
  final _search = TextEditingController();
  Timer? _searchDebounce;

  late String _scope = _initialScope();

  late final PagedCubit<TimeOff> _absences;

  /// One per list rather than one that swaps its question: switching between
  /// them and back re-read page one and threw away everything scrolled.
  late final PagedCubit<AbsenceRequest> _myRequests;
  late final PagedCubit<AbsenceRequest> _inbox;

  /// The requests of the list on screen.
  PagedCubit<AbsenceRequest> get _requests =>
      _shownScope == kAbsenceScopeInbox ? _inbox : _myRequests;

  String _query = '';

  /// Whether the phone's docked row shows the search field instead of the
  /// filters. See [GlassSearchDock].
  bool _searching = false;
  DateTimeRange? _range;
  String? _typeId;
  TimeOffType? _plainType;
  bool _oldestFirst = false;

  String? get _meId => context.read<AuthBloc>().state.user?.id;

  /// The list actually on screen. Without absence management there is one —
  /// the absences themselves — and a link from an old notification naming a
  /// scope that does not exist here must not leave the page loading one list
  /// while it draws another.
  String get _shownScope {
    if (!_managed) return kAbsenceScopeMine;
    if (_scope == kAbsenceScopeTeam && !_teamCalendar) return kAbsenceScopeMine;
    return _scope;
  }

  bool get _teamCalendar =>
      context.read<TimePolicyCubit>().state.absenceCalendar.isOn;

  bool get _managed =>
      context.read<AppConfigBloc>().state.meta?.absenceManagement ?? false;

  String _initialScope() {
    final wanted = widget.scope;
    return wanted == kAbsenceScopeRequests ||
            wanted == kAbsenceScopeInbox ||
            wanted == kAbsenceScopeBalances ||
            wanted == kAbsenceScopeTeam
        ? wanted!
        : kAbsenceScopeMine;
  }

  @override
  void initState() {
    super.initState();
    _absences = PagedCubit<TimeOff>(
      (page, size) => context.read<TimeAbsencesCubit>().timeOff(
        from: _range?.start,
        to: _range?.end,
        query: _query,
        typeId: _typeId,
        type: _plainType,
        oldestFirst: _oldestFirst,
        page: page,
        size: size,
      ),
      pageSize: 30,
      keyOf: (absence) => absence.id ?? absence.from.toIso8601String(),
    );
    _myRequests = PagedCubit<AbsenceRequest>(
      (page, size) =>
          context.read<TimeAbsencesCubit>().myRequests(page: page, size: size),
      pageSize: 25,
      keyOf: (request) => request.id,
    );
    _inbox = PagedCubit<AbsenceRequest>(
      (page, size) =>
          context.read<TimeAbsencesCubit>().inbox(page: page, size: size),
      pageSize: 25,
      keyOf: (request) => request.id,
    );
    _scroll.addListener(_onScroll);
    unawaited(context.read<MyAbsencesCubit>().ensureLoaded(managed: _managed));
    if (_managed) unawaited(context.read<TimePolicyCubit>().ensureLoaded());
    unawaited(_reload());
    _openLinked();
  }

  @override
  void didUpdateWidget(covariant _TimeAbsencesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A notification tapped while the page is open: the route stays, the
    // scope it names changes.
    if (widget.scope != oldWidget.scope) _switchScope(_initialScope());
    _openLinked();
  }

  /// The request a link names, and the type of a new request one names.
  late final _linkedRequest = LinkedTarget<String>(this);
  late final _linkedType = LinkedTarget<String>(this);

  /// What a link asks for once the page is on screen: the request it names,
  /// or a new request of the type it names, once per visit of the link.
  /// Without absence management there are no requests, and a new absence is
  /// entered without a type.
  void _openLinked() {
    final visit = widget.visit;
    if (_linkedRequest.take(widget.requestId, visit)) {
      _linkedRequest.openWhen(
        ready: true,
        open: (id) {
          if (_managed) unawaited(_openRequest(id));
        },
      );
    } else if (_linkedType.take(widget.typeId, visit)) {
      _linkedType.openWhen(
        ready: true,
        open: (id) => unawaited(askForAbsence(context, typeId: id)),
      );
    }
  }

  Future<void> _openRequest(String requestId) async {
    try {
      final request = await context.read<TimeAbsencesCubit>().request(
        requestId,
      );
      if (!mounted) return;
      await openAbsence(context, AbsenceTarget.requested(request));
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      showGlassErrorToast(context, context.t(failure.message));
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    _searchDebounce?.cancel();
    unawaited(_absences.close());
    unawaited(_myRequests.close());
    unawaited(_inbox.close());
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients ||
        _shownScope == kAbsenceScopeBalances ||
        _shownScope == kAbsenceScopeTeam) {
      return;
    }
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 400) {
      unawaited(
        _shownScope == kAbsenceScopeMine
            ? _absences.loadMore()
            : _requests.loadMore(),
      );
    }
  }

  Future<void> _reload() => switch (_shownScope) {
    // The balances and the team calendar read themselves, in what draws them.
    kAbsenceScopeBalances || kAbsenceScopeTeam => Future<void>.value(),
    kAbsenceScopeMine => _absences.load(),
    _ => _requests.load(),
  };

  void _switchScope(String scope) {
    if (_scope == scope) return;
    setState(() {
      _scope = scope;
      // The docked search belongs to the absences; another list docks only
      // the scope, and coming back finds the filters, with the search button
      // still washed if a query is set.
      _searching = false;
    });
    // Only a list that has nothing yet: each keeps its own pages, so coming
    // back to one is the rows that were already there, where they were.
    if (scope == kAbsenceScopeBalances || scope == kAbsenceScopeTeam) return;
    final cubit = scope == kAbsenceScopeMine ? _absences : _requests;
    if (!cubit.state.hasData) unawaited(_reload());
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted || value.trim() == _query) return;
      setState(() => _query = value.trim());
      unawaited(_absences.load());
    });
  }

  void _applyFilters(VoidCallback change) {
    setState(change);
    unawaited(_absences.load());
  }

  bool get _filtered =>
      _query.isNotEmpty ||
      _range != null ||
      _typeId != null ||
      _plainType != null;

  /// Whether a request that still waits belongs under the filters above it.
  ///
  /// The waiting block and the entered rows are one list to whoever reads the
  /// page, so filtering it to sickness and still finding leave at the top reads
  /// as a broken filter. The server answers the same questions for the entered
  /// rows; these few the page already holds, so it asks them itself.
  bool _matchesFilters(AbsenceRequest request) {
    final typeId = _typeId;
    if (typeId != null && request.typeId != typeId) return false;
    final plain = _plainType;
    if (plain != null && request.typeSystemKey != plain.name) return false;
    final range = _range;
    if (range != null &&
        (request.to.isBefore(DateUtils.dateOnly(range.start)) ||
            request.from.isAfter(DateUtils.dateOnly(range.end)))) {
      return false;
    }
    final query = _query;
    return query.isEmpty ||
        (request.note ?? '').toLowerCase().contains(query.toLowerCase());
  }

  void _clearFilters() {
    _search.clear();
    _applyFilters(() {
      _query = '';
      _range = null;
      _typeId = null;
      _plainType = null;
    });
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showGlassDateRangePicker(
      context,
      firstDate: DateTime(now.year - 2, 1, 1),
      lastDate: DateTime(now.year + 2, 12, 31),
      initialRange: _range,
      title: context.t('time.filter.range'),
    );
    if (picked == null || !mounted) return;
    _applyFilters(() => _range = picked);
  }

  Future<void> _pickType(Rect? anchor) async {
    final types = context.read<MyAbsencesCubit>().state.types;
    const all = '';
    final picked = await showGlassOptions<String>(
      context,
      title: context.t('absence.view.type'),
      anchorRect: anchor,
      options: [
        (value: all, child: Text(context.t('absence.view.allTypes'))),
        if (types.isNotEmpty)
          for (final type in types)
            (
              value: 'id:${type.id}',
              child: Row(
                children: [
                  Icon(
                    absenceIcon(type.icon),
                    size: 16,
                    color: absenceColor(context, type.hue),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(absenceTypeName(context, type))),
                ],
              ),
            )
        else
          for (final type in TimeOffType.values)
            (
              value: 'plain:${type.wire}',
              child: Row(
                children: [
                  Icon(timeOffIcon(type), size: 16, color: AppColors.inkSoft),
                  const SizedBox(width: 10),
                  Expanded(child: Text(context.t(type.labelKey))),
                ],
              ),
            ),
      ],
    );
    if (picked == null || !mounted) return;
    _applyFilters(() {
      _typeId = picked.startsWith('id:') ? picked.substring(3) : null;
      _plainType = picked.startsWith('plain:')
          ? TimeOffType.fromWire(picked.substring(6))
          : null;
    });
  }

  String _typeFilterLabel(BuildContext context) {
    final typeId = _typeId;
    if (typeId != null) {
      final type = context
          .read<MyAbsencesCubit>()
          .state
          .types
          .where((type) => type.id == typeId)
          .firstOrNull;
      if (type != null) return absenceTypeName(context, type);
    }
    final plain = _plainType;
    if (plain != null) return context.t(plain.labelKey);
    return context.t('absence.view.allTypes');
  }

  Future<void> _decide(
    Future<AbsenceRequest> Function() step,
    String doneKey,
  ) async {
    try {
      await step();
      if (!mounted) return;
      showGlassToast(context, context.t(doneKey));
      unawaited(context.read<MyAbsencesCubit>().changed());
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      showGlassErrorToast(context, context.t(failure.message));
    }
  }

  Future<void> _reject(AbsenceRequest request) async {
    final reason = await showAbsenceReasonSheet(
      context,
      titleKey: 'absence.request.rejectTitle',
      required: true,
    );
    if (reason == null || !mounted) return;
    await _decide(
      () => context.read<TimeAbsencesCubit>().reject(request.id, note: reason),
      'absence.request.rejected',
    );
  }

  /// Cancels approved leave that is still ahead; the reason is optional.
  Future<void> _cancel(AbsenceRequest request) async {
    final reason = await showAbsenceReasonSheet(
      context,
      titleKey: 'absence.request.cancelTitle',
      required: false,
    );
    if (reason == null || !mounted) return;
    await _decide(
      () => context.read<TimeAbsencesCubit>().cancel(
        request.id,
        note: reason.isEmpty ? null : reason,
      ),
      'absence.request.cancelled',
    );
  }

  // --- drawing ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final compact = context.isCompact;
    final managed = context.select<AppConfigBloc, bool>(
      (bloc) => bloc.state.meta?.absenceManagement ?? false,
    );
    // Read here so the pill appears as soon as the policy arrives.
    final team = context.select<TimePolicyCubit, bool>(
      (cubit) => cubit.state.absenceCalendar.isOn,
    );
    return BlocListener<MyAbsencesCubit, MyAbsencesState>(
      // Something of the reader's changed — from here, from the calendar's
      // sheet, from a "+" anywhere — and the lists on this page show it.
      listenWhen: (before, after) => before.revision != after.revision,
      listener: (context, state) => unawaited(_reload()),
      child: PageChrome(
        onTitleTap: compact
            ? (anchor) => unawaited(
                showTimeViewMenu<Never>(
                  context,
                  anchor: anchor,
                  current: TimeView.absences,
                ),
              )
            : null,
        titleLeading: true,
        actions: compact
            ? [
                PageAction(
                  icon: LucideIcons.plus,
                  label: context.t('time.add.title'),
                  primary: true,
                  onTap: (anchor) => unawaited(_addMenu(anchor)),
                ),
              ]
            : const [],
        bottom: compact ? _dock(managed, team) : null,
        bottomHeight: compact ? kGlassDockRow : 0,
        child: compact
            ? _body(managed)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      context.pageGutter,
                      18 + context.topGutter,
                      context.pageGutter,
                      12,
                    ),
                    child: TimeHead(
                      current: TimeView.absences,
                      actions: [
                        // With absence management the calendar's split
                        // button: the request up front, and behind the arrow
                        // the same rows as the phone's "+", the sick report
                        // among them. Without it there is nothing to report
                        // sickness with, and an arrow would only repeat the
                        // button.
                        if (managed)
                          TimeAddButton(
                            onNewEntry: () => unawaited(askForAbsence(context)),
                            label: 'absence.request.ask',
                            icon: LucideIcons.calendarPlus,
                            menuTooltip: 'absence.sick.report',
                          )
                        else
                          PrimaryButton(
                            icon: LucideIcons.calendarPlus,
                            label: context.t('availability.timeOff.add'),
                            onPressed: () => unawaited(askForAbsence(context)),
                            collapseToIcon: true,
                          ),
                      ],
                    ),
                  ),
                  if (managed)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        context.pageGutter,
                        0,
                        context.pageGutter,
                        12,
                      ),
                      child: _scopeRow(team),
                    ),
                  Expanded(child: _body(managed)),
                ],
              ),
      ),
    );
  }

  Future<void> _addMenu(Rect? anchor) async {
    if (anchor == null) return;
    final chosen = await showGlassMenu<String>(
      context: context,
      anchorRect: anchor,
      width: 240,
      items: absenceMenuItems(context, managed: _managed),
    );
    if (chosen == null || !mounted) return;
    await followAbsenceChoice(context, chosen);
  }

  /// The lists the reader may open. The team calendar joins them only while
  /// it exists.
  List<GlassScope> _scopes(bool team) => [
    for (final (scope, icon) in [
      (kAbsenceScopeMine, LucideIcons.calendarOff),
      (kAbsenceScopeRequests, LucideIcons.listChecks),
      (kAbsenceScopeInbox, LucideIcons.inbox),
      (kAbsenceScopeBalances, LucideIcons.wallet),
      if (team) (kAbsenceScopeTeam, LucideIcons.usersRound),
    ])
      (key: scope, icon: icon, label: context.t('absence.view.scope.$scope')),
  ];

  /// The lists on a wide window, each a glass pill of its own, as on the
  /// approvals page. There is room for all of them side by side.
  Widget _scopeRow(bool team) => GlassScopeRow(
    scopes: _scopes(team),
    active: _shownScope,
    onSelected: _switchScope,
  );

  /// The list on screen as one pill that opens the others — the phone's form.
  ///
  /// Five pills of their own were a row, and the filters under them a second
  /// one: three lines in the blur with the title. Folded into one pill the
  /// scope rides at the head of the filter row, and its wash says when the
  /// page is not on the reader's own absences, which is where it opens.
  Widget _scopePill(bool team) {
    final scopes = _scopes(team);
    final shown = scopes.firstWhere(
      (scope) => scope.key == _shownScope,
      orElse: () => scopes.first,
    );
    return Tooltip(
      message: context.t('absence.view.scopeMenu'),
      child: GlassFilterPill(
        icon: shown.icon,
        label: shown.label,
        active: shown.key != kAbsenceScopeMine,
        onTap: (anchor) => unawaited(_pickScope(anchor, scopes)),
      ),
    );
  }

  Future<void> _pickScope(Rect? anchor, List<GlassScope> scopes) async {
    if (anchor == null) return;
    final picked = await showGlassMenu<String>(
      context: context,
      anchorRect: anchor,
      width: 240,
      items: [
        for (final scope in scopes)
          GlassMenuItem(
            value: scope.key,
            label: scope.label,
            checked: scope.key == _shownScope,
            leading: Icon(scope.icon, size: 16, color: AppColors.inkSoft),
          ),
      ],
    );
    if (picked == null || !mounted) return;
    _switchScope(picked);
  }

  /// The phone's one docked row: the scope, then the search and the filters
  /// of the reader's own absences, scrolling sideways together. The search
  /// field takes the row over only while somebody types in it.
  ///
  /// The filters narrow the absences alone, so the other lists dock the scope
  /// by itself rather than pills that would do nothing there.
  Widget _dock(bool managed, bool team) {
    final mine = _shownScope == kAbsenceScopeMine;
    final searching = _searching && mine;
    final gutter = context.pageGutter;
    return Padding(
      // The scroller carries the gutter so the pills run to the screen's edge;
      // the search field, which does not scroll, takes it outside.
      padding: EdgeInsets.symmetric(horizontal: searching ? gutter : 0),
      // The bar hands the reserved height down as a tight constraint; the
      // Align lets the row come in under it.
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: GlassSearchDock(
          searching: searching,
          controller: _search,
          hint: context.t('absence.view.search'),
          onChanged: _onSearchChanged,
          onClose: () => setState(() => _searching = false),
          controls: SizedBox(
            height: kGlassControlHeight,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: gutter),
              child: Row(
                children: [
                  if (managed) _scopePill(team),
                  if (mine) ...[
                    if (managed) const SizedBox(width: 8),
                    GlassSearchButton(
                      tooltip: context.t('absence.view.search'),
                      active: _query.isNotEmpty,
                      onTap: () => setState(() => _searching = true),
                    ),
                    for (final pill in _filterPills()) ...[
                      const SizedBox(width: 8),
                      pill,
                    ],
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The gap over the first row of the list: on a phone the docked row is
  /// already counted in the top gutter, so the ordinary gutter follows it.
  EdgeInsets _padding() => EdgeInsets.fromLTRB(
    context.pageGutter,
    context.isCompact ? context.topGutter + context.pageGutter : 0,
    context.pageGutter,
    context.pageGutter + context.bottomGutter,
  );

  Widget _body(bool managed) {
    final padding = _padding();
    return RefreshIndicator(
      onRefresh: () async {
        await context.read<MyAbsencesCubit>().changed();
      },
      edgeOffset: context.topGutter,
      child: switch (_shownScope) {
        kAbsenceScopeMine => _mine(padding, managed),
        kAbsenceScopeBalances => _balances(padding),
        kAbsenceScopeTeam => TeamAbsenceCalendar(padding: padding),
        _ => _requestList(padding),
      },
    );
  }

  // --- mine ---------------------------------------------------------------------

  Widget _mine(EdgeInsets padding, bool managed) {
    final horizontal = padding.copyWith(top: 0, bottom: 0);
    return BlocProvider.value(
      value: _absences,
      child: BlocBuilder<PagedCubit<TimeOff>, PagedState<TimeOff>>(
        builder: (context, state) => CustomScrollView(
          controller: _scroll,
          slivers: [
            SliverPadding(padding: EdgeInsets.only(top: padding.top)),
            // A phone docks them in the app bar instead.
            if (!context.isCompact)
              SliverPadding(
                padding: horizontal.copyWith(bottom: 12),
                sliver: SliverToBoxAdapter(child: _filters()),
              ),
            if (managed) ..._pending(horizontal),
            ..._absenceRows(state, horizontal, managed),
            SliverPadding(
              padding: horizontal.copyWith(bottom: padding.bottom),
              sliver: SliverToBoxAdapter(
                child: state.isLoadingMore
                    ? const Padding(
                        padding: EdgeInsets.all(20),
                        child: Center(child: HiveLoader(size: 26)),
                      )
                    : const SizedBox(height: 8),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The balances, on their own list. It carries the whole panel — the cards,
  /// the journal and, for a keeper, the way to the entitlements and the types.
  Widget _balances(EdgeInsets padding) => ListView(
    controller: _scroll,
    padding: padding,
    children: const [
      SoftCard(padding: EdgeInsets.zero, child: AbsenceBalancesPanel()),
    ],
  );

  /// The page's tools on a wide window: the search field and, beside it, the
  /// filters and the order. (A phone docks them, see [_dock].)
  ///
  /// The field gives way rather than the pills: in one wrap of fixed parts
  /// the order alone fell onto a third line at tablet width, under the scopes
  /// and the filters. Here the field takes at most two parts in seven of the
  /// row and the pills the rest, so they share a line wherever the pills fit,
  /// and where they do not they wrap among themselves beside the field.
  Widget _filters() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Flexible(
        flex: 2,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: GlassSearchField(
            controller: _search,
            hint: context.t('absence.view.search'),
            onChanged: _onSearchChanged,
          ),
        ),
      ),
      const SizedBox(width: 8),
      Flexible(
        flex: 5,
        child: Padding(
          // The pills are shorter than the field; centred on its first line.
          padding: const EdgeInsets.only(
            top: (kGlassPillHeight - kGlassControlHeight) / 2,
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: _filterPills(),
          ),
        ),
      ),
    ],
  );

  List<Widget> _filterPills() {
    final localizations = MaterialLocalizations.of(context);
    final range = _range;
    return [
      GlassFilterPill(
        icon: LucideIcons.calendarRange,
        label: range == null
            ? context.t('time.filter.allTime')
            : '${localizations.formatShortDate(range.start)} – '
                  '${localizations.formatShortDate(range.end)}',
        active: range != null,
        onTap: (_) => unawaited(_pickRange()),
      ),
      GlassFilterPill(
        icon: LucideIcons.tag,
        label: _typeFilterLabel(context),
        active: _typeId != null || _plainType != null,
        onTap: (anchor) => unawaited(_pickType(anchor)),
      ),
      GlassFilterPill(
        icon: LucideIcons.arrowDownUp,
        label: context.t(
          _oldestFirst
              ? 'absence.view.oldestFirst'
              : 'absence.view.newestFirst',
        ),
        active: _oldestFirst,
        chevron: false,
        onTap: (_) => _applyFilters(() => _oldestFirst = !_oldestFirst),
      ),
      if (_filtered) GlassClearFiltersPill(onTap: _clearFilters),
    ];
  }

  /// What waits for a decision, above what is settled — it is the part that
  /// may still change, and the part somebody opens this page to look for.
  List<Widget> _pending(EdgeInsets horizontal) {
    final mine = context.watch<MyAbsencesCubit>().state;
    final waiting = mine.pending.where(_matchesFilters).toList();
    if (waiting.isEmpty) return const [];
    return [
      SliverPadding(
        padding: horizontal.copyWith(bottom: 8),
        sliver: SliverToBoxAdapter(
          child: _SectionTitle(
            text: context.t('absence.view.pending'),
            count: waiting.length,
          ),
        ),
      ),
      SliverPadding(
        padding: horizontal.copyWith(bottom: 12),
        sliver: SliverList.builder(
          itemCount: waiting.length,
          itemBuilder: (context, index) {
            final request = waiting[index];
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AbsenceRequestCard(
                request: request,
                type: mine.types
                    .where((type) => type.id == request.typeId)
                    .firstOrNull,
                inbox: false,
                isMine: true,
                onOpen: () => unawaited(
                  openAbsence(context, AbsenceTarget.requested(request)),
                ),
                onWithdraw: () => unawaited(
                  _decide(
                    () =>
                        context.read<TimeAbsencesCubit>().withdraw(request.id),
                    'absence.request.withdrawn',
                  ),
                ),
              ),
            );
          },
        ),
      ),
      SliverPadding(
        padding: horizontal.copyWith(bottom: 8),
        sliver: SliverToBoxAdapter(
          child: _SectionTitle(text: context.t('absence.view.settled')),
        ),
      ),
    ];
  }

  List<Widget> _absenceRows(
    PagedState<TimeOff> state,
    EdgeInsets horizontal,
    bool managed,
  ) {
    if (state.isLoading && state.items.isEmpty) {
      return [
        SliverPadding(
          padding: horizontal,
          sliver: const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: HiveLoader()),
            ),
          ),
        ),
      ];
    }
    if (state.errorKey != null && state.items.isEmpty) {
      return [
        SliverPadding(
          padding: horizontal,
          sliver: SliverToBoxAdapter(
            child: HiveEmptyState(
              title: context.t('absence.view.title'),
              message: context.t(state.errorKey!),
              action: OutlinedButton(
                onPressed: () => unawaited(_absences.load()),
                child: Text(context.t('common.retry')),
              ),
            ),
          ),
        ),
      ];
    }
    if (state.items.isEmpty) {
      return [
        SliverPadding(
          padding: horizontal,
          sliver: SliverToBoxAdapter(
            child: HiveEmptyState(
              title: context.t(
                _filtered ? 'absence.view.noMatch' : 'absence.view.empty.mine',
              ),
              message: context.t(
                _filtered
                    ? 'absence.view.noMatchMessage'
                    : 'absence.view.emptyMessage.mine',
              ),
              action: _filtered
                  ? OutlinedButton.icon(
                      onPressed: _clearFilters,
                      icon: const Icon(LucideIcons.filterX, size: 16),
                      label: Text(context.t('absence.view.clearFilters')),
                    )
                  : FilledButton.icon(
                      onPressed: () => unawaited(askForAbsence(context)),
                      icon: const Icon(LucideIcons.calendarPlus, size: 16),
                      label: Text(
                        context.t(
                          managed
                              ? 'absence.request.ask'
                              : 'availability.timeOff.add',
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ];
    }
    final types = context.watch<MyAbsencesCubit>().state.types;
    return [
      SliverPadding(
        padding: horizontal,
        sliver: SliverList.builder(
          itemCount: state.items.length,
          itemBuilder: (context, index) {
            final absence = state.items[index];
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AbsenceRow(
                absence: absence,
                type: types
                    .where((type) => type.id == absence.typeId)
                    .firstOrNull,
                onTap: () => unawaited(
                  openAbsence(context, AbsenceTarget.entered(absence)),
                ),
              ),
            );
          },
        ),
      ),
    ];
  }

  // --- requests and the inbox -----------------------------------------------------

  Widget _requestList(EdgeInsets padding) {
    final horizontal = padding.copyWith(top: 0, bottom: 0);
    final inbox = _shownScope == kAbsenceScopeInbox;
    return BlocProvider.value(
      value: _requests,
      child:
          BlocBuilder<PagedCubit<AbsenceRequest>, PagedState<AbsenceRequest>>(
            builder: (context, state) {
              final types = context.watch<MyAbsencesCubit>().state.types;
              final slivers = <Widget>[
                SliverPadding(padding: EdgeInsets.only(top: padding.top)),
              ];
              if (state.isLoading && state.items.isEmpty) {
                slivers.add(
                  SliverPadding(
                    padding: horizontal,
                    sliver: const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.all(40),
                        child: Center(child: HiveLoader()),
                      ),
                    ),
                  ),
                );
              } else if (state.items.isEmpty) {
                slivers.add(
                  SliverPadding(
                    padding: horizontal,
                    sliver: SliverToBoxAdapter(
                      child: HiveEmptyState(
                        title: context.t('absence.view.empty.$_shownScope'),
                        message: context.t(
                          'absence.view.emptyMessage.$_shownScope',
                        ),
                        action: inbox
                            ? null
                            : FilledButton.icon(
                                onPressed: () =>
                                    unawaited(askForAbsence(context)),
                                icon: const Icon(
                                  LucideIcons.calendarPlus,
                                  size: 16,
                                ),
                                label: Text(context.t('absence.request.ask')),
                              ),
                      ),
                    ),
                  ),
                );
              } else {
                slivers.add(
                  SliverPadding(
                    padding: horizontal,
                    sliver: SliverList.builder(
                      itemCount: state.items.length,
                      itemBuilder: (context, index) {
                        final request = state.items[index];
                        final absences = context.read<TimeAbsencesCubit>();
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: AbsenceRequestCard(
                            request: request,
                            type: types
                                .where((type) => type.id == request.typeId)
                                .firstOrNull,
                            inbox: inbox,
                            isMine: request.userId == _meId,
                            onOpen: () => unawaited(
                              openAbsence(
                                context,
                                AbsenceTarget.requested(request),
                              ),
                            ),
                            onApprove: () => unawaited(
                              _decide(
                                () => absences.approve(request.id),
                                'absence.request.approved',
                              ),
                            ),
                            onReject: () => unawaited(_reject(request)),
                            onWithdraw: () => unawaited(
                              _decide(
                                () => absences.withdraw(request.id),
                                'absence.request.withdrawn',
                              ),
                            ),
                            onCancel: () => unawaited(_cancel(request)),
                          ),
                        );
                      },
                    ),
                  ),
                );
              }
              slivers.add(
                SliverPadding(
                  padding: horizontal.copyWith(bottom: padding.bottom),
                  sliver: SliverToBoxAdapter(
                    child: state.isLoadingMore
                        ? const Padding(
                            padding: EdgeInsets.all(20),
                            child: Center(child: HiveLoader(size: 26)),
                          )
                        : const SizedBox(height: 8),
                  ),
                ),
              );
              return CustomScrollView(controller: _scroll, slivers: slivers);
            },
          ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.text, this.count});

  final String text;
  final int? count;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Text(
        text,
        style: TextStyle(
          fontSize: AppType.label,
          fontWeight: FontWeight.w700,
          color: AppColors.inkSoft,
        ),
      ),
      if (count != null) ...[
        const SizedBox(width: 6),
        Text(
          '$count',
          style: TextStyle(
            fontSize: AppType.label,
            fontWeight: FontWeight.w700,
            color: AppColors.accentInk,
          ),
        ),
      ],
    ],
  );
}

/// One absence in a list: what it is, when, and whether it came from a request.
class AbsenceRow extends StatelessWidget {
  const AbsenceRow({
    super.key,
    required this.absence,
    required this.type,
    required this.onTap,
  });

  final TimeOff absence;

  /// The operator's type it was entered under, when the catalogue has it.
  final AbsenceType? type;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final type = this.type;
    final name = type == null
        ? context.t(absence.type.labelKey)
        : absenceTypeName(context, type);
    final note = absence.note;
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
      onTap: onTap,
      child: Row(
        children: [
          Icon(
            type == null ? timeOffIcon(absence.type) : absenceIcon(type.icon),
            size: 18,
            color: type == null
                ? AppColors.inkSoft
                : absenceColor(context, type.hue),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    spanLabel(context, absence.from, absence.to),
                    if (absence.halfDay) context.t('absence.sheet.halfDay'),
                  ].join(' · '),
                  style: TextStyle(
                    fontSize: AppType.caption,
                    color: AppColors.textSecondary,
                  ),
                ),
                if (note != null && note.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    note,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppType.label,
                      color: AppColors.inkSoft,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (absence.fromRequest)
            const AbsenceStatusChip(status: AbsenceRequestStatus.approved)
          else
            AbsenceEnteredChip(sick: absence.type == TimeOffType.sick),
        ],
      ),
    );
  }
}
