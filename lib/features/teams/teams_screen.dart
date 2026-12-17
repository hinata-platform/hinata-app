import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/blocs/auth_bloc.dart';
import '../../core/blocs/fetch_cubit.dart';
import '../../core/i18n/i18n.dart';
import '../../core/models/team_models.dart';
import '../../core/responsive/responsive.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/glass_filter_bar.dart';
import '../../core/widgets/hive_empty_state.dart';
import '../shell/page_chrome.dart';
import '../../core/widgets/hive_loader.dart';
import '../../core/widgets/hive_widgets.dart';
import '../../core/widgets/frosted_card.dart';
import 'team_modals.dart';
import 'team_widgets.dart';
import 'teams_cubit.dart';
import '../../core/repositories/team_repository.dart';
import '../../core/repositories/user_repository.dart';
import '../../core/theme/app_type.dart';

/// The phone's docked row, the same height every other page's is.
const double _kTeamsDockHeight = kGlassDockRow;

class TeamsScreen extends StatelessWidget {
  const TeamsScreen({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => TeamsCubit(
      teams: context.read<TeamRepository>(),
      users: context.read<UserRepository>(),
    )..load(),
    child: const _TeamsView(),
  );
}

class _TeamsView extends StatefulWidget {
  const _TeamsView();

  @override
  State<_TeamsView> createState() => _TeamsViewState();
}

class _TeamsViewState extends State<_TeamsView> {
  TeamsCubit get _cubit => context.read<TeamsCubit>();

  /// The search in the head: closed until asked for, and what is typed in it.
  final TextEditingController _search = TextEditingController();
  bool _searching = false;
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Widget _searchField(BuildContext context) => GlassSearchExpander(
    searching: _searching,
    hint: context.t('teams.searchHint'),
    controller: _search,
    onChanged: (value) => setState(() => _query = value),
    onOpen: () => setState(() => _searching = true),
    onClose: () => setState(() => _searching = false),
  );

  /// Name or key, folded and trimmed — the same match the projects page makes,
  /// so looking for something works the same way on both.
  List<Team> _matching(List<Team> teams) {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return teams;
    return teams
        .where(
          (t) =>
              t.name.toLowerCase().contains(query) ||
              t.key.toLowerCase().contains(query),
        )
        .toList(growable: false);
  }

  /// Keys already in use — what the create modal steps around when it suggests
  /// one from the name.
  Set<String> _takenKeys() {
    final teams = _cubit.state.data?.teams ?? const <Team>[];
    return {for (final t in teams) t.key.toUpperCase()};
  }

  Future<void> _create() async {
    final created = await showCreateTeamModal(context, takenKeys: _takenKeys());
    if (created != null && mounted) {
      await _cubit.load();
      if (mounted) context.go('/teams/${created.id}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<TeamsCubit, FetchState<TeamsData>>(
      builder: (context, state) {
        final all = state.data?.teams ?? const <Team>[];
        final teams = _matching(all);
        final compact = context.isCompact;
        final names = state.data?.names ?? const <String, String>{};
        final avatars = state.data?.avatars ?? const <String, String>{};
        final pronouns = state.data?.pronouns ?? const <String, String>{};
        return PageChrome(
          title: context.t('teams.title'),
          // One trailing action is what a phone's app bar holds, and this
          // page has exactly one.
          actions: compact
              ? [
                  PageAction(
                    icon: LucideIcons.plus,
                    label: context.t('teams.new'),
                    primary: true,
                    onTap: (_) => _create(),
                  ),
                ]
              : const [],
          // The search rides in the app bar's blur, as it does on every other
          // list page. Down the page it was a second title under the one the
          // bar already shows.
          bottom: compact ? _dockedToolbar(context) : null,
          bottomHeight: compact ? _kTeamsDockHeight : 0,
          child: RefreshIndicator(
            onRefresh: _cubit.load,
            color: AppColors.accent,
            edgeOffset: context.topGutter,
            child: CustomScrollView(
              // Its own stored offset, so it never inherits the one another
              // list left in the PageStorage bucket for this slot.
              key: const PageStorageKey<String>('teams'),
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                if (!compact)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      context.pageGutter,
                      24 + context.topGutter,
                      context.pageGutter,
                      16,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: PageHead(
                        title: context.t('teams.title'),
                        subtitle: context.t(
                          'teams.summary',
                          variables: {'count': '${all.length}'},
                          count: all.length,
                        ),
                        actions: [
                          _searchField(context),
                          PrimaryButton(
                            icon: LucideIcons.plus,
                            label: context.t('teams.new'),
                            onPressed: _create,
                          ),
                        ],
                      ),
                    ),
                  ),
                if (state.isLoading && all.isEmpty)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: HiveLoader()),
                  )
                // A list emptied by a search is not an empty list: say that
                // nothing matched, as the projects page does, instead of
                // offering to create a team to somebody who has several.
                else if (teams.isEmpty && all.isNotEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        context.pageGutter,
                        compact ? context.topGutter + 24 : 24,
                        context.pageGutter,
                        24,
                      ),
                      child: Center(
                        child: HiveEmptyState(
                          title: context.t('teams.title'),
                          message: context.t(
                            'search.noMatch',
                            variables: {'q': _query.trim()},
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  SliverLayoutBuilder(
                    builder: (context, room) => SliverPadding(
                      // On a phone the head is the app bar, and it floats
                      // over the list: without this clearance the first card
                      // starts underneath it, which reads as a list that
                      // opened halfway down and will not scroll back up. On a
                      // wide window the head sliver above has already spent it.
                      padding: EdgeInsets.fromLTRB(
                        context.pageGutter,
                        compact ? context.topGutter + context.pageGutter : 0,
                        context.pageGutter,
                        context.pageGutter + context.bottomGutter,
                      ),
                      sliver: SliverGrid(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: context.gridColumns(
                            minTileWidth: 300,
                            width: room.crossAxisExtent,
                          ),
                          mainAxisSpacing: 18,
                          crossAxisSpacing: 18,
                          mainAxisExtent: context.tileExtent(206),
                        ),
                        // The dashed tile is the empty state only. Beside
                        // real teams it was a second way to the action the
                        // bar's "+" and the head's button already offer.
                        delegate: SliverChildBuilderDelegate((context, index) {
                          if (all.isEmpty) return _NewTeamCard(onTap: _create);
                          return _TeamCard(
                            team: teams[index],
                            names: names,
                            avatars: avatars,
                            pronouns: pronouns,
                          );
                        }, childCount: all.isEmpty ? 1 : teams.length),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The phone's one docked row: the search pill inside the app bar's blur,
  /// taking the row over while somebody types in it.
  Widget _dockedToolbar(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: context.pageGutter),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: GlassSearchDock(
        searching: _searching,
        controller: _search,
        hint: context.t('teams.searchHint'),
        onChanged: (value) => setState(() => _query = value),
        onClose: () => setState(() => _searching = false),
        controls: SizedBox(
          height: kGlassControlHeight,
          child: GlassSearchButton(
            tooltip: context.t('teams.searchHint'),
            active: _query.isNotEmpty,
            onTap: () => setState(() => _searching = true),
          ),
        ),
      ),
    ),
  );
}

class _TeamCard extends StatelessWidget {
  const _TeamCard({
    required this.team,
    required this.names,
    required this.avatars,
    required this.pronouns,
  });

  final Team team;
  final Map<String, String> names;
  final Map<String, String> avatars;
  final Map<String, String> pronouns;

  @override
  Widget build(BuildContext context) {
    // Resolve "my" membership for the role badge.
    final myId = context.read<AuthBloc>().state.user?.id;
    final mine = team.membershipOf(myId);
    final memberNames = team.members
        .map((m) => names[m.userId] ?? m.userId)
        .toList();
    final memberAvatars = team.members.map((m) => avatars[m.userId]).toList();
    final memberPronouns = team.members.map((m) => pronouns[m.userId]).toList();

    return FrostedTile(
      onTap: () => context.go('/teams/${team.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TeamGlyph(team: team),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      team.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppType.title,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${team.key} · ${context.t('teams.memberCount', variables: {'count': '${team.members.length}'}, count: team.members.length)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppType.caption,
                        color: AppColors.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
              if (mine != null) ...[
                const SizedBox(width: 8),
                RoleBadge(role: mine.role, compact: true),
              ],
            ],
          ),
          if ((team.description ?? '').isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              team.description!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppType.label,
                height: 1.45,
                color: AppColors.inkSoft,
              ),
            ),
          ],
          const Spacer(),
          const SizedBox(height: 12),
          Row(
            children: [
              if (memberNames.isNotEmpty)
                Expanded(
                  child: HiveAvatarStack(
                    names: memberNames,
                    imageUrls: memberAvatars,
                    pronouns: memberPronouns,
                    size: 26,
                  ),
                )
              else
                const Spacer(),
              // The projects the team owns, as a figure with its glyph; the
              // name goes to a screen reader with it.
              Semantics(
                label: context.t('nav.projects'),
                child: Icon(
                  LucideIcons.folder,
                  size: 14,
                  color: AppColors.inkSoft,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                '${team.projectIds.length}',
                style: TextStyle(
                  fontSize: AppType.caption,
                  fontWeight: FontWeight.w600,
                  color: AppColors.inkSoft,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NewTeamCard extends StatelessWidget {
  const _NewTeamCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // A button, named by the title and hint inside.
    return Semantics(
      button: true,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTheme.radiusCard),
          child: DottedReplacementBorder(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    LucideIcons.plus,
                    size: 22,
                    color: AppColors.accentInk,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  context.t('teams.new'),
                  style: TextStyle(
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                    context.t('teams.newHint'),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppType.caption,
                      height: 1.4,
                      color: AppColors.inkFaint,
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
}

/// Dashed-border container for the "New team" card.
class DottedReplacementBorder extends StatelessWidget {
  const DottedReplacementBorder({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
        border: Border.all(
          color: AppColors.hairline,
          width: 1.5,
          style: BorderStyle.solid,
        ),
      ),
      child: Center(child: child),
    );
  }
}
