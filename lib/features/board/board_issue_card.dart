import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n/i18n.dart';
import '../../core/models/work_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_type.dart';
import '../../core/theme/project_palette.dart';
import '../../core/widgets/frosted_card.dart';
import '../../core/widgets/hive_widgets.dart';
import '../../core/widgets/subtask_widgets.dart';
import '../../core/widgets/user_pronouns.dart';
import '../issues/issue_card_menu.dart';

/// A column a card can be moved to from its options, for everyone who does
/// not drag: touch, where the wall does not drag at all, a keyboard, a switch.
class BoardMoveTarget {
  const BoardMoveTarget({
    required this.name,
    required this.canAccept,
    required this.move,
  });

  /// The column's name, as its header shows it.
  final String name;

  /// Whether the column would take the card: the same test the drop uses.
  final bool Function(Issue issue) canAccept;
  final void Function(Issue issue) move;
}

/// An issue on a board, Kanban and Scrum alike.
///
/// A frosted item lit from its top-start corner in its column's status
/// colour. The first row says what the issue is (type glyph and key) and how
/// urgent (priority glyph, its name in the tooltip), with the story points on
/// a Scrum board. The title carries the card in up to three lines; labels,
/// the time spent, the due date and the assignee follow quietly. The options
/// button in the corner moves the card to another column and copies its link.
///
/// With a mouse the "…" waits until the card is hovered, focused or its menu
/// is open: at rest the priority sits in its place at the trailing edge, and
/// slides aside as the "…" fades in. Touch keeps both in sight at all times.
class BoardIssueCard extends StatefulWidget {
  const BoardIssueCard({
    super.key,
    required this.issue,
    required this.glow,
    this.palette,
    this.assigneeName,
    this.assigneeAvatar,
    this.assigneePronouns,
    this.showPoints = false,
    this.dragging = false,
    this.onOpen,
    this.onOpenIssue,
    this.moveTargets = const [],
  });

  final Issue issue;

  /// The status colour of the column the card sits in. A carried card keeps
  /// the one it was picked up with, so the light does not flicker over the
  /// columns it passes.
  final Color glow;

  /// The project's label hues; null draws labels neutral.
  final ProjectPalette? palette;
  final String? assigneeName;
  final String? assigneeAvatar;
  final String? assigneePronouns;

  /// Story points beside the priority, on a Scrum board.
  final bool showPoints;

  /// The copy that follows the pointer while a card is carried: no options
  /// and no sub-task list, as nothing on it can be pressed.
  final bool dragging;
  final VoidCallback? onOpen;

  /// Opens a sub-task from the card's sub-task list.
  final void Function(Issue)? onOpenIssue;

  /// The board's columns, for "Move to".
  final List<BoardMoveTarget> moveTargets;

  /// How far the priority moves aside for the "…": the room the first row
  /// keeps for the button in the card's corner.
  static const double cornerReserve = 30;

  @override
  State<BoardIssueCard> createState() => _BoardIssueCardState();
}

class _BoardIssueCardState extends State<BoardIssueCard> {
  final _mouse = RendererBinding.instance.mouseTracker;
  late bool _mouseConnected = _mouse.mouseIsConnected;
  bool _hovered = false;
  bool _focused = false;
  bool _menuOpen = false;

  /// Whether the "…" is in sight. Only the button and the priority listen,
  /// so hovering a card never rebuilds the rest of it.
  late final _shown = ValueNotifier<bool>(_resolve());

  @override
  void initState() {
    super.initState();
    _mouse.addListener(_mouseChanged);
  }

  @override
  void dispose() {
    _mouse.removeListener(_mouseChanged);
    _shown.dispose();
    super.dispose();
  }

  void _mouseChanged() {
    if (_mouse.mouseIsConnected == _mouseConnected) return;
    _mouseConnected = _mouse.mouseIsConnected;
    _update();
  }

  bool _resolve() => !_mouseConnected || _hovered || _focused || _menuOpen;

  void _update() {
    if (mounted) _shown.value = _resolve();
  }

  void _menu(bool open) {
    _menuOpen = open;
    _update();
  }

  Future<void> _secondary(TapUpDetails details) async {
    _menu(true);
    try {
      await showIssueCardMenuAt(
        context,
        details,
        issue: widget.issue,
        actions: _actions(context),
      );
    } finally {
      _menu(false);
    }
  }

  List<IssueCardAction> _actions(BuildContext context) {
    final issue = widget.issue;
    final moveTargets = widget.moveTargets;
    final targets = [
      for (final target in moveTargets)
        if (target.canAccept(issue)) target,
    ];
    return [
      if (targets.isNotEmpty)
        IssueCardAction(
          label: context.t('board.moveTo'),
          icon: LucideIcons.arrowRightLeft,
          children: [
            for (final target in targets)
              IssueCardAction(
                label: target.name,
                icon: LucideIcons.columns3,
                onSelected: () => target.move(issue),
              ),
          ],
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final issue = widget.issue;
    final palette = widget.palette;
    final assigneeName = widget.assigneeName;
    final onOpenIssue = widget.onOpenIssue;
    final dragging = widget.dragging;
    final due = dueLabel(context, issue.dueDate);
    final interactive = !dragging;
    final spent = issue.estimateMinutes != null && issue.estimateMinutes! > 0;
    final card = FrostedItem(
      onTap: interactive ? widget.onOpen : null,
      onSecondaryTapUp: interactive ? _secondary : null,
      glow: widget.glow,
      padding: EdgeInsets.zero,
      corner: interactive
          ? _Reveal(
              shown: _shown,
              child: IssueCardOptionsButton(
                issue: issue,
                actions: _actions(context),
                onMenuOpen: _menu,
              ),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    TypeGlyph(type: issue.type, size: 20),
                    const SizedBox(width: 8),
                    // A key never breaks; it ends in an ellipsis if it must.
                    Expanded(
                      child: Text(
                        issue.readableId,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontMono,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: AppColors.inkSoft,
                        ),
                      ),
                    ),
                    _MakeRoom(
                      shown: interactive ? _shown : null,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Tooltip(
                            message: context.t(
                              'priority.${issue.priority.toLowerCase()}',
                            ),
                            child: PriorityFlag(priority: issue.priority),
                          ),
                          if (widget.showPoints) ...[
                            const SizedBox(width: 8),
                            _PointsPill(points: issue.storyPoints),
                          ],
                        ],
                      ),
                    ),
                    // Room for the options button in the card's corner.
                    if (interactive)
                      const SizedBox(width: BoardIssueCard.cornerReserve),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  issue.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: AppType.body,
                    height: 1.3,
                    color: AppColors.ink,
                  ),
                ),
                if (issue.tags.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: [
                      for (final tag in issue.tags.take(3))
                        LabelTag(tag, hue: palette?.labelHue(tag)),
                    ],
                  ),
                ],
                if (spent || due != null || issue.assigneeId != null) ...[
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      // The facts wrap under each other before they push the
                      // avatar off a narrow column.
                      Expanded(
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            if (spent)
                              _MiniMeta(
                                icon: LucideIcons.timer,
                                text: fmtDuration(context, issue.spentMinutes),
                              ),
                            if (due != null)
                              _MiniMeta(
                                // A deadline that follows the project's event
                                // date gets the clock glyph: the date will move.
                                icon: issue.dueOffset == null
                                    ? LucideIcons.calendar
                                    : LucideIcons.calendarClock,
                                text: due.text,
                                late: due.late,
                              ),
                          ],
                        ),
                      ),
                      if (issue.assigneeId != null) ...[
                        const SizedBox(width: 8),
                        Tooltip(
                          message: personTooltip(
                            name: assigneeName ?? issue.assigneeId!,
                            pronouns: widget.assigneePronouns,
                          ),
                          child: HiveAvatar(
                            name: assigneeName ?? issue.assigneeId!,
                            imageUrl: widget.assigneeAvatar,
                            size: 24,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
          // The sub-tasks on demand, the card's full width under its body.
          if (interactive && onOpenIssue != null && issue.hasSubtasks)
            SubtaskExpander(issue: issue, onOpenChild: onOpenIssue),
        ],
      ),
    );
    if (!interactive) return card;
    return MouseRegion(
      onEnter: (_) {
        _hovered = true;
        _update();
      },
      onExit: (_) {
        _hovered = false;
        _update();
      },
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        onFocusChange: (focused) {
          _focused = focused;
          _update();
        },
        child: card,
      ),
    );
  }
}

/// The reveal's timing: in at 200 ms, out a little quicker, nothing at all
/// under Reduce Motion.
Duration _revealDuration(BuildContext context, bool shown) {
  final reduce =
      MediaQuery.disableAnimationsOf(context) ||
      WidgetsBinding
          .instance
          .platformDispatcher
          .accessibilityFeatures
          .reduceMotion;
  if (reduce) return Duration.zero;
  return Duration(milliseconds: shown ? 200 : 160);
}

/// The "…" fading in and out. Invisible, it stays in the semantics tree and
/// in the focus order, and a Tab onto it brings it back into sight.
class _Reveal extends StatelessWidget {
  const _Reveal({required this.shown, required this.child});

  final ValueListenable<bool> shown;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: shown,
    child: child,
    builder: (context, shown, child) => AnimatedOpacity(
      opacity: shown ? 1 : 0,
      duration: _revealDuration(context, shown),
      // In once the priority has mostly made room; out before it returns,
      // so the two never sit on top of each other.
      curve: shown
          ? const Interval(.35, 1, curve: Curves.easeOutCubic)
          : const Interval(0, .6, curve: Curves.easeOutCubic),
      alwaysIncludeSemantics: true,
      child: child,
    ),
  );
}

/// The priority (and points) stepping aside for the "…": at rest they sit at
/// the trailing edge, in the button's room. Moved by a transform, so the row
/// never lays out again; null [shown] keeps them in place.
class _MakeRoom extends StatelessWidget {
  const _MakeRoom({required this.shown, required this.child});

  final ValueListenable<bool>? shown;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shown = this.shown;
    if (shown == null) return child;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return ValueListenableBuilder<bool>(
      valueListenable: shown,
      child: child,
      builder: (context, shown, child) => TweenAnimationBuilder<double>(
        tween: Tween(end: shown ? 0 : BoardIssueCard.cornerReserve),
        duration: _revealDuration(context, shown),
        curve: Curves.easeOutCubic,
        child: child,
        builder: (context, shift, child) => Transform.translate(
          offset: Offset(rtl ? -shift : shift, 0),
          child: child,
        ),
      ),
    );
  }
}

class _MiniMeta extends StatelessWidget {
  const _MiniMeta({required this.icon, required this.text, this.late = false});

  final IconData icon;
  final String text;
  final bool late;

  @override
  Widget build(BuildContext context) {
    final color = late ? AppColors.dangerInk : AppColors.inkSoft;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontMono,
              fontSize: AppType.caption,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

/// The story points as a small capsule; a dash for none yet.
class _PointsPill extends StatelessWidget {
  const _PointsPill({required this.points});

  final int? points;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: context.t('sprint.estimate.title'),
      value: points == null
          ? null
          : context.t('sprint.estimate.value', count: points),
      child: ExcludeSemantics(
        child: Container(
          constraints: const BoxConstraints(minWidth: 24, minHeight: 20),
          padding: const EdgeInsets.symmetric(horizontal: 7),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.ink.withValues(alpha: .07),
            borderRadius: BorderRadius.circular(AppTheme.radiusPill),
          ),
          child: Text(
            points == null ? '—' : '$points',
            style: TextStyle(
              fontFamily: AppTheme.fontMono,
              fontSize: AppType.caption,
              fontWeight: FontWeight.w700,
              color: points == null ? AppColors.inkSoft : AppColors.ink,
            ),
          ),
        ),
      ),
    );
  }
}
