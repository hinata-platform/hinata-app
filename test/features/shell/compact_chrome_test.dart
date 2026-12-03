/// The compact shell's two pieces of package chrome, and the defaults of the
/// iOS 27 style they must not pick up.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/theme/app_colors.dart';
import 'package:hinata/features/shell/app_shell.dart';
import 'package:hinata/features/shell/shell_nav.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

void main() {
  Widget host(Widget child, {Brightness brightness = Brightness.light}) =>
      MaterialApp(
        theme: ThemeData(brightness: brightness),
        home: Scaffold(
          body: Align(alignment: Alignment.topCenter, child: child),
        ),
      );

  testWidgets('the title row keeps the shell\'s blur, not a second one', (
    tester,
  ) async {
    // Under the iOS 27 style the app bar fades in a blurred surface of its
    // own once content scrolls under it; the shell already blurs that band.
    await tester.pumpWidget(host(const CompactBarRow(title: Text('Issues'))));
    await tester.pumpAndSettle();

    final bar = tester.widget<GlassAppBar>(find.byType(GlassAppBar));
    expect(bar.surfaceStyle, GlassAppBarSurfaceStyle.transparent);
    expect(bar.backgroundColor, Colors.transparent);
  });

  for (final brightness in Brightness.values) {
    testWidgets('the selected tab\'s label wears the icon\'s ink '
        '(${brightness.name})', (tester) async {
      final dark = brightness == Brightness.dark;
      AppColors.brightness = brightness;
      addTearDown(() => AppColors.brightness = Brightness.light);
      await tester.pumpWidget(
        host(
          CompactNavPill(selectedIndex: 0, onTabSelected: (_) {}),
          brightness: brightness,
        ),
      );
      await tester.pumpAndSettle();

      final ink = dark ? AppColors.accent : AppColors.accentStrong;
      final bar = tester.widget<GlassTabBar>(find.byType(GlassTabBar));
      expect(bar.selectedIconColor, ink);
      expect(bar.selectedLabelColor, ink);
      // Designed at 24; iOS 27's 27.5 is not what the pill was laid out for.
      expect(bar.iconSize, 24);
      expect(bar.barHeight, 64);

      // And on screen: the label is in the accent, not the Cupertino primary
      // colour the iOS 27 style falls back to.
      final labels = find
          .text(bottomTabs.first.labelKey)
          .evaluate()
          .map((e) => e.widget as Text)
          .toList();
      expect(labels, isNotEmpty);
      final colors = labels.map((t) => t.style?.color).toSet();
      expect(colors, contains(ink));
    });
  }
}
