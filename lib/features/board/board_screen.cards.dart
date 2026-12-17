part of 'board_screen.dart';

// ─────────────────────────── Kanban column ────────────────────────────────

/// Where the "no status here" note floats: clear of the column's header row
/// (its 6px top padding, the ~20px title row and its 12px bottom padding).
const double _blockedNoteTop = 38;

class _BoardColumn extends StatefulWidget {
  const _BoardColumn({
    required this.column,
    required this.issues,
    required this.palette,
    required this.names,
    required this.avatars,
    required this.pronouns,
    required this.onAccept,
    required this.canAccept,
    required this.quickCreate,
    required this.onCreated,
    required this.onOpenIssue,
    this.laneMode = false,
    this.width = BoardWall.columnWidth,
    this.projectsById = const {},
    this.loadingMore = false,
    this.onLoadMore,
    this.moveTargets = const [],
  });

  final BoardColumnView column;
  final List<Issue> issues;
  final ProjectPalette palette;
  final Map<String, String> names;
  final Map<String, String> avatars;
  final Map<String, String> pronouns;

  /// The board's projects by id — more than one on a merged board, where the
  /// column says which of them it belongs to and a refused drop says whose
  /// workflow is missing the state. Empty on a single-project board, where
  /// neither question can arise.
  final Map<String, Project> projectsById;
  final void Function(Issue) onAccept;

  /// Whether this column is a legal home for [issue] — false for the column it
  /// already sits in and for a merged cross-project column that doesn't carry
  /// the card's own workflow. Drives the drop affordance so an impossible drop
  /// is refused while it's still in the air, not with a toast afterwards.
  final bool Function(Issue) canAccept;

  /// What an issue written in this column's inline composer inherits — the
  /// column's project(s) and workflow state, plus any lane pre-fills.
  final IssueQuickCreateSeed quickCreate;

  /// Fired once the composer created an issue, so the board reloads.
  final ValueChanged<Issue> onCreated;
  final void Function(Issue) onOpenIssue;

  /// In a swimlane the board scrolls as one unit, so the column sizes to its
  /// content (no [Flexible], which needs a bounded height) instead of filling
  /// the viewport like the flat board's horizontally-scrolled columns. The lane
  /// also sizes the column itself, so [width] is ignored there.
  final bool laneMode;

  /// Set by the wall from the space it has — see [boardColumnWidth].
  final double width;

  /// Whether the column is reading its next page right now.
  final bool loadingMore;

  /// Reads the column's next page. Null when the column holds no more, while
  /// the whole wall is read again, and in a lane, where the board reads on
  /// under its lanes.
  final VoidCallback? onLoadMore;

  /// The board's columns, for a card's "Move to".
  final List<BoardMoveTarget> moveTargets;

  @override
  State<_BoardColumn> createState() => _BoardColumnState();
}

class _BoardColumnState extends State<_BoardColumn> {
  bool _hovered = false;

  /// The key of [issue]'s project when this column refused it for a reason
  /// worth explaining — its workflow has no state here. Null when the drop is
  /// legal, when the card already sits in this column (nothing to explain), and
  /// on a single-project board, where the case cannot arise.
  String? _refusedProject(Issue issue, bool accepted) {
    if (accepted || widget.column.states.contains(issue.state)) return null;
    return widget.projectsById[issue.projectId]?.key;
  }

  @override
  Widget build(BuildContext context) {
    final column = widget.column;
    final issues = widget.issues;
    // A lane counts the cards of its group; the flat wall every card the column
    // holds on the server, loaded or not.
    final count = widget.laneMode ? issues.length : column.count;
    final overWip = column.wipLimit != null && count > column.wipLimit!;
    // Tint from the column's first workflow state, falling back to its display
    // name so the header dot still matches the theme when `states` is empty.
    // stateColor normalises case/separators, so either form resolves correctly.
    final dotColor = widget.palette.stateColor(
      column.states.isNotEmpty ? column.states.first : column.name,
    );
    final countLabel = column.wipLimit != null
        ? '$count/${column.wipLimit}'
        : '$count';

    // On mouse-driven platforms the "add issue" button stays hidden until the
    // column is hovered; on touch platforms (no hover) it's always visible.
    final platform = Theme.of(context).platform;
    final isTouch =
        platform == TargetPlatform.iOS ||
        platform == TargetPlatform.android ||
        platform == TargetPlatform.fuchsia;
    final revealAdd = isTouch || _hovered;

    return SizedBox(
      width: widget.width,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: DragTarget<Issue>(
          onWillAcceptWithDetails: (details) {
            final accepted = widget.canAccept(details.data);
            // Remember why this column said no, so the release can explain it
            // even though a refused drop never reaches [onAccept].
            boardDrag.blockedFor = _refusedProject(details.data, accepted);
            return accepted;
          },
          onAcceptWithDetails: (details) => widget.onAccept(details.data),
          builder: (context, candidates, rejected) {
            final dropping = candidates.isNotEmpty;
            // A card hovering the column it already sits in is just home, so it
            // stays neutral; only a column that could never hold this card —
            // a merged cross-project column without its workflow — says no.
            final blockedFor = dropping
                ? null
                : rejected
                      .whereType<Issue>()
                      .map((i) => _refusedProject(i, false))
                      .firstWhere((key) => key != null, orElse: () => null);
            final blocked =
                !dropping &&
                rejected.whereType<Issue>().any(
                  (i) => !column.states.contains(i.state),
                );
            return AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: dropping
                    ? AppColors.accentSoft
                    : BoardWall.columnFill(context),
                borderRadius: BorderRadius.circular(BoardWall.columnRadius),
                border: Border.all(
                  width: 2,
                  color: dropping
                      ? AppColors.accentLine
                      : blocked
                      // Was 0.35 — on the dark canvas that read as no feedback
                      // at all, which is how a refusal became a mystery.
                      ? AppColors.danger.withValues(alpha: 0.8)
                      : Colors.transparent,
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
                              owners: boardColumnOwners(
                                column,
                                widget.projectsById,
                              ),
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
                        laneMode: widget.laneMode,
                        // A column whose loaded cards all moved away still
                        // reads on, so what it holds beyond them comes in.
                        child: issues.isEmpty && count <= issues.length
                            ? const SizedBox(height: 8)
                            : BoardCardList(
                                count: issues.length,
                                laneMode: widget.laneMode,
                                loadingMore: widget.loadingMore,
                                onLoadMore: widget.onLoadMore,
                                itemBuilder: (context, index) {
                                  final issue = issues[index];
                                  // Plays only for the card that just completed a
                                  // drop; every other card renders untouched.
                                  final card = BoardLandingCard(
                                    issueId: issue.id,
                                    accent: dotColor,
                                    child: BoardIssueCard(
                                      issue: issue,
                                      glow: dotColor,
                                      palette: widget.palette,
                                      assigneeName:
                                          widget.names[issue.assigneeId],
                                      assigneeAvatar:
                                          widget.avatars[issue.assigneeId],
                                      assigneePronouns:
                                          widget.pronouns[issue.assigneeId],
                                      onOpen: () => widget.onOpenIssue(issue),
                                      onOpenIssue: widget.onOpenIssue,
                                      moveTargets: widget.moveTargets,
                                    ),
                                  );
                                  return BoardDragCard(
                                    issue: issue,
                                    columnWidth: widget.width,
                                    // Touch platforms: no drag — it fights the
                                    // scroll gesture. "Move to" in the card's
                                    // options moves it there instead.
                                    enabled: !isTouch,
                                    ghost: BoardIssueCard(
                                      issue: issue,
                                      glow: dotColor,
                                      palette: widget.palette,
                                      assigneeName:
                                          widget.names[issue.assigneeId],
                                      assigneeAvatar:
                                          widget.avatars[issue.assigneeId],
                                      assigneePronouns:
                                          widget.pronouns[issue.assigneeId],
                                      dragging: true,
                                    ),
                                    child: card,
                                  );
                                },
                              ),
                      ),
                      // The card's future home: opens at the foot of the column in
                      // the dragged card's own height, so nothing already on the
                      // wall has to move aside.
                      BoardDropSlot(
                        open: dropping,
                        hasCards: issues.isNotEmpty,
                      ),
                      const SizedBox(height: 8),
                      // Reveal the add button on hover (mouse) / always (touch); keep
                      // its space reserved so columns don't resize. Tapping it
                      // opens the inline composer right here, which stays put
                      // regardless of hover — it holds the user's draft.
                      SizedBox(
                        width: double.infinity,
                        child: IssueQuickCreate(
                          label: context.t('board.addIssue'),
                          dimmed: !revealAdd,
                          seed: widget.quickCreate,
                          onCreated: widget.onCreated,
                        ),
                      ),
                    ],
                  ),
                  // Drawn *over* the cards, never above them: on this wall
                  // nothing moves aside for a drag, and an explanation is no
                  // reason to break that. Sits just clear of the header row.
                  if (blockedFor != null)
                    Positioned(
                      left: 4,
                      right: 4,
                      top: _blockedNoteTop,
                      child: BoardColumnBlockedNote(projectKey: blockedFor),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
