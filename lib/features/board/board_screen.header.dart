part of 'board_screen.dart';

// ─────────────────────────── Sprint header & selector ─────────────────────

/// Sprint info card: "Active" pill, sprint name + goal, and a linear
/// day-progress ("Day X/Y") when the sprint has start & end dates. Stacks the
/// progress under the name on compact widths so it never overflows.
class _SprintHeader extends StatelessWidget {
  const _SprintHeader({required this.sprint});
  final Sprint sprint;

  @override
  Widget build(BuildContext context) {
    final start = sprint.startDate;
    final end = sprint.endDate;
    Widget? progress;
    if (start != null && end != null && !end.isBefore(start)) {
      final total = end.difference(start).inDays + 1;
      final today = DateTime.now();
      final dayRaw =
          DateTime(
            today.year,
            today.month,
            today.day,
          ).difference(start).inDays +
          1;
      final day = dayRaw.clamp(1, total);
      progress = _SprintProgress(value: day / total, day: day, total: total);
    }

    final compact = context.isCompact;
    final nameBlock = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          sprint.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: AppType.label,
          ),
        ),
        if ((sprint.goal ?? '').isNotEmpty)
          Text(
            sprint.goal!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: AppType.caption,
              color: AppColors.inkSoft,
            ),
          ),
      ],
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
        border: Border.all(color: AppColors.hairline),
      ),
      child: compact
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const _ActivePill(),
                    const SizedBox(width: 12),
                    Expanded(child: nameBlock),
                    SprintBudget(sprintId: sprint.id),
                  ],
                ),
                if (progress != null) ...[const SizedBox(height: 12), progress],
              ],
            )
          : Row(
              children: [
                const _ActivePill(),
                const SizedBox(width: 12),
                Expanded(child: nameBlock),
                // The sprint's own time budget (HIN-156).
                SprintBudget(sprintId: sprint.id),
                if (progress != null) ...[
                  const SizedBox(width: 16),
                  SizedBox(width: 170, child: progress),
                ],
              ],
            ),
    );
  }
}

class _ActivePill extends StatelessWidget {
  const _ActivePill();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.accentSoft,
        borderRadius: BorderRadius.circular(AppTheme.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.zap, size: 13, color: AppColors.accentInk),
          const SizedBox(width: 4),
          Text(
            context.t('board.active'),
            style: TextStyle(
              fontSize: AppType.caption,
              fontWeight: FontWeight.w600,
              color: AppColors.accentInk,
            ),
          ),
        ],
      ),
    );
  }
}

class _SprintProgress extends StatelessWidget {
  const _SprintProgress({
    required this.value,
    required this.day,
    required this.total,
  });
  final double value;
  final int day;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Expanded(child: HiveProgress(value: value, height: 6)),
        const SizedBox(width: 10),
        Text(
          context.t(
            'board.sprintDay',
            variables: {'day': '$day', 'total': '$total'},
          ),
          maxLines: 1,
          overflow: TextOverflow.clip,
          softWrap: false,
          style: TextStyle(
            fontFamily: AppTheme.fontMono,
            fontSize: AppType.caption,
            fontWeight: FontWeight.w600,
            color: AppColors.inkSoft,
          ),
        ),
      ],
    );
  }
}

class _SprintSelector extends StatelessWidget {
  const _SprintSelector({
    required this.sprints,
    required this.selected,
    required this.onChanged,
  });

  final List<Sprint> sprints;
  final String? selected;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final label = selected != null
        ? sprints.where((s) => s.id == selected).firstOrNull?.name ??
              context.t('board.allSprints')
        : context.t('board.allSprints');
    return GlassPopupMenu<String?>(
      onSelected: onChanged,
      items: [
        GlassMenuItem(
          value: null,
          label: context.t('board.allSprints'),
          checked: selected == null,
        ),
        for (final s in sprints)
          GlassMenuItem(value: s.id, label: s.name, checked: s.id == selected),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppTheme.radiusControl),
          border: Border.all(color: AppColors.hairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.zap, size: 15, color: AppColors.inkSoft),
            const SizedBox(width: 7),
            Text(
              label,
              style: const TextStyle(
                fontSize: AppType.label,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 4),
            Icon(LucideIcons.chevronDown, size: 16, color: AppColors.inkSoft),
          ],
        ),
      ),
    );
  }
}
