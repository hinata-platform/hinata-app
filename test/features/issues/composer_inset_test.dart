import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/features/issues/comments/glass_comment_composer.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The comment text starts 16 inside its pill, not the 28 it once had, which
/// left it floating in empty glass.
void main() {
  for (final width in [390.0, 1280.0]) {
    testWidgets('the comment text starts 16 inside its pill at $width wide', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final controller = TextEditingController();
      final focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: GlassCommentComposer(
                controller: controller,
                focusNode: focus,
                onSubmitText: (_) async => true,
                onAttach: (_) {},
                onSendVoice: (_) async => true,
              ),
            ),
          ),
        ),
      );

      final text = tester.getRect(find.byType(EditableText));
      final pill = tester.getRect(
        find
            .ancestor(
              of: find.byType(EditableText),
              matching: find.byType(GlassContainer),
            )
            .first,
      );

      expect(text.left - pill.left, 16);
      // The microphone sits in the pill; the text runs up to it.
      final mic = tester.getRect(
        find.ancestor(
          of: find.byIcon(LucideIcons.mic),
          matching: find.byType(IconButton),
        ),
      );
      expect(pill.right, mic.right);
      expect(text.right, lessThanOrEqualTo(mic.left));
    });
  }
}
