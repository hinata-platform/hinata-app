import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/api/api_client.dart';
import '../../core/blocs/app_config_bloc.dart';
import '../../core/blocs/my_absences_cubit.dart';
import '../../core/blocs/paged_cubit.dart';
import '../../core/i18n/i18n.dart';
import '../../core/models/absence_models.dart';
import '../../core/models/absence_report_models.dart';
import '../../core/repositories/absence_repository.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/glass_filter_bar.dart' show GlassStepperPill;
import '../../core/widgets/hive_empty_state.dart';
import '../../core/widgets/hive_loader.dart';
import '../../core/widgets/read_on_trigger.dart';
import 'absence_balances_cubit.dart';
import 'absence_entitlement_sheets.dart' show LedgerRow;
import 'absence_labels.dart';
import 'absence_year_views.dart';
import '../../core/widgets/folded_hint.dart';
import '../../core/theme/app_type.dart';

/// Settings → Working hours and absences → your absence balances (HIN-116).
///
/// What you are entitled to this year, what is behind you, what is still ahead,
/// and the journal every one of those numbers is the sum of.
///
/// **Only you and the people who keep absences see this.** Not your lead: that
/// a colleague is away is a planning fact and belongs to the calendar; how many
/// vacation days they have left is not a question project planning has to
/// answer (R2, R10). The server enforces it; this screen only ever asks for the
/// reader's own.
///
/// **Absent when the module is off**, and silently: the routes do not exist for
/// this client then, and a card that spun forever would be the only thing on the
/// page that ignored the switch.
class AbsenceBalancesPanel extends StatelessWidget {
  const AbsenceBalancesPanel({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) =>
        AbsenceBalancesCubit(context.read<AbsenceRepository>()),
    child: const _BalancesPanel(),
  );
}

class _BalancesPanel extends StatefulWidget {
  const _BalancesPanel();

  @override
  State<_BalancesPanel> createState() => _BalancesPanelState();
}

class _BalancesPanelState extends State<_BalancesPanel> {
  int _year = DateTime.now().year;
  AbsenceBalances? _balances;
  List<AbsenceType> _types = const [];
  bool _loading = true;
  bool _keeper = false;
  String? _errorKey;

  /// The type whose journal is open below the cards. Null until the balances
  /// arrive, then the first one with something in it.
  String? _openTypeId;

  PagedCubit<AbsenceLedgerEntry>? _entries;

  /// The notices this person received (HIN-119): the same record a lapse rests
  /// on, a page at a time.
  PagedCubit<AbsenceNotice>? _notices;

  @override
  void initState() {
    super.initState();
    // Only when there is something to ask for. While the module is off its
    // routes do not exist for this client, and asking anyway answers 404 on
    // every visit to the settings page — the one response that sends the app
    // off to re-read `/api/v1/meta`.
    if (_moduleOn) unawaited(_load());
  }

  bool get _moduleOn =>
      context.read<AppConfigBloc>().state.meta?.absenceManagement ?? false;

  @override
  void dispose() {
    unawaited(_entries?.close());
    unawaited(_notices?.close());
    super.dispose();
  }

  /// Reads the first page of the person's notices, once the module is known.
  void _loadNotices() {
    final cubit = _notices ??= PagedCubit<AbsenceNotice>(
      (page, size) =>
          context.read<AbsenceBalancesCubit>().notices(page: page, size: size),
      pageSize: 10,
      keyOf: (notice) => notice.id,
    );
    unawaited(cubit.load());
  }

  /// The first read: the year, plus the two answers that do not depend on it.
  ///
  /// The catalogue, whether this reader keeps absences, and this year's
  /// balances are what [MyAbsencesCubit] holds for the whole module. Read from
  /// there rather than asked again, so opening the balances beside the list is
  /// one request and not four.
  Future<void> _load() async {
    final mine = context.read<MyAbsencesCubit>();
    await mine.ensureLoaded(managed: _moduleOn);
    if (!mounted) return;
    final held = mine.state;
    setState(() {
      _types = held.types;
      _keeper = held.keeper;
    });
    _loadNotices();
    final thisYear = held.balances;
    if (_year == DateTime.now().year && thisYear != null) {
      setState(() {
        _balances = thisYear;
        _loading = false;
      });
      _openJournalFor(_firstInteresting());
      return;
    }
    await _loadBalances();
  }

  /// This year's balances, as the module already read them.
  Future<void> _takeBalances(AbsenceBalances standing) async {
    if (!mounted) return;
    setState(() {
      _balances = standing;
      _loading = false;
      _errorKey = null;
    });
    _openJournalFor(_openTypeId ?? _firstInteresting());
  }

  /// One year's balances. Neither the catalogue nor "do I keep absences" depends
  /// on the year, so stepping it is one request rather than three.
  Future<void> _loadBalances() async {
    setState(() {
      _loading = true;
      _errorKey = null;
    });
    try {
      final standing = await context.read<AbsenceBalancesCubit>().balances(
        year: _year,
      );
      if (!mounted) return;
      setState(() {
        _balances = standing;
        _loading = false;
      });
      _openJournalFor(_firstInteresting());
    } on ApiFailure catch (failure) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorKey = failure.message;
      });
    }
  }

  /// The type the journal opens on.
  ///
  /// The first one somebody was actually granted; failing that, the first one
  /// that *could* be granted. An unlimited type — sickness, and whatever else an
  /// operator marks that way — has no balance at all, so its journal is empty by
  /// construction, and opening on it shows an empty state that will never fill.
  String? _firstInteresting() {
    final rows = _balances?.balances ?? const <AbsenceBalance>[];
    for (final row in rows) {
      if (row.granted) return row.typeId;
    }
    for (final row in rows) {
      if (!row.unlimited) return row.typeId;
    }
    return rows.firstOrNull?.typeId;
  }

  void _openJournalFor(String? typeId) {
    if (typeId != null && typeId == _openTypeId && _entries != null) {
      // The same journal, read again rather than thrown away and built anew.
      unawaited(_entries!.load());
      return;
    }
    if (typeId == null) return;
    unawaited(_entries?.close());
    final cubit = PagedCubit<AbsenceLedgerEntry>(
      (page, size) => context.read<AbsenceBalancesCubit>().ledger(
        userId: _balances?.userId ?? '',
        typeId: typeId,
        year: _year,
        page: page,
        size: size,
      ),
      pageSize: 50,
      keyOf: (entry) => entry.id,
    );
    setState(() {
      _openTypeId = typeId;
      _entries = cubit;
    });
    unawaited(cubit.load());
  }

  void _moveYear(int by) {
    setState(() => _year += by);
    unawaited(_loadBalances());
  }

  AbsenceType? _typeOf(String typeId) =>
      _types.where((type) => type.id == typeId).firstOrNull;

  @override
  Widget build(BuildContext context) {
    final on = context.select<AppConfigBloc, bool>(
      (bloc) => bloc.state.meta?.absenceManagement ?? false,
    );
    if (!on) return const SizedBox.shrink();
    return BlocListener<MyAbsencesCubit, MyAbsencesState>(
      // A request filed, a leave cancelled, sickness reported — from anywhere
      // in the module. The balance is what moved.
      listenWhen: (before, after) => before.revision != after.revision,
      // The cubit re-read this year's balances as part of the change; another
      // year is the panel's own business and is asked for again.
      listener: (context, state) => unawaited(
        _year == DateTime.now().year && state.balances != null
            ? _takeBalances(state.balances!)
            : _loadBalances(),
      ),
      child: BlocListener<AppConfigBloc, AppConfigState>(
        // An administrator can switch the module on while somebody has this page
        // open. The panel appears with the flag; the first read follows it here,
        // rather than from inside build().
        listenWhen: (before, after) =>
            (before.meta?.absenceManagement ?? false) !=
            (after.meta?.absenceManagement ?? false),
        listener: (context, state) {
          if ((state.meta?.absenceManagement ?? false) && _balances == null) {
            unawaited(_load());
          }
        },
        child: _panel(context),
      ),
    );
  }

  Widget _panel(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(context),
        if (_loading && _balances == null)
          const Padding(
            padding: EdgeInsets.all(22),
            child: Center(child: HiveLoader(size: 30)),
          )
        else if (_errorKey != null && _balances == null)
          HiveEmptyState(
            title: context.t(_errorKey!),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
            action: OutlinedButton(
              onPressed: () => unawaited(_load()),
              child: Text(context.t('common.retry')),
            ),
          )
        else ...[
          ..._expiring(context),
          ..._cards(context),
          ..._journal(context),
          ..._noticeList(context),
          _actions(context),
        ],
        Divider(height: 1, color: AppColors.hairline2),
      ],
    );
  }

  Widget _header(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.t('absence.balances.title'),
                style: TextStyle(
                  fontSize: AppType.label,
                  fontWeight: FontWeight.w700,
                  color: AppColors.inkSoft,
                ),
              ),
              const SizedBox(height: 3),
              FoldedHint(
                context.t('absence.balances.hint'),
                style: TextStyle(
                  fontSize: AppType.caption,
                  height: 1.4,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        GlassStepperPill(
          label: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              '$_year',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: AppColors.ink,
              ),
            ),
          ),
          onBack: () => _moveYear(-1),
          onForward: () => _moveYear(1),
          backTooltip: context.t('absence.entitlements.previousYear'),
          forwardTooltip: context.t('absence.entitlements.nextYear'),
        ),
      ],
    ),
  );

  /// "Your vacation lapses on 31 March": one card per type with days about to
  /// go, above the balances, where the person looks first (HIN-119).
  List<Widget> _expiring(BuildContext context) {
    final rows = (_balances?.balances ?? const <AbsenceBalance>[])
        .where((row) => row.expiringMilliDays > 0 && row.expiringOn != null)
        .toList();
    return [
      for (final row in rows)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: AbsenceExpiryCard(
            typeName: _typeOf(row.typeId) == null
                ? ''
                : absenceTypeName(context, _typeOf(row.typeId)!),
            milliDays: row.expiringMilliDays,
            on: row.expiringOn!,
          ),
        ),
    ];
  }

  /// The notices received, newest first, with more on request.
  List<Widget> _noticeList(BuildContext context) {
    final cubit = _notices;
    if (cubit == null) return const [];
    return [
      BlocBuilder<PagedCubit<AbsenceNotice>, PagedState<AbsenceNotice>>(
        bloc: cubit,
        builder: (context, state) {
          if (!state.hasData) return const SizedBox.shrink();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 2),
                child: Text(
                  context.t('absence.notices.title'),
                  style: TextStyle(
                    fontSize: AppType.label,
                    fontWeight: FontWeight.w700,
                    color: AppColors.inkSoft,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Text(
                  context.t(
                    state.items.isEmpty
                        ? 'absence.notices.empty'
                        : 'absence.notices.hint',
                  ),
                  style: TextStyle(
                    fontSize: AppType.caption,
                    height: 1.4,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              for (final notice in state.items)
                AbsenceNoticeTile(
                  notice: notice,
                  typeName: _typeOf(notice.typeId) == null
                      ? ''
                      : absenceTypeName(context, _typeOf(notice.typeId)!),
                ),
              if (state.hasMore)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                    child: TextButton(
                      onPressed: state.isLoadingMore
                          ? null
                          : () => unawaited(cubit.loadMore()),
                      child: Text(context.t('common.loadMore')),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    ];
  }

  List<Widget> _cards(BuildContext context) {
    final rows = _balances?.balances ?? const <AbsenceBalance>[];
    if (rows.isEmpty) {
      return [
        HiveEmptyState(
          title: context.t('absence.balances.empty'),
          message: context.t('absence.balances.emptyMessage'),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
        ),
      ];
    }
    return [
      Padding(
        // The same inset the header and the journal keep, so the cards line up
        // with the words above them instead of sitting on the panel's edge.
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
        // The cards share the width rather than leaving a ragged edge: as many
        // per row as fit at their smallest, each stretched to fill what is left.
        // In the narrow column of a settings page that is one card, full width.
        child: LayoutBuilder(
          builder: (context, constraints) {
            const spacing = 10.0;
            const min = _BalanceCard.minWidth;
            final columns = ((constraints.maxWidth + spacing) / (min + spacing))
                .floor()
                .clamp(1, 4);
            final width =
                (constraints.maxWidth - spacing * (columns - 1)) / columns;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (final row in rows)
                  SizedBox(
                    width: width,
                    child: _BalanceCard(
                      balance: row,
                      type: _typeOf(row.typeId),
                      workingDaysPerWeek: _balances?.workingDaysPerWeek ?? 5,
                      open: row.typeId == _openTypeId,
                      onTap: () => _openJournalFor(row.typeId),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    ];
  }

  List<Widget> _journal(BuildContext context) {
    final cubit = _entries;
    final typeId = _openTypeId;
    if (cubit == null || typeId == null) return const [];
    final type = _typeOf(typeId);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
        child: Text(
          type == null
              ? context.t('absence.balances.journal')
              : '${context.t('absence.balances.journal')}  ·  '
                    '${absenceTypeName(context, type)}',
          style: TextStyle(
            fontSize: AppType.label,
            fontWeight: FontWeight.w700,
            color: AppColors.inkSoft,
          ),
        ),
      ),
      BlocProvider.value(
        value: cubit,
        child:
            BlocBuilder<
              PagedCubit<AbsenceLedgerEntry>,
              PagedState<AbsenceLedgerEntry>
            >(
              builder: (context, state) {
                if (state.isLoading && !state.hasData) {
                  return const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(child: HiveLoader(size: 26)),
                  );
                }
                if (state.items.isEmpty) {
                  return HiveEmptyState(
                    title: context.t('absence.balances.journalEmpty'),
                    message: context.t('absence.balances.journalEmptyMessage'),
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  );
                }
                // Built as they scroll into view. A journal grows by fifty rows
                // with every "read on", and a Column would lay out every row
                // anybody ever loaded on every frame of the settings page.
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: ListView.builder(
                    shrinkWrap: true,
                    primary: false,
                    physics: const NeverScrollableScrollPhysics(),
                    // Its own, and empty: a list with none takes the window's
                    // insets from the MediaQuery, and inside a page whose app
                    // bar and tab bar publish theirs that put a band of the
                    // app bar's height above the first row and another the
                    // height of the tab bar below the last.
                    padding: EdgeInsets.zero,
                    itemCount: state.items.length + (state.hasMore ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == state.items.length) {
                        return ReadOnTrigger(
                          count: state.items.length,
                          loading: state.isLoadingMore,
                          onReadOn: () => unawaited(cubit.loadMore()),
                        );
                      }
                      return LedgerRow(entry: state.items[index]);
                    },
                  ),
                );
              },
            ),
      ),
    ];
  }

  /// The way into the keeper's pages, for somebody an operator named who is not
  /// an administrator and would otherwise have no entry point at all.
  ///
  /// Asking for leave and reporting sickness are not here any more: the page
  /// this panel stands on — the absences view of the time module — has them in
  /// its head, and a second pair of buttons under the balances would be the
  /// same two doors twice.
  Widget _actions(BuildContext context) => !_keeper
      ? const SizedBox(height: 6)
      : Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => context.go('/absences/entitlements'),
                icon: const Icon(LucideIcons.usersRound, size: 16),
                label: Text(context.t('absence.balances.manage')),
              ),
              OutlinedButton.icon(
                onPressed: () => context.go('/absences/types'),
                icon: const Icon(LucideIcons.shapes, size: 16),
                label: Text(context.t('absence.balances.manageTypes')),
              ),
            ],
          ),
        );
}

/// One type's standing for the year: what is left, out of what, and the two
/// halves of what is gone.
class _BalanceCard extends StatelessWidget {
  const _BalanceCard({
    required this.balance,
    required this.type,
    required this.workingDaysPerWeek,
    required this.open,
    required this.onTap,
  });

  final AbsenceBalance balance;
  final AbsenceType? type;
  final int workingDaysPerWeek;
  final bool open;
  final VoidCallback onTap;

  /// The narrowest a card stays readable: the big figure, its label and the two
  /// lines under it.
  static const double minWidth = 232;

  @override
  Widget build(BuildContext context) {
    final colour = absenceColor(context, type?.hue);
    // The card toggles this type's journal below the grid; its title names it.
    return Semantics(
      button: true,
      expanded: open,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTheme.radiusCard),
          child: Container(
            // Sixteen, so the text inside lands where every other row's text in
            // this section does: the section's own 18 plus this one.
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(AppTheme.radiusCard),
              border: Border.all(
                color: open ? colour : AppColors.hairline2,
                width: open ? 1.4 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(absenceIcon(type?.icon), size: 15, color: colour),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        type == null
                            ? context.t('absence.balances.title')
                            : absenceTypeName(context, type!),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppType.label,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ..._figures(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _figures(BuildContext context) {
    // A type nobody is allotted days of — sickness, and whatever else an
    // operator set up that way. There is no quota to count down, so the card
    // says what there is: the days that went on it this year.
    if (balance.unlimited) {
      final counted =
          balance.takenMilliDays != 0 || balance.plannedMilliDays != 0;
      return [
        Text(
          counted
              ? '${context.t('absence.balances.taken')} '
                    '${days(context, balance.takenMilliDays)}  ·  '
                    '${context.t('absence.balances.planned')} '
                    '${days(context, balance.plannedMilliDays)}'
              : context.t('absence.balances.noEntries'),
          style: TextStyle(fontSize: AppType.label, color: AppColors.inkSoft),
        ),
      ];
    }
    if (!balance.granted) {
      return [
        Text(
          context.t('absence.balances.notGranted'),
          style: TextStyle(
            fontSize: AppType.label,
            fontWeight: FontWeight.w600,
            color: AppColors.inkSoft,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          context.t('absence.balances.notGrantedHint'),
          style: TextStyle(
            fontSize: AppType.caption,
            height: 1.35,
            color: AppColors.textSecondary,
          ),
        ),
      ];
    }
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            days(context, balance.remainingMilliDays),
            style: TextStyle(
              fontSize: AppType.display,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: AppColors.ink,
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              context.t('absence.balances.remaining'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppType.caption,
                color: AppColors.inkSoft,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      // Last year's days on the same line: without them the rest reads as
      // more than the entitlement allows.
      Text(
        '${context.t('absence.balances.entitled')} '
        '${daysLabel(context, balance.accruedMilliDays)}'
        '${balance.carriedInMilliDays > 0 ? '  ·  ${context.t('absence.report.carriedIn')} ${days(context, balance.carriedInMilliDays)}' : ''}',
        style: TextStyle(fontSize: AppType.caption, color: AppColors.inkSoft),
      ),
      Text(
        '${context.t('absence.balances.taken')} '
        '${days(context, balance.takenMilliDays)}  ·  '
        '${context.t('absence.balances.planned')} '
        '${days(context, balance.plannedMilliDays)}',
        style: TextStyle(fontSize: AppType.caption, color: AppColors.inkSoft),
      ),
      if (balance.expiresOn != null && balance.carriedInMilliDays > 0) ...[
        const SizedBox(height: 4),
        Text(
          context.t(
            'absence.balances.expiresOn',
            variables: {'date': dayMonthLabel(context, balance.expiresOn!)},
          ),
          style: TextStyle(
            fontSize: AppType.caption,
            height: 1.35,
            color: AppColors.textSecondary,
          ),
        ),
      ],
      // § 3 BUrlG, said to the person it is about rather than only to the
      // operator who set it: four weeks of their own working week is the floor,
      // and a quota under it is something to ask about, not something to accept.
      if (balance.belowLegalMinimum) ...[
        const SizedBox(height: 6),
        Text(
          context.t(
            'absence.balances.belowMinimum',
            variables: {
              'days': days(context, balance.legalMinimumMilliDays),
              'week': '$workingDaysPerWeek',
            },
          ),
          style: TextStyle(
            fontSize: AppType.caption,
            height: 1.35,
            color: AppColors.dangerInk,
          ),
        ),
      ],
    ];
  }
}
