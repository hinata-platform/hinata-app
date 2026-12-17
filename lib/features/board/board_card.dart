import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/i18n/i18n.dart';
import '../../core/models/work_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/frosted_card.dart';
import 'board_manage_menu.dart';

/// A board in a grid of boards: the overview at /board and a project's boards.
///
/// A frosted tile that opens the board. Its glyph says the board's kind, its
/// name carries the tile, and one quiet line under it says the kind in words
/// and where the board draws its work from. The options button sits in the
/// corner only for someone who may manage the board.
class BoardCard extends StatelessWidget {
  const BoardCard({
    super.key,
    required this.board,
    required this.detail,
    required this.canManage,
    required this.onOpen,
  });

  final AgileBoard board;

  /// What follows the kind on the line under the name: the board's projects
  /// in the overview, nothing or a count inside one project. Empty for none.
  final String detail;

  /// Whether the options button shows. The server checks again.
  final bool canManage;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final kind = context.t(
      board.isScrum ? 'board.typeScrum' : 'board.typeKanban',
    );
    final subtitle = detail.isEmpty ? kind : '$kind · $detail';
    return FrostedTile(
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _BoardGlyph(scrum: board.isScrum),
              const Spacer(),
              // Pulled into the corner, so the 44 pt target does not push
              // the name down.
              if (canManage)
                Transform.translate(
                  offset: Offset(
                    Directionality.of(context) == TextDirection.rtl ? -8 : 8,
                    -8,
                  ),
                  child: _BoardOptionsButton(board: board),
                ),
            ],
          ),
          const Spacer(),
          Text(
            board.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: AppType.title,
              fontWeight: FontWeight.w700,
              height: 1.25,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: AppType.caption,
              color: AppColors.inkSoft,
            ),
          ),
        ],
      ),
    );
  }
}

/// The board's kind as a glyph on a soft tint: columns for Kanban, a bolt for
/// Scrum. The kind is spelled out under the name too, so the colour only
/// helps the eye and never carries it alone.
class _BoardGlyph extends StatelessWidget {
  const _BoardGlyph({required this.scrum});

  final bool scrum;

  @override
  Widget build(BuildContext context) {
    final tint = scrum ? AppColors.stProgress : AppColors.stTodo;
    return ExcludeSemantics(
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: tint.withValues(alpha: .16),
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: Icon(
          scrum ? LucideIcons.zap : LucideIcons.columns3,
          size: 20,
          color: tint,
        ),
      ),
    );
  }
}

/// The "…" in the tile's corner: opens the board's options as a glass menu.
///
/// Plain ink on the frosted face, not a glass button: glass on glass would
/// refract twice. The target is 44 pt all the same.
class _BoardOptionsButton extends StatelessWidget {
  const _BoardOptionsButton({required this.board});

  final AgileBoard board;

  @override
  Widget build(BuildContext context) => Builder(
    // Its own context, so the menu grows out of this button.
    builder: (anchor) => IconButton(
      tooltip: context.t('board.manageBoard'),
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(shape: const CircleBorder()),
      // No onChanged: renaming, re-scoping and deleting all broadcast on
      // BoardEvents, which every list of boards listens to.
      onPressed: () => openBoardManageMenu(anchor, board: board),
      icon: Icon(LucideIcons.ellipsis, size: 20, color: AppColors.inkSoft),
    ),
  );
}
