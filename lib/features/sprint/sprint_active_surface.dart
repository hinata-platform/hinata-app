import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/i18n/i18n.dart';
import '../../core/models/work_models.dart';
import '../../core/responsive/responsive.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/hue_colors.dart';
import '../../core/theme/project_palette.dart';
import '../board/board_card_list.dart';
import '../board/board_drag.dart';
import '../board/board_issue_card.dart';
import '../board/board_swimlanes.dart';
import '../board/issue_quick_create.dart';
import '../board/wall/board_wall_columns.dart';
import '../board/wall/board_wall_cubit.dart';
import '../../core/theme/app_type.dart';

/// Active-sprint surface: the Liquid-Glass sprint header above a sprint-scoped
/// Kanban board (To Do → In Progress → In Review → Done, WIP limits, drag).
///
/// Its columns are the board's wall, searched and filtered on the server: each
/// counts every card it holds, shows the ones loaded so far and reads on as it
/// is scrolled. Side by side, every column follows the wall on its own; in
/// lanes the board is laid out from all loaded cards, and every column reads
/// on once the lanes are scrolled close to their end.
class SprintActiveSurface extends StatelessWidget {
  const SprintActiveSurface({
    super.key,
    required this.sprint,
    required this.columns,
    required this.onOpenIssue,
    required this.onMove,
    required this.onLoadMore,
    required this.quickCreateSeed,
    required this.onCreated,
    this.grouping = BoardGrouping.none,
    this.issuesById = const {},
    this.epics = const [],
    this.names = const {},
    this.pronouns = const {},
    this.avatars = const {},
    this.projectNames = const {},
    this.projectsById = const {},
    this.topInset = 0,
  });

  final Sprint sprint;

  /// The wall's columns, each with the cards loaded so far and its total.
  final List<BoardColumnView> columns;
  final void Function(Issue) onOpenIssue;

  /// Moves a card dropped on a column into that column.
  final void Function(Issue issue, BoardColumnView column) onMove;

  /// Reads the next page of the column with the given name.
  final ValueChanged<String> onLoadMore;

  /// Seeds the inline composer at the foot of a column: the sprint is this
  /// surface's own, [stateFor] resolves the column's workflow state for the
  /// project a ticket lands in.
  final IssueQuickCreateSeed Function(
    String? Function(Project project) stateFor,
  )
  quickCreateSeed;

  /// Fired once a composer created an issue, so the surface reloads.
  final ValueChanged<Issue> onCreated;

  /// Swimlane grouping for the sprint board (none = flat columns).
  final BoardGrouping grouping;

  /// The loaded cards and what they refer to, by id: what a lane resolves a
  /// card's epic or parent from.
  final Map<String, Issue> issuesById;
  final List<Issue> epics;
  final Map<String, String> names;
  final Map<String, String> avatars;
  final Map<String, String> pronouns;

  /// Project names by id — lane headers for the project grouping on a Scrum
  /// board that spans several projects.
  final Map<String, String> projectNames;

  /// The spanned projects, needed to resolve which of a merged column's states
  /// belongs to a dropped card's own project.
  final Map<String, Project> projectsById;

  /// Room left clear above the sprint header, for a phone's app bar and its
  /// docked row.
  final double topInset;

  /// Seeds the composer under [column]: a ticket written there starts in this
  /// column's own workflow state. On a merged board the column carries one state
  /// per spanned project, so the state is resolved against the project the
  /// ticket actually lands in.
  IssueQuickCreateSeed _seedFor(BoardColumnView column) => quickCreateSeed(
    (project) => column.states.isEmpty
        ? null
        : column.states.firstWhere(
            (s) => project.stateNames.any(
              (own) => own.toLowerCase() == s.toLowerCase(),
            ),
            orElse: () => column.states.first,
          ),
  );

  /// The sprint board's columns as places a card's options can move it to,
  /// tested and moved the way a drop is.
  List<BoardMoveTarget> _moveTargets(List<BoardColumnView> boardColumns) => [
    for (final column in boardColumns)
      BoardMoveTarget(
        name: column.name,
        canAccept: (issue) => sprintColumnAccepts(issue, column, projectsById),
        move: (issue) => onMove(issue, column),
      ),
  ];

  bool _isBacklogColumn(BoardColumnView c) =>
      c.name.trim().toLowerCase() == 'backlog' ||
      c.states.any((s) => s.toUpperCase() == 'BACKLOG');

  /// Swimlane board for the active sprint — reuses the shared [BoardSwimlanes]
  /// with the sprint card column so it matches the Kanban board's grouping. The
  /// lanes hold the cards loaded so far and read on as they are scrolled.
  Widget _grouped(
    BuildContext context,
    List<BoardColumnView> boardColumns,
    double gutter,
  ) {
    final lanes = computeBoardLanes(
      context: context,
      grouping: grouping,
      issues: [for (final column in boardColumns) ...column.issues],
      issuesById: issuesById,
      epics: epics,
      names: names,
      avatars: avatars,
      pronouns: pronouns,
      palette: ProjectPalette.empty,
      projectNames: projectNames,
      onOpenIssue: onOpenIssue,
    );
    if (lanes.isEmpty) {
      return Center(
        child: Text(
          context.t('board.empty'),
          style: TextStyle(color: AppColors.inkSoft),
        ),
      );
    }
    return BoardSwimlanes(
      columns: boardColumns,
      lanes: lanes,
      padding: EdgeInsets.fromLTRB(
        gutter,
        0,
        gutter,
        gutter + context.bottomGutter,
      ),
      columnBuilder: (column, colIssues, lane, width) => _SprintColumn(
        column: column,
        issues: colIssues,
        count: colIssues.length,
        names: names,
        avatars: avatars,
        pronouns: pronouns,
        laneMode: true,
        width: width,
        projectsById: projectsById,
        onAccept: (issue) => onMove(issue, column),
        onOpenIssue: onOpenIssue,
        quickCreate: _seedFor(column),
        onCreated: onCreated,
        moveTargets: _moveTargets(boardColumns),
      ),
      footerBuilder: (column) => BoardLaneFooter(name: column.name),
      onNearEnd: ({required retry}) => readOnUnderLanes(
        context.read<BoardWallCubit>(),
        [for (final column in boardColumns) column.name],
        retry: retry,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gutter = context.pageGutter;
    final boardColumns = columns
        .where((c) => !_isBacklogColumn(c))
        .toList(growable: false);

    // The sprint itself is the bar's ring button (see showSprintInfo): the
    // columns start right under the bar and keep the height a header card
    // took.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: topInset),
        Expanded(
          child: boardColumns.isEmpty
              ? Center(
                  child: Text(
                    context.t('board.empty'),
                    style: TextStyle(color: AppColors.inkSoft),
                  ),
                )
              : grouping == BoardGrouping.none
              ? BoardWallColumns(
                  names: [for (final column in boardColumns) column.name],
                  padding: EdgeInsets.fromLTRB(
                    gutter,
                    0,
                    gutter,
                    gutter + context.bottomGutter,
                  ),
                  columnBuilder: (context, slice, width) {
                    final column = slice.column;
                    return _SprintColumn(
                      column: column,
                      width: width,
                      projectsById: projectsById,
                      issues: column.issues,
                      count: column.count,
                      loadingMore: slice.loadingMore,
                      onLoadMore: slice.canLoadMore
                          ? () => onLoadMore(column.name)
                          : null,
                      names: names,
                      avatars: avatars,
                      pronouns: pronouns,
                      onAccept: (issue) => onMove(issue, column),
                      onOpenIssue: onOpenIssue,
                      quickCreate: _seedFor(column),
                      onCreated: onCreated,
                      moveTargets: _moveTargets(boardColumns),
                    );
                  },
                )
              : _grouped(context, boardColumns, gutter),
        ),
      ],
    );
  }
}

/// Whether a sprint board's [column] takes [issue]: another column, with a
/// state the card's own project has. A card from a project the column does
/// not serve was once taken, then resolved to its own state and silently
/// stayed: a gesture that looks like it worked and didn't is worse than a
/// refusal.
bool sprintColumnAccepts(
  Issue issue,
  BoardColumnView column,
  Map<String, Project> projectsById,
) =>
    !column.states.contains(issue.state) &&
    boardDropState(issue, column.states, projectsById) != null;

class _SprintColumn extends StatelessWidget {
  const _SprintColumn({
    required this.column,
    required this.issues,
    required this.count,
    required this.names,
    this.pronouns = const {},
    required this.avatars,
    required this.onAccept,
    required this.onOpenIssue,
    required this.quickCreate,
    required this.onCreated,
    this.laneMode = false,
    this.loadingMore = false,
    this.onLoadMore,
    this.width = BoardWall.columnWidth,
    this.projectsById = const {},
    this.moveTargets = const [],
  });

  final BoardColumnView column;
  final List<Issue> issues;

  /// The sprint board's columns, for a card's "Move to".
  final List<BoardMoveTarget> moveTargets;

  /// Every card the column holds, loaded or not; in a lane, the lane's.
  final int count;

  /// Display name / avatar URL per user id — a card carries only the assignee
  /// id, which is not something to render at a person.
  final Map<String, String> names;
  final Map<String, String> avatars;
  final Map<String, String> pronouns;
  final void Function(Issue) onAccept;
  final void Function(Issue) onOpenIssue;

  /// What an issue written in this column's inline composer inherits.
  final IssueQuickCreateSeed quickCreate;
  final ValueChanged<Issue> onCreated;

  /// The board's projects by id — see [_BoardColumn.projectsById]. Needed here
  /// for the same reason: a sprint board may span several projects, and a
  /// column only some of them have can't take everyone's cards.
  final Map<String, Project> projectsById;

  /// The key of [issue]'s project when this column refused it for a reason
  /// worth explaining — its workflow has no state here.
  String? _refusedProject(Issue issue, bool accepted) {
    if (accepted || column.states.contains(issue.state)) return null;
    return projectsById[issue.projectId]?.key;
  }

  /// In a swimlane the board scrolls as one unit, so the column sizes to its
  /// content (no [Flexible], which needs a bounded height). The lane also sizes
  /// the column itself, so [width] only follows it there.
  final bool laneMode;

  /// Whether the column is reading its next page.
  final bool loadingMore;

  /// Reads the column's next page; null when it holds no more.
  final VoidCallback? onLoadMore;

  /// Set by the wall from the space it has — see [boardColumnWidth].
  final double width;

  @override
  Widget build(BuildContext context) {
    final overWip = column.wipLimit != null && count > column.wipLimit!;
    // Prefer the project's configured state hue; fall back to the global palette.
    final dotColor = column.hue != null
        ? hueColor(column.hue!)
        : AppColors.stateColor(
            column.states.isNotEmpty ? column.states.first : column.name,
          );
    final countLabel = column.wipLimit != null
        ? '$count/${column.wipLimit}'
        : '$count';

    // Touch platforms get no drag — it fights the scroll gesture; state changes
    // happen in the issue detail sheet instead.
    final platform = Theme.of(context).platform;
    final isTouch =
        platform == TargetPlatform.iOS ||
        platform == TargetPlatform.android ||
        platform == TargetPlatform.fuchsia;

    return SizedBox(
      width: width,
      child: DragTarget<Issue>(
        // Was `!column.states.contains(state)` alone, with no project check: a
        // card from a project this column doesn't serve was *accepted*, then
        // resolved to its own state and silently did nothing. A gesture that
        // looks like it worked and didn't is worse than a refusal.
        onWillAcceptWithDetails: (d) {
          final accepted = sprintColumnAccepts(d.data, column, projectsById);
          boardDrag.blockedFor = _refusedProject(d.data, accepted);
          return accepted;
        },
        onAcceptWithDetails: (d) => onAccept(d.data),
        builder: (context, candidate, rejected) {
          final dropping = candidate.isNotEmpty;
          final blockedFor = dropping
              ? null
              : rejected
                    .whereType<Issue>()
                    .map((i) => _refusedProject(i, false))
                    .firstWhere((key) => key != null, orElse: () => null);
          return AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: dropping
                  ? AppColors.accentSoft
                  : BoardWall.columnFill(context),
              borderRadius: BorderRadius.circular(BoardWall.columnRadius),
              border: Border.all(
                color: dropping
                    ? AppColors.accentLine
                    : blockedFor != null
                    ? AppColors.danger.withValues(alpha: 0.8)
                    : Colors.transparent,
                width: 2,
              ),
            ),
            child: Stack(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 6, 8, 12),
                      child: Row(
                        children: [
                          Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: dotColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              column.name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: AppType.label,
                              ),
                            ),
                          ),
                          BoardColumnOwnerMark(
                            owners: boardColumnOwners(column, projectsById),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: overWip
                                  ? AppColors.dangerSoft
                                  : AppColors.surface,
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(
                                color: overWip
                                    ? AppColors.danger.withValues(alpha: 0.3)
                                    : AppColors.hairline,
                              ),
                            ),
                            child: Text(
                              countLabel,
                              style: TextStyle(
                                fontFamily: AppTheme.fontMono,
                                fontSize: AppType.caption,
                                fontWeight: FontWeight.w600,
                                color: overWip
                                    ? AppColors.dangerInk
                                    : AppColors.inkSoft,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    LaneAwareFlexible(
                      laneMode: laneMode,
                      // A column whose loaded cards all moved away still reads
                      // on, so what it holds beyond them comes into view.
                      child: issues.isEmpty && count <= issues.length
                          ? const SizedBox(height: 8)
                          : BoardCardList(
                              count: issues.length,
                              laneMode: laneMode,
                              loadingMore: loadingMore,
                              onLoadMore: onLoadMore,
                              itemBuilder: (context, index) {
                                final issue = issues[index];
                                return BoardDragCard(
                                  issue: issue,
                                  columnWidth: width,
                                  // Touch platforms: no drag — it fights the scroll
                                  // gesture; state changes happen in the sheet.
                                  enabled: !isTouch,
                                  ghost: BoardIssueCard(
                                    issue: issue,
                                    glow: dotColor,
                                    showPoints: true,
                                    assigneeName: names[issue.assigneeId],
                                    assigneeAvatar: avatars[issue.assigneeId],
                                    assigneePronouns:
                                        pronouns[issue.assigneeId],
                                    dragging: true,
                                  ),
                                  child: BoardLandingCard(
                                    issueId: issue.id,
                                    accent: dotColor,
                                    child: BoardIssueCard(
                                      issue: issue,
                                      glow: dotColor,
                                      showPoints: true,
                                      assigneeName: names[issue.assigneeId],
                                      assigneeAvatar: avatars[issue.assigneeId],
                                      assigneePronouns:
                                          pronouns[issue.assigneeId],
                                      onOpen: () => onOpenIssue(issue),
                                      onOpenIssue: onOpenIssue,
                                      moveTargets: moveTargets,
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                    // The card's future home: opens at the foot of the column in
                    // the dragged card's own height, so nothing already on the wall
                    // has to move aside.
                    BoardDropSlot(open: dropping, hasCards: issues.isNotEmpty),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: IssueQuickCreate(
                        label: context.t('board.addIssue'),
                        seed: quickCreate,
                        onCreated: onCreated,
                      ),
                    ),
                  ],
                ),
                // Over the cards, never above them — the wall does not move
                // aside for a drag. Clears the header row.
                if (blockedFor != null)
                  Positioned(
                    left: 4,
                    right: 4,
                    top: 38,
                    child: BoardColumnBlockedNote(projectKey: blockedFor),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
