// The Apple and Google buttons of HP-25, light beside dark, at 320 points and
// text scale 1.0 and 2.0, in German and in Arabic (right to left). Rendered in
// the test font on purpose: the buttons use the platform's system font, which
// a golden cannot pin down, so these guard size, colour, logo, order and
// direction, not the glyphs.

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/i18n/i18n.dart';
import 'package:hinata/core/theme/app_colors.dart';
import 'package:hinata/core/theme/app_theme.dart';
import 'package:hinata/features/auth/social/social_buttons.dart';
import 'package:i18next/i18next.dart';
import 'package:material_ui/material_ui.dart';

import '../features/shifts/shift_fakes.dart' show FileI18nSource;
import 'golden_platform.dart';

void main() {
  for (final locale in const ['de', 'ar']) {
    for (final scale in const [1.0, 2.0]) {
      final name = 'social_buttons_${locale}_x${scale.toInt()}';
      testWidgets(name, (tester) async {
        tester.view.physicalSize = const Size(640, 2400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: Locale(locale),
            supportedLocales: I18n.supportedLocales,
            localizationsDelegates: [
              I18NextLocalizationDelegate(
                locales: I18n.supportedLocales,
                dataSource: FileI18nSource(),
                options: const I18NextOptions(
                  fallbackNamespaces: ['common'],
                  escapeValue: false,
                ),
              ),
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(scale),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: const Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: ValueKey('social'),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [_Panel(dark: false), _Panel(dark: true)],
                ),
              ),
            ),
          ),
        );
        // The "G" is an image: decode it before the frame is recorded, or
        // the first golden of a run catches the button without its logo.
        await tester.runAsync(
          () => precacheImage(
            const AssetImage(googleLogoAsset),
            tester.element(find.byKey(const ValueKey('social'))),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
        await expectLater(
          find.byKey(const ValueKey('social')),
          matchesGoldenFile('goldens/$name.png'),
        );
      }, skip: skipGoldensOffMac);
    }
  }
}

/// Every title both buttons carry, on one theme's canvas, 320 points wide.
class _Panel extends StatelessWidget {
  const _Panel({required this.dark});

  final bool dark;

  @override
  Widget build(BuildContext context) {
    AppColors.brightness = dark ? Brightness.dark : Brightness.light;
    final theme = dark ? AppTheme.dark() : AppTheme.light();
    AppColors.brightness = Brightness.light;
    return Theme(
      data: theme,
      child: Container(
        width: 320,
        color: theme.scaffoldBackgroundColor,
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final title in SocialButtonTitle.values)
              for (final provider in const ['apple', 'google'])
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: SocialSignInButton(
                    provider: provider,
                    title: title,
                    onPressed: () {},
                  ),
                ),
            const SocialSignInButton(
              provider: 'google',
              title: SocialButtonTitle.signIn,
              onPressed: null,
            ),
          ],
        ),
      ),
    );
  }
}
