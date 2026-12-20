import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/features/issues/comments/composer_dock_blur.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// The docked composer blurs the feed from the screen edge up to the middle of
/// the glass, however tall the glass is.
void main() {
  const padding = EdgeInsets.fromLTRB(20, 26, 20, 34);

  for (final glass in [56.0, 240.0]) {
    testWidgets('the blur ends in the middle of a $glass px composer', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const composer = Key('composer');

      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.bottomCenter,
            child: Stack(
              children: [
                const Positioned.fill(
                  child: ComposerDockBlur(padding: padding, dark: false),
                ),
                Padding(
                  padding: padding,
                  child: SizedBox(
                    key: composer,
                    height: glass,
                    width: double.infinity,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      final blur = tester.getRect(find.byType(ProgressiveBlur));
      final box = tester.getRect(find.byKey(composer));
      expect(blur.bottom, 844);
      expect(blur.top, box.center.dy);
      expect(blur.width, 390);
      expect(
        tester.widget<ProgressiveBlur>(find.byType(ProgressiveBlur)).direction,
        ProgressiveBlurDirection.bottomToTop,
      );
    });
  }
}
