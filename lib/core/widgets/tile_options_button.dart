import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/app_colors.dart';

/// The "…" in the corner of a [FrostedTile]: opens the tile's options.
///
/// Plain ink on the frosted face, not a glass button: glass on glass would
/// refract twice. The target is 44 pt all the same, pulled 8 pt into the
/// corner so it does not push the tile's content down.
///
/// [onPressed] gets the button's own context, for a glass menu that grows out
/// of it.
class TileOptionsButton extends StatelessWidget {
  const TileOptionsButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
    this.tucked = true,
  });

  final String tooltip;
  final void Function(BuildContext anchor) onPressed;

  /// Pulled 8 pt into the corner of a tile's padding. Off for a button that
  /// already sits in the very corner, such as a [FrostedItem.corner].
  final bool tucked;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Transform.translate(
      offset: tucked ? Offset(rtl ? -8 : 8, -8) : Offset.zero,
      child: Builder(
        builder: (anchor) => IconButton(
          tooltip: tooltip,
          constraints: const BoxConstraints.tightFor(width: 44, height: 44),
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(shape: const CircleBorder()),
          onPressed: () => onPressed(anchor),
          icon: Icon(LucideIcons.ellipsis, size: 20, color: AppColors.inkSoft),
        ),
      ),
    );
  }
}
