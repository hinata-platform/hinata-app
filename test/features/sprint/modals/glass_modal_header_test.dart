import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/features/sprint/modals/glass_modal.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

void main() {
  testWidgets('a long title wraps to a second line instead of being cut', (
    tester,
  ) async {
    const title = 'Which days do you need?';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              child: GlassModalHeader(
                icon: LucideIcons.calendar,
                title: title,
                subtitle: 'Start and end',
              ),
            ),
          ),
        ),
      ),
    );

    final paragraph = tester.renderObject<RenderParagraph>(find.text(title));
    expect(paragraph.didExceedMaxLines, isFalse);
  });

  testWidgets('one word too long for the room shrinks, never splits', (
    tester,
  ) async {
    // "Wiederherstellungscodes" was broken as "…code" and "s" on a phone. The
    // test font draws every letter a full em wide, so the room here is wider
    // than a phone's to land in the same place: too wide at the heading size,
    // wide enough above the body size.
    const title = 'Wiederherstellungscodes';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 550,
              child: GlassModalHeader(
                icon: LucideIcons.keyRound,
                title: title,
                subtitle: 'Ten new codes',
              ),
            ),
          ),
        ),
      ),
    );

    final paragraph = tester.renderObject<RenderParagraph>(find.text(title));
    final lines = paragraph
        .getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: title.length),
        )
        .map((box) => box.top)
        .toSet();
    expect(lines, hasLength(1));
  });
}
