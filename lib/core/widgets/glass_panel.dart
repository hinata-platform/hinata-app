import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show
        GlassContainer,
        GlassQuality,
        LiquidGlassSettings,
        LiquidRoundedSuperellipse;

import '../../features/search/search_tokens.dart';
import '../theme/glass_chrome.dart' show ios27Glass;

/// Shared liquid-glass plumbing for the app's glass panels / overlays.
///
/// The iOS-26 liquid-glass effect comes from **refraction + blur + specular**,
/// NOT from an opaque tint fill — the package's own default `glassColor` is
/// fully transparent. Passing a heavy fill (e.g. a 0.62-alpha tint) buries the
/// lens and the surface reads as a flat card. So always feed a *light*
/// [glassFill] and pair this with `quality: kPanelGlassQuality` on the
/// `GlassContainer`.

/// The tier every glass panel renders at: standard.
///
/// Measured in a profile build on an iPhone Air at 120 Hz (8.33 ms a frame):
/// the "More" sheet with the frosted iOS 27 recipe on premium missed the
/// budget on 149 of 446 frames while it slid in and out, 15.1 ms raster at
/// the 90th percentile, because the frost blurs the whole panel again on every
/// frame it moves or its content scrolls. On standard it missed 6 of 507, at
/// 4.4 ms. The notification popover had already been pinned to standard for
/// the same reason. Neutral chrome stays premium: it does not frost.
const kPanelGlassQuality = GlassQuality.standard;

/// The app's liquid-glass settings for panels/overlays in the panel's own
/// [glassFill]: the recipe tuned for the standard tier ([kPanelGlassQuality]),
/// or, with [standard] false, the iOS 27 material (see [ios27Glass]) frosted
/// the way iOS menus and popovers are. The fill decides legibility either way.
LiquidGlassSettings liquidGlassPanelSettings({
  required Color glassFill,
  required bool dark,
  bool standard = kPanelGlassQuality == GlassQuality.standard,
}) => standard
    ? LiquidGlassSettings(
        // The recipe the standard tier was tuned with. It draws the iOS 27
        // rim since liquid_glass_widgets 1.17.1, but not the frost, and the
        // preset's blur of 0.6 counts on the frost: a panel carries text, and
        // without a real blur the rows behind it would read through its own.
        glassColor: glassFill,
        blur: 6,
        thickness: 22,
        refractiveIndex: 1.2,
        chromaticAberration: 0.04,
        saturation: 1.6,
        lightIntensity: 0.7,
        glowIntensity: 0.6,
        whitenStrength: 0.04,
        whitenGated: false,
        shadowElevation: 0, // the panel paints its own clipped drop shadow
      )
    : ios27Glass(
        dark: dark,
        glassColor: glassFill,
        saturation: 1.6,
        frost: true,
        // The panel paints its own clipped drop shadow.
        shadowElevation: 0,
      );

/// A floating liquid-glass surface: the lens, its clipped drop shadow and the
/// specular rim, in the app's standard recipe.
///
/// This is the material for controls that hover *above* page content — the
/// bulk-selection bar, the timeline's zoom switcher — as opposed to
/// [GlassPanelShadow] + a hand-rolled container per site. Colours come from
/// [SearchTokens], so it reads correctly in both themes.
///
/// [child] is wrapped in a transparent [Material] so inks, tooltips and
/// [InkWell] ripples inside it work without painting an opaque box over the
/// lens.
class GlassFloatingSurface extends StatelessWidget {
  const GlassFloatingSurface({
    super.key,
    required this.child,
    this.radius = 26,
  });

  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tokens = SearchTokens.of(dark ? Brightness.dark : Brightness.light);
    return GlassPanelShadow(
      radius: BorderRadius.circular(radius),
      shadows: tokens.panelShadow,
      child: GlassContainer(
        useOwnLayer: true,
        quality: kPanelGlassQuality,
        clipBehavior: Clip.antiAlias,
        shape: LiquidRoundedSuperellipse(borderRadius: radius),
        settings: liquidGlassPanelSettings(
          glassFill: tokens.glassFill,
          dark: dark,
        ),
        child: Stack(
          children: [
            Material(type: MaterialType.transparency, child: child),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: GlassRimPainter(
                    radius: radius,
                    edge: tokens.edge,
                    edgeSoft: tokens.edgeSoft,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The specular highlight running along a glass surface's edge — the rim that
/// separates the lens from whatever it floats over.
class GlassRimPainter extends CustomPainter {
  GlassRimPainter({
    required this.radius,
    required this.edge,
    required this.edgeSoft,
  });

  final double radius;
  final Color edge;
  final Color edgeSoft;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.5),
      Radius.circular(radius),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = ui.Gradient.linear(
        rect.topLeft,
        rect.bottomRight,
        [edge, edgeSoft, Colors.transparent, edgeSoft],
        const [0.0, 0.28, 0.52, 1.0],
      );
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(GlassRimPainter old) =>
      old.radius != radius || old.edge != edge || old.edgeSoft != edgeSoft;
}

/// Drop shadow for a translucent glass panel, painted ONLY *outside* the
/// panel's rounded rect.
///
/// A glass surface backdrop-samples (and is translucent over) whatever sits
/// behind it, so a plain `BoxDecoration` `boxShadow` would bleed its dark blur
/// up through the glass and tint the surface. Clipping the shadow to the region
/// outside the panel mirrors CSS outer `box-shadow`, which is never painted
/// under the element's own box.
class GlassPanelShadow extends StatelessWidget {
  const GlassPanelShadow({
    super.key,
    required this.radius,
    required this.shadows,
    required this.child,
  });

  final BorderRadius radius;
  final List<BoxShadow> shadows;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _GlassPanelShadowPainter(radius: radius, shadows: shadows),
      child: child,
    );
  }
}

class _GlassPanelShadowPainter extends CustomPainter {
  _GlassPanelShadowPainter({required this.radius, required this.shadows});
  final BorderRadius radius;
  final List<BoxShadow> shadows;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = radius.toRRect(Offset.zero & size);
    // even-odd: everything in the big rect EXCEPT the panel area → "outside".
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(
        Rect.fromLTRB(-2000, -2000, size.width + 2000, size.height + 2000),
      )
      ..addRRect(rrect);
    canvas.save();
    canvas.clipPath(outside);
    for (final s in shadows) {
      final shadow = rrect.shift(s.offset).inflate(s.spreadRadius);
      // As in CSS, a spread that shrinks the shape to nothing casts no
      // shadow. Painted anyway, the inverted rect came out as a hard grey
      // sliver under a 42-point switcher, whose height the panel shadow's
      // -30 spread more than swallows.
      if (shadow.width <= 0 || shadow.height <= 0) continue;
      canvas.drawRRect(shadow, s.toPaint());
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlassPanelShadowPainter old) =>
      old.radius != radius || old.shadows != shadows;
}
