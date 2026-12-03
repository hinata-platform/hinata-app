import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'app_colors.dart';
import 'tint_palette.dart';

// Glass presets for the app's floating chrome.
//
// They live in core rather than beside their first user because more than one
// surface has to refract identically to read as the same material — the mobile
// nav is two separate floating elements (the tab pill and the detached search
// button) and the page headers add a third.
//
// Since HIN-130 the material is iOS 27's `glassEffect(.regular)`, as
// liquid_glass_widgets 1.8.0 measured it against SwiftUI: a frost cloud the
// content still shows through, a half-point rim shade and a rim light instead
// of the older white specular stroke, and a paraxial lens that folds the rim
// band evenly. The neutral chrome takes Apple's presets without their frost; every
// tinted surface (the honey of a primary action, the near-solid composer and
// menus) keeps its own colour but shares the rim and the lens through
// [ios27Glass], so the app reads as one material in both themes.
//
// Since liquid_glass_widgets 1.17.1 the standard tier's lightweight shader
// draws the rim shade and the rim light too, and since 1.23 the CoreAnimation
// face optics, so the neutral chrome and the honey wear one recipe on both
// tiers. Only the frost stays premium-only; panels that rely on it for
// legibility keep a recipe of their own on standard (see
// `liquidGlassPanelSettings`).

/// Neutral chrome, dark: Apple's iOS 27 regular glass in the dark appearance,
/// without its frost (see [_withoutFrost]).
final kNavGlassDark = _withoutFrost(LiquidGlassSettings.ios27Dark);

/// Neutral chrome, light: Apple's iOS 27 regular glass in the light appearance,
/// without its frost (see [_withoutFrost]).
final kNavGlassLight = _withoutFrost(LiquidGlassSettings.ios27Light);

const _chromeBlur = 3.0;

/// No tint at all: the chrome is clear glass in both themes.
const _clearGlass = Color(0x00FFFFFF);

/// [preset] without the frost pass and without its white tint, for the chrome
/// that sits over scrolling content: clear glass, no milky veil.
///
/// Measured on the iPhone simulator with real frames (hin-130-review/perf): the
/// frost is a blur pass of its own on every surface, and the bar, its round
/// buttons, the docked toolbar and the tab pill each paid it on every scrolled
/// frame. Scrolling the issues list went from 5.2 to 9.2 ms at the 90th
/// percentile, past a 120 Hz display's 8.3 ms. Without the frost, and with the
/// chrome's own blur of 3 in its place, it is at 5.7 ms, and the rim shade, rim
/// light and lens that make the glass read as
/// iOS 27 stay. Menus, popovers and sheets keep their frost: they open over
/// still content, where the pass is paid once, not per frame.
///
/// The preset's tint (53 % white in light, 12 % in dark) is dropped too: over
/// the warm paper it read as a milky film on every bar and button. What is
/// behind the chrome now shows through in its own colours, and the rim shade,
/// rim light and lens alone draw the edge.
///
/// Since HIN-150 a person's tint can colour this chrome ([navGlass] sets the
/// palette's `chromeTint` as the glass colour). That is the shader's colour
/// uniform, not a pass of its own, so the frost stays off and the cost stays
/// where it was measured.
LiquidGlassSettings _withoutFrost(LiquidGlassSettings preset) =>
    LiquidGlassSettings(
      glassColor: _clearGlass,
      saturation: preset.saturation,
      // The blur the chrome always had. The preset's own 0.6 counts on the
      // frost to diffuse what is behind; without it, a list row's text stood
      // sharp behind the tab labels, text on text.
      blur: _chromeBlur,
      thickness: preset.thickness,
      refractiveIndex: preset.refractiveIndex,
      lensModel: preset.lensModel,
      lightAngle: preset.lightAngle,
      lightIntensity: 0,
      fresnelStrength: 0,
      chromaticAberration: 0,
      edgeAbsorption: preset.edgeAbsorption,
      rimShade: preset.rimShade,
      rimShadeEnds: preset.rimShadeEnds,
      rimLight: preset.rimLight,
      // The CoreAnimation face optics and the compact-control lens cap of
      // the iOS 27 presets (liquid_glass_widgets 1.23). On clear glass the
      // face transform has nothing to map and stays off; a person's tint
      // ([navGlass]) is coloured glass and gets the iOS 27 face with it.
      sizeAdaptive: preset.sizeAdaptive,
    );

/// iOS 27 glass in the app's own [glassColor].
///
/// The optics — thickness, lens, rim shade and rim light, the light from above
/// in light mode and from below in dark — are those of [kNavGlassLight] and
/// [kNavGlassDark], so a tinted surface sits next to the neutral chrome as the
/// same material. What a surface changes is its colour, how much of the colour
/// behind it survives ([saturation]), and whether it frosts at all: a surface
/// that is nearly opaque anyway gains nothing from a frost pass but its cost,
/// and the honey of a primary action would only be washed out by one.
LiquidGlassSettings ios27Glass({
  required bool dark,
  required Color glassColor,
  double saturation = 1,
  bool frost = false,
  double shadowElevation = 1,
  bool sizeAdaptive = true,
}) {
  // The full presets, frost terms included: a panel that frosts wants Apple's.
  final base = dark
      ? LiquidGlassSettings.ios27Dark
      : LiquidGlassSettings.ios27Light;
  return LiquidGlassSettings(
    glassColor: glassColor,
    saturation: saturation,
    blur: base.blur,
    blurWeight: frost ? base.blurWeight : 1,
    frost: frost ? base.frost : 0,
    frostOpacity: base.frostOpacity,
    frostClamp: base.frostClamp,
    frostWeight: base.frostWeight,
    thickness: base.thickness,
    refractiveIndex: base.refractiveIndex,
    lensModel: base.lensModel,
    lightAngle: base.lightAngle,
    lightIntensity: 0,
    fresnelStrength: 0,
    chromaticAberration: 0,
    edgeAbsorption: base.edgeAbsorption,
    rimShade: base.rimShade,
    rimShadeEnds: base.rimShadeEnds,
    rimLight: base.rimLight,
    // The package's own shadow; a surface that paints its own clipped shadow
    // passes 0.
    shadowElevation: shadowElevation,
    sizeAdaptive: sizeAdaptive && base.sizeAdaptive,
  );
}

/// The frost that sits *on top of* the accent ground of a primary action.
///
/// It shares the chrome's optics but not its colour handling, and the reason
/// is the whole point of this preset. Neutral chrome frosts what it refracts
/// and lays a white cloud over it, which is right for a surface whose job is to
/// disappear. Over the accent it is exactly wrong: the colour *is* the design,
/// and a white wash leaves the beige button that shipped in 10.3.2. So:
/// saturation left at 1, no frost, and the veil in the accent rather than
/// white — a white one dilutes the ground instead of sitting in it.
///
/// **The veil is much heavier over a dark page, and that is not a taste call.**
/// Measured on the running app: the button is only ~64% opaque, so a third of
/// whatever is behind it comes through. Over the light canvas that is free
/// brightness; over the dark one it drags the honey down to 0.72 value where
/// light reads 0.82, which is the "washed out" everyone sees and nobody can
/// name. Brightening the ground cannot fix it — the arithmetic asks for a red
/// channel of 295. What fixes it is making the third that comes through *the
/// accent too*, which is this alpha. It lands at RGB(208,154,51) against
/// light's (209,156,54) in the standard brand. The veil itself comes from the
/// active palette ([AppColors.accentVeil]), so a tint carries it along.
///
/// One recipe on both tiers: since 1.17.1 the standard shader draws the rim
/// light that took over from the white specular stroke, the stroke that
/// bloomed into a grey reif over a dark page and needed a recipe of its own
/// there.
LiquidGlassSettings accentFrost(bool dark) => ios27Glass(
  dark: dark,
  // Saturation stays at 1 and there is no frost: over the accent the colour
  // *is* the design, and a white frost cloud would dilute it just as the old
  // white veil did.
  glassColor: AppColors.accentVeil(dark),
  // No face optics: the face transform maps the luminance of what is behind
  // the glass, and behind it is the honey ground. In dark it would cap that
  // ground at 60 % luma, the washed-out honey the veil exists to prevent.
  sizeAdaptive: false,
);

/// Near-solid glass for surfaces that float over *scrolling text*: the comment
/// composer and the comment thread's reaction and message menus.
///
/// The neutral chrome is clear, which works over a still canvas; over a feed
/// of comments the text behind would run through the text in front. So these
/// keep the chrome's optics through [ios27Glass] but a tint that hides almost
/// everything behind it: dark slate at 85 % in dark, white at 95 % in light.
/// No frost: a surface that opaque gains nothing from the pass but its cost.
LiquidGlassSettings solidGlass(bool dark) =>
    dark ? _solidGlassDark : _solidGlassLight;

// Built once, so the renderer's `identical` short cut holds across frames.
final _solidGlassDark = ios27Glass(
  dark: true,
  glassColor: const Color(0xD91A1A22),
  saturation: 0.7,
);
final _solidGlassLight = ios27Glass(
  dark: false,
  glassColor: const Color(0xF2FFFFFF),
  saturation: 0.7,
);

/// The neutral chrome for [dark], on either quality tier.
///
/// Since HIN-150 the chrome carries the person's tint: the palette's
/// [AppColors.chromeTint], transparent in the standard brand and at level 0,
/// where the constants come back untouched. The tint is the shader's colour
/// uniform, not a pass of its own; the frost stays off (see [_withoutFrost]).
LiquidGlassSettings navGlass(bool dark) {
  final base = dark ? kNavGlassDark : kNavGlassLight;
  final tint = AppColors.chromeTint(dark);
  if (tint.a == 0) return base;
  // Two variants per palette, built once: a fresh copy per build would
  // defeat the renderer's `identical` short cut on every frame.
  if (!identical(_tintedChromeFor, AppColors.palette)) {
    _tintedChromeFor = AppColors.palette;
    _tintedChrome.clear();
  }
  return _tintedChrome.putIfAbsent(dark, () => base.copyWith(glassColor: tint));
}

TintPalette? _tintedChromeFor;
final _tintedChrome = <bool, LiquidGlassSettings>{};

/// A round Liquid Glass button, the shape the app's floating chrome is made of.
///
/// The shape is a superellipse with `radius = size / 2` — a perfect circle — and
/// deliberately not the package's `LiquidOval`. An oval glass surface is clipped
/// with `ClipPath`, which the engine cannot forward to the descendant
/// `BackdropFilter`, so the blur stays a rectangle behind the circle and its
/// vertical edges leak as faint seams beside the button. `ClipRRect`, which the
/// superellipse uses, forwards the clip and kills the halo.
///
/// Pinned to [GlassQuality.standard]: the lightweight shader renders correctly
/// over a scrolling page and on rotation, where the premium pipeline does not.
class GlassCircleButton extends StatelessWidget {
  const GlassCircleButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 46,
    this.iconSize = 20,
    this.accent = false,
    this.tooltip,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final double size;
  final double iconSize;

  /// Accent tint, for a primary action. Neutral chrome otherwise.
  final bool accent;

  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final dark = AppColors.brightness == Brightness.dark;
    Widget button = GlassButton(
      icon: Icon(icon, size: iconSize),
      // The tooltip names it for a pointer; a screen reader needs the label.
      label: tooltip ?? '',
      onTap: onTap ?? () {},
      enabled: onTap != null,
      width: size,
      height: size,
      iconSize: iconSize,
      shape: LiquidRoundedSuperellipse(borderRadius: size / 2),
      useOwnLayer: true,
      quality: GlassQuality.standard,
      settings: accent ? accentFrost(dark) : navGlass(dark),
      iconColor: accent
          ? AppColors.onAccent
          : (dark ? AppColors.inkDark : AppColors.inkLight),
      glowColor: AppColors.accent,
      // Keep the tactile press-scale but damp the liquid drag-follow so an
      // isolated button doesn't over-stretch on tap.
      stretch: 0.15,
      // A pressed GlassButton lifts its surface with a white light. On neutral
      // chrome that is the iOS 26 lift and it is right. On the accent it is a
      // bleach: the honey turns beige for as long as the finger is down,
      // which is what shipped in 10.3.2. A light in the accent's own lighter
      // tone lifts the honey without taking its colour, at the package's own
      // strength in both themes.
      pressLightColor: accent ? AppColors.accentLine : null,
    );
    if (accent) {
      button = Stack(
        alignment: Alignment.center,
        children: [
          // The ground the glass refracts. IgnorePointer so the glass keeps the
          // whole gesture — the ground is paint, not a target.
          IgnorePointer(
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: AppColors.accentGround(dark),
                boxShadow: [
                  BoxShadow(
                    // An accent halo around an accent disc reads as a soft edge,
                    // and over a dark page it is the only thing near it with
                    // any light in it — so it spreads and the button loses its
                    // outline. Over a light page the same glow is invisible.
                    // Hence: barely there in dark, unchanged in light.
                    color: AppColors.accent.withValues(
                      alpha: dark ? 0.16 : 0.45,
                    ),
                    blurRadius: dark ? 9 : 14,
                    spreadRadius: -5,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
            ),
          ),
          button,
        ],
      );
    }
    final label = tooltip;
    return label == null ? button : Tooltip(message: label, child: button);
  }
}

/// The iOS 27 material for every glass widget that does not bring its own
/// settings — the tab bar, switches, sliders, sheets. Handed to
/// `LiquidGlassWidgets.wrap` once, at the top of the app.
///
/// Premium is the default tier with it, because only premium renders the
/// material; a widget that asks for less keeps asking, and the adaptive
/// ceiling (`kGlassCeiling`) still steps a device down that cannot keep up.
GlassThemeData ios27GlassTheme() => GlassThemeData(
  // The package's default since 1.17, set here so a change of default cannot
  // move the app: the style decides the tab bar's metrics and tint, the app
  // bar's scroll-under surface, and the shape of dialogs and sheets.
  style: GlassStyle.ios27,
  light: GlassThemeVariant(
    settings: _themeSettings(kNavGlassLight),
    quality: GlassQuality.premium,
  ),
  dark: GlassThemeVariant(
    settings: _themeSettings(kNavGlassDark),
    quality: GlassQuality.premium,
  ),
);

GlassThemeSettings _themeSettings(LiquidGlassSettings s) => GlassThemeSettings(
  glassColor: s.glassColor,
  thickness: s.thickness,
  blur: s.blur,
  blurWeight: s.blurWeight,
  frost: s.frost,
  frostOpacity: s.frostOpacity,
  frostClamp: s.frostClamp,
  frostWeight: s.frostWeight,
  chromaticAberration: s.chromaticAberration,
  lightAngle: s.lightAngle,
  lightIntensity: s.lightIntensity,
  fresnelStrength: s.fresnelStrength,
  refractiveIndex: s.refractiveIndex,
  saturation: s.saturation,
  edgeAbsorption: s.edgeAbsorption,
  rimShade: s.rimShade,
  rimShadeEnds: s.rimShadeEnds,
  rimLight: s.rimLight,
  lensModel: s.lensModel,
  sizeAdaptive: s.sizeAdaptive,
);

/// How a glass menu or popover opens: with the package's morph, or at once
/// under Reduce Motion. The package's accessibility data reads both Flutter's
/// "disable animations" and iOS's Reduce Motion.
MorphSpeed glassMorphSpeed(BuildContext context) =>
    GlassAccessibilityData.of(context).reduceMotion
    ? MorphSpeed.instant
    : MorphSpeed.normal;
