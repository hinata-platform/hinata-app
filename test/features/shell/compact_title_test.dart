import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/features/shell/app_shell.dart';
import 'package:material_ui/material_ui.dart';

/// Where the compact app bar writes its title: always on the leading edge,
/// right after the logo or the back button, whatever else the bar carries.
void main() {
  const leading = Key('leading');

  Future<void> pump(
    WidgetTester tester, {
    TextDirection direction = TextDirection.ltr,
    String title = 'Home',
    int actions = 1,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: direction,
          child: Align(
            alignment: Alignment.topCenter,
            child: CompactBarRow(
              leading: const SizedBox(key: leading, width: 34, height: 24),
              title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
              actions: [
                for (var i = 0; i < actions; i++)
                  const SizedBox(width: 42, height: 42),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final actions in [0, 1, 3]) {
    testWidgets('starts right after the leading control ($actions actions)', (
      tester,
    ) async {
      await pump(tester, actions: actions);
      final gap =
          tester.getRect(find.text('Home')).left -
          tester.getRect(find.byKey(leading)).right;
      expect(gap, inInclusiveRange(0, 16));
    });
  }

  testWidgets('reads from the right in Arabic', (tester) async {
    await pump(tester, direction: TextDirection.rtl);
    final gap =
        tester.getRect(find.byKey(leading)).left -
        tester.getRect(find.text('Home')).right;
    expect(gap, inInclusiveRange(0, 16));
  });

  testWidgets('a long title ends before the actions', (tester) async {
    const long = 'Benachrichtigungen und Einstellungen der Organisation';
    await pump(tester, title: long, actions: 2);
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.text(long)).right, lessThan(390 - 84));
  });
}
