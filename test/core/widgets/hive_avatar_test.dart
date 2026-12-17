/// A person's initials stay whole in their circle at any text size: the circle
/// is a fixed graphic, and at twice the text size "RA" was once cut to "R".
library;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/widgets/hive_widgets.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pump(WidgetTester tester, double size, double textScale) =>
      tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: Center(
              child: HiveAvatar(name: 'Rebar Ahmad', size: size),
            ),
          ),
        ),
      );

  for (final size in const [24.0, 40.0]) {
    for (final scale in const [1.0, 2.0]) {
      testWidgets('"RA" fits a $size pt circle at ${scale}x text', (
        tester,
      ) async {
        await pump(tester, size, scale);

        expect(tester.takeException(), isNull);
        final initials = find.text('RA');
        expect(initials, findsOneWidget);
        final circle = tester.getRect(find.byType(HiveAvatar));
        final text = tester.getRect(initials);
        expect(circle.size, Size(size, size));
        // Both letters, inside the circle's box.
        expect(text.left, greaterThanOrEqualTo(circle.left));
        expect(text.right, lessThanOrEqualTo(circle.right));
        expect(text.top, greaterThanOrEqualTo(circle.top));
        expect(text.bottom, lessThanOrEqualTo(circle.bottom));
        // Laid out on one line with room for both letters, not clipped.
        final paragraph = tester.renderObject<RenderParagraph>(initials);
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(
          paragraph.size.width,
          greaterThanOrEqualTo(
            paragraph.getMaxIntrinsicWidth(double.infinity) - .01,
          ),
        );
      });
    }
  }
}
