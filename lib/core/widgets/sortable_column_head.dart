import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../i18n/i18n.dart';
import '../theme/app_colors.dart';
import '../theme/app_type.dart';

/// The heading of a table column that orders the table when clicked (HP-66).
///
/// It reads as the other headings do, in small capitals, until the table is
/// ordered by it: then an arrow follows the name, up for ascending and down for
/// descending. A table in its own order shows no arrow at all, so an arrow
/// always means somebody chose it.
///
/// The whole heading is the target, at least [minHeight] tall, with a pointer
/// and a hover tint on a desktop, focusable and pressed with Enter or Space
/// from a keyboard. A screen reader hears it as a button with its name, how
/// the table runs by it, and what pressing it does.
class SortableColumnHead extends StatelessWidget {
  const SortableColumnHead({
    super.key,
    required this.label,
    required this.ascending,
    required this.onTap,
    this.alignEnd = false,
    this.minHeight = 32,
  });

  /// The column's name, as written; it is shown in capitals.
  final String label;

  /// How the table runs by this column: true ascending, false descending, null
  /// when the table is not ordered by it.
  final bool? ascending;

  /// Orders the table by this column; null for a heading that does not.
  final VoidCallback? onTap;

  /// Puts the name at the end of the cell, for a column of figures.
  final bool alignEnd;

  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final active = ascending != null;
    final style = TextStyle(
      fontSize: AppType.caption,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.6,
      color: active ? AppColors.ink : AppColors.inkFaint,
    );
    final text = Text(
      label.toUpperCase(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: text),
        if (active) ...[
          const SizedBox(width: 4),
          Icon(
            ascending! ? LucideIcons.arrowUp : LucideIcons.arrowDown,
            size: 12,
            color: AppColors.accentInk,
          ),
        ],
      ],
    );
    final aligned = Align(
      alignment: alignEnd
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: row,
    );
    final tap = onTap;
    if (tap == null) {
      return ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight),
        child: aligned,
      );
    }
    return Semantics(
      button: true,
      label: label,
      value: switch (ascending) {
        true => context.t('table.sortedAscending'),
        false => context.t('table.sortedDescending'),
        null => null,
      },
      hint: context.t('table.sortHint'),
      // The name is said once, by this node; the press stays with it.
      child: InkWell(
        onTap: tap,
        borderRadius: BorderRadius.circular(6),
        mouseCursor: SystemMouseCursors.click,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          // No inset: the name sits exactly over its column's values.
          child: ExcludeSemantics(child: aligned),
        ),
      ),
    );
  }
}
