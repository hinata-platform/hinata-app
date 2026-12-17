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

/// One item of a dense list or a board column, on the frosted face of a
/// [FrostedTile]: an issue in the issue list, a card on a board.
///
/// Built for many at once. No backdrop blur and a tight shadow instead of the
/// tile's 40 pt one, so a column of thirty cards costs thirty cached pictures
/// and no blur pass; the [RepaintBoundary] keeps a card still while its list
/// scrolls. Glass stays with the controls above the content.
///
/// [glow] lays a soft light of a colour over the top-start corner, fading out
/// before the middle of the card: the item's status, said a second time and
/// never alone. It is left out under increased contrast. [selected] washes the
/// face in the accent for an item that is ticked in a selection.
///
/// [corner] sits in the top-end corner over the content, outside the padding,
/// for a 44 pt options button that must not push the first row down; leave
/// room for it at the end of that row. [onSecondaryTapUp] opens the same
/// options at the pointer on a right click.
class FrostedItem extends StatelessWidget {
  const FrostedItem({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTapUp,
    this.padding = const EdgeInsets.all(12),
    this.glow,
    this.selected = false,
    this.corner,
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final GestureTapUpCallback? onSecondaryTapUp;
  final EdgeInsetsGeometry padding;
  final Color? glow;
  final bool selected;
  final Widget? corner;
  final String? semanticLabel;

  static const double radius = 18;

  /// The glow's alpha at its brightest point. On a board column's recessed
  /// ground the secondary text under it keeps 4.5:1 and the glyphs 3:1, in
  /// either mode and every status colour (measured on the renders).
  static double glowAlpha(bool dark) => dark ? .22 : .2;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final shape = BorderRadius.circular(radius);
    final glow = MediaQuery.highContrastOf(context) ? null : this.glow;
    Widget content = Padding(padding: padding, child: child);
    if (corner != null) {
      content = Stack(
        children: [
          content,
          PositionedDirectional(top: 0, end: 0, child: corner!),
        ],
      );
    }
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: shape,
          boxShadow: [
            BoxShadow(
              color: AppColors.glassShade.withValues(alpha: dark ? .4 : .14),
              blurRadius: 16,
              spreadRadius: -8,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected
                ? Color.alphaBlend(
                    AppColors.accent.withValues(alpha: dark ? .16 : .18),
                    Colors.white.withValues(alpha: dark ? .09 : .62),
                  )
                : Colors.white.withValues(alpha: dark ? .08 : .62),
            borderRadius: shape,
            border: Border.all(
              color: Colors.white.withValues(alpha: dark ? .11 : .7),
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            borderRadius: shape,
            clipBehavior: Clip.antiAlias,
            child: Ink(
              decoration: glow == null
                  ? null
                  // From the top-start corner down and across, gone at about
                  // 45 % of the way: light falling in, not a band at the edge.
                  : BoxDecoration(
                      gradient: LinearGradient(
                        begin: AlignmentDirectional.topStart,
                        end: AlignmentDirectional.bottomCenter,
                        colors: [
                          for (final share in const [1.0, .45, 0.0])
                            glow.withValues(alpha: glowAlpha(dark) * share),
                        ],
                        stops: const [0, .2, .45],
                      ),
                    ),
              child: Semantics(
                button: onTap != null,
                label: semanticLabel,
                child: InkWell(
                  onTap: onTap,
                  onLongPress: onLongPress,
                  onSecondaryTapUp: onSecondaryTapUp,
                  borderRadius: shape,
                  highlightColor: Colors.white.withValues(
                    alpha: dark ? .05 : .3,
                  ),
                  child: content,
                ),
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
