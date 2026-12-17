import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/i18n/i18n.dart';
import '../../../core/models/work_models.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_type.dart';
import '../../../core/widgets/hive_widgets.dart';
import '../../time/budget/sprint_budget.dart';
import '../modals/glass_modal.dart';
import '../sprint_format.dart';

/// How far [sprint] has run, 0 to 1, by its days: what the bar's ring shows.
double sprintRunProgress(Sprint sprint) {
  final day = sprintDay(sprint.startDate, sprint.endDate);
  if (day == null || day.total == 0) return 0;
  return day.day / day.total;
}

/// The bar button's name, read aloud and shown on a wide window: the sprint
/// and the day it is on, or only the sprint when it has no dates.
String sprintRunLabel(BuildContext context, Sprint sprint) {
  final day = sprintDay(sprint.startDate, sprint.endDate);
  if (day == null) return sprint.name;
  return context.t(
    'sprint.info.button',
    variables: {
      'name': sprint.name,
      'day': '${day.day}',
      'total': '${day.total}',
    },
  );
}

/// Opens the details of the running [sprint] from the bar's ring button: as a
/// glass sheet on a phone, hung off the button on a wider window.
void showSprintInfo(BuildContext context, Sprint sprint, {Rect? anchor}) {
  Widget body(BuildContext _) => SprintInfoPanel(sprint: sprint);
  if (anchor != null &&
      MediaQuery.sizeOf(context).width >= kGlassPopoverBreakpoint) {
    showGlassAnchoredPopover<void>(
      context,
      anchorRect: anchor,
      width: 340,
      minHeight: 160,
      maxHeight: 460,
      builder: body,
    );
  } else {
    showGlassBottomSheet<void>(context, builder: body);
  }
}

/// The running sprint in full: what the board's header card used to show
/// above the columns, now one tap away so the columns keep the height.
/// Name, goal, dates, how far it has run, and its time budget.
class SprintInfoPanel extends StatelessWidget {
  const SprintInfoPanel({super.key, required this.sprint});

  final Sprint sprint;

  @override
  Widget build(BuildContext context) {
    final day = sprintDay(sprint.startDate, sprint.endDate);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final start = sprint.startDate;
    final end = sprint.endDate;
    final period = start == null || end == null
        ? null
        : '${DateFormat.MMMd(locale).format(start)} – '
              '${DateFormat.MMMd(locale).format(end)}';
    final goal = sprint.goal?.trim() ?? '';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _ActiveBadge(label: context.t('board.active')),
          const SizedBox(height: 10),
          Semantics(
            header: true,
            child: Text(
              sprint.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppTheme.fontBrand,
                fontSize: AppType.title,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.2,
                height: 1.2,
                color: AppColors.ink,
              ),
            ),
          ),
          if (goal.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              goal,
              style: TextStyle(
                fontSize: AppType.body,
                height: 1.4,
                color: AppColors.inkSoft,
              ),
            ),
          ],
          if (day != null) ...[
            const SizedBox(height: 18),
            MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        context.t(
                          'sprint.info.day',
                          variables: {
                            'day': '${day.day}',
                            'total': '${day.total}',
                          },
                        ),
                        style: TextStyle(
                          fontSize: AppType.label,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      if (period != null)
                        Text(
                          period,
                          style: TextStyle(
                            fontSize: AppType.label,
                            color: AppColors.inkSoft,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ExcludeSemantics(
                    child: HiveProgress(
                      value: day.total == 0 ? 0 : day.day / day.total,
                      height: 6,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          // Shows nothing when time is not tracked, or for a sprint without a
          // budget that the reader may not set one for.
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: SprintBudget(sprintId: sprint.id),
          ),
        ],
      ),
    );
  }
}

class _ActiveBadge extends StatelessWidget {
  const _ActiveBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
    decoration: BoxDecoration(
      color: AppColors.accent,
      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(LucideIcons.zap, size: 13, color: AppColors.onAccent),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: AppType.caption,
              fontWeight: FontWeight.w700,
              color: AppColors.onAccent,
            ),
          ),
        ),
      ],
    ),
  );
}
