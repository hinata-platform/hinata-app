import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hinata/core/widgets/sheet_backdrop.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wolt_modal_sheet/wolt_modal_sheet.dart';

/// The page under an open bottom sheet is a picture: what changes on it is not
/// drawn frame by frame, yet shows up within a second, and the page is live
/// again the moment the sheet starts to close.
void main() {
  late _Page page;
  late BuildContext context;

  Future<void> pumpPage(WidgetTester tester) async {
    page = _Page();
    addTearDown(page.dispose);
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [sheetBackdrop],
        home: SheetBackdrop(
          child: Builder(
            builder: (c) {
              context = c;
              return CustomPaint(painter: page, size: Size.infinite);
            },
          ),
        ),
      ),
    );
  }

  Future<void> openSheet(WidgetTester tester) async {
    unawaited(
      WoltModalSheet.show<void>(
        context: context,
        modalTypeBuilder: (_) => const WoltBottomSheetType(),
        pageListBuilder: (_) => [
          WoltModalSheetPage(child: const SizedBox(height: 200)),
        ],
      ),
    );
    await tester.pumpAndSettle();
  }

  /// How often the page is drawn while it changes on each of five frames.
  Future<int> drawsIn5Frames(WidgetTester tester) async {
    final before = page.draws;
    for (var i = 0; i < 5; i++) {
      page.change();
      await tester.pump(const Duration(milliseconds: 16));
    }
    return page.draws - before;
  }

  testWidgets('a page without a sheet is live', (tester) async {
    await pumpPage(tester);
    expect(await drawsIn5Frames(tester), 5);
  });

  testWidgets('a sheet inside the page is part of it and stays live', (
    tester,
  ) async {
    page = _Page();
    addTearDown(page.dispose);
    final router = GoRouter(
      observers: [sheetBackdrop],
      routes: [
        ShellRoute(
          builder: (_, _, child) => SheetBackdrop(child: child),
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => Builder(
                builder: (c) {
                  context = c;
                  return CustomPaint(painter: page, size: Size.infinite);
                },
              ),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    // Opened on the shell's own navigator, which lies inside the picture: held,
    // the sheet would freeze itself.
    await openSheet(tester);
    expect(sheetBackdrop.snapshot.allowSnapshotting, isFalse);
    expect(await drawsIn5Frames(tester), 5);

    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    expect(sheetBackdrop.snapshot.allowSnapshotting, isFalse);
  });

  testWidgets('an open sheet holds the page', (tester) async {
    await pumpPage(tester);
    await openSheet(tester);
    expect(sheetBackdrop.snapshot.allowSnapshotting, isTrue);
    expect(await drawsIn5Frames(tester), 0);

    Navigator.of(context).pop();
    await tester.pumpAndSettle();
  });

  testWidgets('the picture catches up within a second', (tester) async {
    await pumpPage(tester);
    await openSheet(tester);
    expect(await drawsIn5Frames(tester), 0);

    final before = page.draws;
    await tester.pump(SheetBackdropObserver.refreshEvery);
    await tester.pump();
    expect(page.draws, before + 1);

    Navigator.of(context).pop();
    await tester.pumpAndSettle();
  });

  testWidgets('a sheet at rest takes no new picture', (tester) async {
    await pumpPage(tester);
    await openSheet(tester);
    await tester.pump(SheetBackdropObserver.refreshEvery);
    await tester.pump();

    final before = page.draws;
    // Time passes and nothing asks for a frame.
    await tester.binding.delayed(SheetBackdropObserver.refreshEvery * 5);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(page.draws, before);

    Navigator.of(context).pop();
    await tester.pumpAndSettle();
  });

  testWidgets('the page is live as soon as the sheet closes', (tester) async {
    await pumpPage(tester);
    await openSheet(tester);

    Navigator.of(context).pop();
    expect(sheetBackdrop.snapshot.allowSnapshotting, isFalse);
    await tester.pump();
    expect(await drawsIn5Frames(tester), 5);
    await tester.pumpAndSettle();
  });

  testWidgets('the page stays held until the last sheet closes', (
    tester,
  ) async {
    await pumpPage(tester);
    await openSheet(tester);
    await openSheet(tester);

    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    expect(await drawsIn5Frames(tester), 0);

    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    expect(await drawsIn5Frames(tester), 5);
  });

  testWidgets('a dialog leaves the page live', (tester) async {
    await pumpPage(tester);
    unawaited(
      showDialog<void>(context: context, builder: (_) => const SizedBox()),
    );
    await tester.pumpAndSettle();
    expect(sheetBackdrop.snapshot.allowSnapshotting, isFalse);
    expect(await drawsIn5Frames(tester), 5);

    Navigator.of(context).pop();
    await tester.pumpAndSettle();
  });
}

class _Page extends ChangeNotifier implements CustomPainter {
  int draws = 0;

  void change() => notifyListeners();

  @override
  void paint(Canvas canvas, Size size) => draws++;

  @override
  bool shouldRepaint(_Page oldDelegate) => false;

  @override
  bool shouldRebuildSemantics(_Page oldDelegate) => false;

  @override
  bool? hitTest(Offset position) => null;

  @override
  SemanticsBuilderCallback? get semanticsBuilder => null;
}
