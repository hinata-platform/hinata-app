import 'package:material_ui/material_ui.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart'
    show AppleLogoPainter;

import '../../../core/i18n/i18n.dart';
import '../../../core/theme/app_type.dart';
import '../../../core/widgets/hive_loader.dart';

/// Which title a button carries: Apple and Google each name the same three.
enum SocialButtonTitle { signIn, continueWith, signUp }

/// The Google "G" from Google's sign-in branding kit, unmodified: rendered
/// from the kit's own SVG without the button behind it, at 1x to 4x. The
/// kit draws the mark with a conic gradient and blur filters, which
/// flutter_svg cannot paint, so the app carries the rendered pixels.
const googleLogoAsset = 'assets/branding/google/g.png';

/// Google's button colours from its sign-in branding guidelines.
abstract final class _GoogleColors {
  static const lightFill = Color(0xFFFFFFFF);
  static const lightStroke = Color(0xFF747775);
  static const lightText = Color(0xFF1F1F1F);
  static const darkFill = Color(0xFF131314);
  static const darkStroke = Color(0xFF8E918F);
  static const darkText = Color(0xFFE3E3E3);
}

/// "Sign in with Apple" or Google's button (HP-25): solid, in the providers'
/// own colours, never glass. The shape and the minimum size follow the app's
/// other sign-in buttons; the height grows with the text size instead of
/// clipping it.
class SocialSignInButton extends StatelessWidget {
  const SocialSignInButton({
    super.key,
    required this.provider,
    required this.title,
    required this.onPressed,
    this.busy = false,
  });

  /// `apple` or `google`.
  final String provider;
  final SocialButtonTitle title;

  /// Null disables the button, for instance while another sign-in runs.
  final VoidCallback? onPressed;

  /// This provider's sign-in is under way.
  final bool busy;

  String get _titleKey => switch (title) {
    SocialButtonTitle.signIn => 'auth.social.$provider.signIn',
    SocialButtonTitle.continueWith => 'auth.social.$provider.continue',
    SocialButtonTitle.signUp => 'auth.social.$provider.signUp',
  };

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final apple = provider == 'apple';
    // Apple: black on light, white on dark. Google: its light and dark theme.
    final fill = apple
        ? (dark ? Colors.white : Colors.black)
        : (dark ? _GoogleColors.darkFill : _GoogleColors.lightFill);
    final ink = apple
        ? (dark ? Colors.black : Colors.white)
        : (dark ? _GoogleColors.darkText : _GoogleColors.lightText);
    final stroke = apple
        ? null
        : (dark ? _GoogleColors.darkStroke : _GoogleColors.lightStroke);
    final label = context.t(_titleKey);
    // Apple asks for the system font, Google for its own medium weight; the
    // system font in medium weight serves both where no brand font is bundled.
    final textStyle = TextStyle(
      fontFamily: 'CupertinoSystemText',
      fontSize: AppType.title,
      fontWeight: apple ? FontWeight.w600 : FontWeight.w500,
      color: ink,
      height: 1.25,
    );
    final logoSize = apple ? 18.0 : 20.0;
    final Widget logo = busy
        ? SizedBox(
            width: logoSize,
            height: logoSize,
            child: HiveLoader(size: logoSize, strokeWidth: 2, color: ink),
          )
        : apple
        ? SizedBox(
            width: logoSize * 25 / 31,
            height: logoSize,
            child: CustomPaint(painter: AppleLogoPainter(color: ink)),
          )
        : Image.asset(
            googleLogoAsset,
            width: logoSize,
            height: logoSize,
            filterQuality: FilterQuality.medium,
            excludeFromSemantics: true,
          );
    // The button's own semantics carry the title; the logo says nothing.
    return FilledButton(
      onPressed: onPressed,
      // Flat brand colour: none of the app's gloss, rim of light or shadow,
      // which neither Apple's nor Google's guidelines allow. A capsule on one
      // line; a rounded rectangle, not an egg, once large text wraps.
      style: FilledButton.styleFrom(
        backgroundColor: fill,
        foregroundColor: ink,
        disabledBackgroundColor: fill.withValues(alpha: 0.6),
        disabledForegroundColor: ink.withValues(alpha: 0.7),
        minimumSize: const Size(44, 52),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        side: stroke == null ? BorderSide.none : BorderSide(color: stroke),
        elevation: 0,
        shadowColor: Colors.transparent,
        backgroundBuilder: (context, states, child) => child!,
      ),
      child: _DisabledFade(
        // The title and logo carry their own colour, so the button's disabled
        // foreground never reaches them; a sign-in under way keeps its
        // spinner at full strength.
        faded: onPressed == null && !busy,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // The logo is not mirrored in right-to-left layouts: it is a mark.
            ExcludeSemantics(
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: logo,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(label, style: textStyle, textAlign: TextAlign.center),
            ),
          ],
        ),
      ),
    );
  }
}

class _DisabledFade extends StatelessWidget {
  const _DisabledFade({required this.faded, required this.child});

  final bool faded;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      faded ? Opacity(opacity: 0.5, child: child) : child;
}
