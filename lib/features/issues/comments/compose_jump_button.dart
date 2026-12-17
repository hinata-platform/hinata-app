import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassButton, GlassQuality, LiquidRoundedSuperellipse;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/i18n/i18n.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_type.dart';
import '../../../core/theme/glass_chrome.dart' show navGlass;
import '../../../core/widgets/frosted_surface.dart';

/// The "Comment" capsule of the wide issue view (HP-79).
///
/// The composer sits at the top of the conversation. Once it has scrolled out
/// of sight, this capsule floats at the bottom of the comment column and
/// brings it back, open. It is navigation chrome over content, so it is glass
/// where the platform renders glass and frosted on the web.
class ComposeJumpButton extends StatelessWidget {
  const ComposeJumpButton({required this.onTap, super.key});

  final VoidCallback onTap;

  static bool get _glass =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.macOS);

  @override
  Widget build(BuildContext context) {
    final dark = AppColors.brightness == Brightness.dark;
    final label = context.t('comments.compose');
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.messageSquarePlus, size: 18, color: AppColors.ink),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: AppType.label,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
        ],
      ),
    );
    final Widget button;
    if (_glass) {
      button = GlassButton.custom(
        onTap: onTap,
        height: 44,
        shape: const LiquidRoundedSuperellipse(borderRadius: 22),
        useOwnLayer: true,
        quality: GlassQuality.standard,
        settings: navGlass(dark),
        glowColor: AppColors.accent,
        stretch: 0.15,
        child: content,
      );
    } else {
      button = FrostedSurface(
        borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        dark: dark,
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(AppTheme.radiusPill),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(height: 44, child: content),
          ),
        ),
      );
    }
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Tooltip(message: '$label (M)', child: button),
    );
  }
}
