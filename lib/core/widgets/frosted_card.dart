import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_type.dart';

/// The dashboard's frosted card, for pages beside it (HIN-157): a white wash
/// over the app's ambient background, a white rim and a soft navy shadow.
///
/// No backdrop blur: the ambient background is blurred already, and a blur per
/// card is a gaussian pass per frame a scrolling page cannot cache (see the
/// dashboard's own card). A [RepaintBoundary] keeps a card from repainting
/// while the page scrolls.
class FrostedCard extends StatelessWidget {
  const FrostedCard({
    super.key,
    required this.child,
    this.title,
    this.trailing,
    this.padding = const EdgeInsets.all(21),
    this.gradient,
  });

  final Widget child;

  /// A question or a name over the content, in the card's title style.
  final String? title;

  /// Beside the title: a figure, a range, an action.
  final Widget? trailing;
  final EdgeInsets padding;

  /// Replaces the white wash, for a navy hero card.
  final Gradient? gradient;

  static const double radius = 26;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final onGradient = gradient != null;
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: _frostedShadow(dark, radius),
        child: Container(
          padding: padding,
          decoration: _frostedFace(dark, radius, gradient: gradient),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (title != null || trailing != null) ...[
                Row(
                  children: [
                    if (title != null)
                      Expanded(
                        child: Text(
                          title!,
                          style: TextStyle(
                            fontSize: AppType.title,
                            fontWeight: FontWeight.w700,
                            color: onGradient
                                ? AppColors.inkOnNavy
                                : AppColors.ink,
                          ),
                        ),
                      )
                    else
                      const Spacer(),
                    ?trailing,
                  ],
                ),
                const SizedBox(height: 16),
              ],
              child,
            ],
          ),
        ),
      ),
    );
  }
}

/// A [FrostedCard] that is one button: a board, a space, anything a grid of
/// tiles opens. It fills the tile it is given, so its [child] may use a
/// [Spacer], and the press highlights the frosted face itself.
///
/// [semanticLabel] names the tile for a screen reader when its text alone
/// would not; without it the visible text merges in as the name.
class FrostedTile extends StatelessWidget {
  const FrostedTile({
    super.key,
    required this.child,
    required this.onTap,
    this.padding = const EdgeInsets.all(18),
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback onTap;
  final EdgeInsetsGeometry padding;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final shape = BorderRadius.circular(FrostedCard.radius);
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: _frostedShadow(dark, FrostedCard.radius),
        child: DecoratedBox(
          decoration: _frostedFace(dark, FrostedCard.radius),
          child: Material(
            type: MaterialType.transparency,
            borderRadius: shape,
            clipBehavior: Clip.antiAlias,
            child: Semantics(
              button: true,
              label: semanticLabel,
              child: InkWell(
                onTap: onTap,
                borderRadius: shape,
                highlightColor: Colors.white.withValues(alpha: dark ? .06 : .3),
                child: Padding(padding: padding, child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The soft navy shadow under every frosted surface.
BoxDecoration _frostedShadow(bool dark, double radius) => BoxDecoration(
  borderRadius: BorderRadius.circular(radius),
  boxShadow: [
    BoxShadow(
      color: AppColors.glassShade.withValues(alpha: dark ? .48 : .26),
      blurRadius: 40,
      spreadRadius: -24,
      offset: const Offset(0, 22),
    ),
  ],
);

/// The white wash and white rim of a frosted surface, or [gradient] with a
/// fainter rim for a navy hero.
BoxDecoration _frostedFace(bool dark, double radius, {Gradient? gradient}) =>
    BoxDecoration(
      color: gradient == null
          ? Colors.white.withValues(alpha: dark ? .09 : .55)
          : null,
      gradient: gradient,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: Colors.white.withValues(
          alpha: gradient != null || dark ? .13 : .62,
        ),
      ),
    );
