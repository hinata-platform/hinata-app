import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/i18n/i18n.dart';
import '../../../core/models/work_models.dart';
import '../../../core/responsive/responsive.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/frosted_card.dart';
import '../../../core/widgets/hive_widgets.dart';
import '../../../core/widgets/subtask_widgets.dart';
import '../../../core/widgets/user_pronouns.dart';
import '../../../core/theme/app_type.dart';
import '../../issues/issue_card_menu.dart';

/// A place an issue can be planned into: a sprint, or the backlog for a null
/// [sprintId].
typedef PlanMoveTarget = ({String? sprintId, String name});

/// One draggable issue row in the planning surface, on the frosted face of the
/// board's cards: select check · type glyph · id · title · first tag ·
/// priority · points badge (tap → poker) · assignee. Drops the tag chip on
/// phones to avoid overflow. A long press or a right click opens its options,
/// the move into another sprint or the backlog first: on a touch screen the
/// row does not drag, so the menu is where it moves from.
class PlanRow extends StatelessWidget {
  const PlanRow({
    super.key,
    required this.issue,
    required this.selected,
    required this.onToggleSelect,
    required this.onOpen,
    required this.onEstimate,
    this.moveTargets = const [],
    this.onMoveTo,
    this.assigneeName,
    this.assigneeAvatar,
    this.assigneePronouns,
  });

  final Issue issue;

  /// The assignee's display name and avatar, resolved by the surface from the
  /// board's user directory. The issue itself only carries the assignee *id*,
  /// and an id has no initials worth drawing.
  final String? assigneeName;
  final String? assigneeAvatar;
  final String? assigneePronouns;
  final bool selected;
  final VoidCallback onToggleSelect;
  final VoidCallback onOpen;
  final VoidCallback onEstimate;

  /// Every sprint and the backlog, in the order the surface shows them; the
  /// one the issue is in is left out of the menu.
  final List<PlanMoveTarget> moveTargets;

  /// Moves the issue into the sprint with this id, or the backlog for null.
  final ValueChanged<String?>? onMoveTo;

  List<IssueCardAction> _actions(BuildContext context) => [
    if (onMoveTo case final move?)
      if (moveTargets.where((t) => t.sprintId != issue.sprintId).toList()
          case final targets when targets.isNotEmpty)
        IssueCardAction(
          label: context.t('sprint.moveTo'),
          icon: LucideIcons.arrowRightLeft,
          children: [
            for (final target in targets)
              IssueCardAction(
                label: target.name,
                icon: target.sprintId == null
                    ? LucideIcons.inbox
                    : LucideIcons.zap,
                onSelected: () => move(target.sprintId),
              ),
          ],
        ),
    IssueCardAction(
      label: context.t('sprint.estimate.title'),
      icon: LucideIcons.gauge,
      onSelected: onEstimate,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final tag = issue.tags.isNotEmpty ? issue.tags.first : null;
    // One line on the frosted face, 44 pt high: the check box and the points
    // take the full height as their targets. Its options open on a long press
    // or a right click; every one of them is also on the row or in the issue.
    return FrostedItem(
      onTap: onOpen,
      onLongPress: () {
        final box = context.findRenderObject() as RenderBox?;
        if (box == null || !box.hasSize) return;
        showIssueCardMenu(
          context,
          issue: issue,
          anchorRect: box.localToGlobal(Offset.zero) & box.size,
          actions: _actions(context),
        );
      },
      onSecondaryTapUp: (details) => showIssueCardMenuAt(
        context,
        details,
        issue: issue,
        actions: _actions(context),
      ),
      selected: selected,
      padding: const EdgeInsetsDirectional.only(end: 12),
      child: Row(
        children: [
          _Checkbox(
            selected: selected,
            label: context.t(
              'sprint.selectIssue',
              variables: {'issue': issue.readableId},
            ),
            onTap: onToggleSelect,
          ),
          TypeGlyph(type: issue.type, size: 18),
          const SizedBox(width: 8),
          IdMono(issue.readableId),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              issue.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppType.label,
                fontWeight: FontWeight.w600,
                color: AppColors.ink,
              ),
            ),
          ),
          if (tag != null && !context.isCompact) ...[
            const SizedBox(width: 8),
            LabelTag(tag),
          ],
          if (issue.hasSubtasks) ...[
            const SizedBox(width: 8),
            SubtaskBadge(issue: issue),
          ],
          const SizedBox(width: 8),
          Tooltip(
            message: context.t('priority.${issue.priority.toLowerCase()}'),
            child: PriorityFlag(priority: issue.priority),
          ),
          _PointsBadge(points: issue.storyPoints, onTap: onEstimate),
          if (issue.assigneeId != null)
            Tooltip(
              message: personTooltip(
                name: assigneeName ?? issue.assigneeId!,
                pronouns: assigneePronouns,
              ),
              child: HiveAvatar(
                name: assigneeName ?? issue.assigneeId!,
                imageUrl: assigneeAvatar,
                size: 24,
              ),
            )
          else
            const SizedBox(width: 24),
        ],
      ),
    );
  }
}

class _Checkbox extends StatelessWidget {
  const _Checkbox({
    required this.selected,
    required this.label,
    required this.onTap,
  });

  final bool selected;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: selected,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        // The row's start padding, the gap after the box and the row's full
        // height belong to the hit area: the 20 pt box is a 44 x 44 pt target.
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 12, 12),
          child: Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              color: selected ? AppColors.accent : Colors.transparent,
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? AppColors.accent : AppColors.inkFaint,
                width: 1.5,
              ),
            ),
            child: selected
                ? Icon(LucideIcons.check, size: 13, color: AppColors.onAccent)
                : null,
          ),
        ),
      ),
    );
  }
}

class _PointsBadge extends StatelessWidget {
  const _PointsBadge({required this.points, required this.onTap});

  final int? points;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final empty = points == null;
    return Semantics(
      button: true,
      label: context.t('sprint.estimate.title'),
      value: empty ? null : context.t('sprint.estimate.value', count: points),
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        // The room around the badge and the row's full height belong to the
        // hit area: the 22 pt pill is a 44 x 44 pt target.
        child: Container(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 11),
          alignment: Alignment.center,
          child: Container(
            constraints: const BoxConstraints(minWidth: 24, minHeight: 22),
            padding: const EdgeInsets.symmetric(horizontal: 7),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: empty
                  ? Colors.transparent
                  : AppColors.ink.withValues(alpha: .07),
              borderRadius: BorderRadius.circular(AppTheme.radiusPill),
              border: empty ? Border.all(color: AppColors.inkFaint) : null,
            ),
            // The dash would be read out as punctuation; the value says it.
            child: ExcludeSemantics(
              child: Text(
                empty ? '—' : '$points',
                style: TextStyle(
                  fontFamily: AppTheme.fontMono,
                  fontSize: AppType.caption,
                  fontWeight: FontWeight.w700,
                  color: empty ? AppColors.inkSoft : AppColors.ink,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
