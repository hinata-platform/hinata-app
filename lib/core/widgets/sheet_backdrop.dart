import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:wolt_modal_sheet/wolt_modal_sheet.dart';

/// Holds the page under an open bottom sheet as a picture.
///
/// A sheet's route is see-through, so Flutter keeps drawing the page beneath
/// it on every frame: the navigation's glass, the blurred edges, every card.
/// Measured on the issue sheet that was 40 % of the GPU time of a frame
/// (3.84 ms with the live page, 2.29 ms with its picture), for something that
/// is dimmed, mostly covered and cannot be touched. So the page is drawn once
/// into a picture when the sheet opens, and the picture is shown until the
/// sheet starts to close.
///
/// The picture is taken again when the sheet has settled, and after that at
/// most once every [refreshEvery], and only if anything was drawn since: a
/// running timer or a list that finished loading still shows up behind the
/// sheet, and a sheet at rest costs no frames.
class SheetBackdropObserver extends NavigatorObserver {
  /// How stale the picture may get while the sheet is open.
  static const Duration refreshEvery = Duration(seconds: 1);

  /// Switches the [SheetBackdrop] between the live page and its picture.
  final SnapshotController snapshot = SnapshotController();

  final Set<Route<dynamic>> _sheets = {};
  Timer? _refresh;
  Duration? _drawn;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _opened(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _closed(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _closed(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute != null) _opened(newRoute);
    if (oldRoute != null) _closed(oldRoute);
  }

  void _opened(Route<dynamic> route) {
    if (route is! WoltModalSheetRoute) return;
    // The router passes on what its nested navigators open as well. Such a
    // sheet lies inside the page, and holding the page would freeze it.
    if (route.navigator != navigator || !_sheets.add(route)) return;
    snapshot.allowSnapshotting = true;
    // What was tapped to open the sheet may still be fading out in the first
    // picture.
    route.animation?.addStatusListener((status) {
      if (status.isCompleted && _sheets.contains(route)) _retake();
    });
    _refresh ??= Timer.periodic(refreshEvery, (_) {
      if (SchedulerBinding.instance.currentSystemFrameTimeStamp != _drawn) {
        _retake();
      }
    });
  }

  void _closed(Route<dynamic> route) {
    if (!_sheets.remove(route) || _sheets.isNotEmpty) return;
    _refresh?.cancel();
    _refresh = null;
    snapshot.allowSnapshotting = false;
  }

  void _retake() {
    snapshot.clear();
    final scheduler = SchedulerBinding.instance;
    scheduler.addPostFrameCallback(
      (_) => _drawn = scheduler.currentSystemFrameTimeStamp,
    );
  }
}

/// The root navigator's [SheetBackdropObserver].
final SheetBackdropObserver sheetBackdrop = SheetBackdropObserver();

/// The page that [sheetBackdrop] holds as a picture while a sheet covers it.
class SheetBackdrop extends StatelessWidget {
  const SheetBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SnapshotWidget(
    controller: sheetBackdrop.snapshot,
    // A page with a platform view cannot be turned into a picture; it stays
    // live.
    mode: SnapshotMode.permissive,
    autoresize: true,
    child: child,
  );
}
