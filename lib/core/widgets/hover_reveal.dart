import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:material_ui/material_ui.dart';

/// What [HoverReveal] hands its builder: whether the "…" is in sight, and
/// the hooks that keep it there while its menu is open.
abstract class HoverRevealController {
  /// Whether the "…" is in sight. Only the widgets that listen rebuild, so
  /// hovering an item never rebuilds the rest of it.
  ValueListenable<bool> get shown;

  /// For a menu button that reports its menu opening and closing.
  void setMenuOpen(bool open);

  /// Runs [open] (a menu, such as on a right click) with the "…" in sight
  /// until it returns.
  Future<void> whileMenuOpen(Future<void> Function() open);
}

/// Keeps an item's "…" out of sight while a mouse rests elsewhere.
///
/// With a mouse connected the "…" shows while the item is hovered, while
/// keyboard focus is anywhere in it and while its menu is open; at rest the
/// item looks as if the button were not there. Without a mouse (touch) the
/// "…" is always in sight, and the item looks as it always did. It follows a
/// mouse being plugged in or taken away.
///
/// Wrap the button in [RevealOnHover] and anything that steps aside for it
/// in [MakeRoomOnHover], both with the controller's [shown].
class HoverReveal extends StatefulWidget {
  const HoverReveal({super.key, this.enabled = true, required this.builder});

  /// Off for an item that has no "…" at the moment (a carried copy, a list
  /// while selecting): then it is always "in sight" and nothing moves.
  final bool enabled;
  final Widget Function(BuildContext context, HoverRevealController reveal)
  builder;

  /// The room a row keeps for the "…" in its item's corner, and how far the
  /// priority beside it moves to make that room.
  static const double cornerReserve = 30;

  /// The reveal's timing: in at 200 ms, out a little quicker, nothing at all
  /// under Reduce Motion.
  static Duration duration(BuildContext context, bool shown) {
    final reduce =
        MediaQuery.disableAnimationsOf(context) ||
        WidgetsBinding
            .instance
            .platformDispatcher
            .accessibilityFeatures
            .reduceMotion;
    if (reduce) return Duration.zero;
    return Duration(milliseconds: shown ? 200 : 160);
  }

  @override
  State<HoverReveal> createState() => _HoverRevealState();
}

class _HoverRevealState extends State<HoverReveal>
    implements HoverRevealController {
  final _mouse = RendererBinding.instance.mouseTracker;
  late bool _mouseConnected = _mouse.mouseIsConnected;
  bool _hovered = false;
  bool _focused = false;
  bool _menuOpen = false;
  late final _shown = ValueNotifier<bool>(_resolve());

  @override
  ValueListenable<bool> get shown => _shown;

  @override
  void initState() {
    super.initState();
    _mouse.addListener(_mouseChanged);
  }

  @override
  void didUpdateWidget(HoverReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) _update();
  }

  @override
  void dispose() {
    _mouse.removeListener(_mouseChanged);
    _shown.dispose();
    super.dispose();
  }

  void _mouseChanged() {
    if (_mouse.mouseIsConnected == _mouseConnected) return;
    _mouseConnected = _mouse.mouseIsConnected;
    _update();
  }

  bool _resolve() =>
      !widget.enabled || !_mouseConnected || _hovered || _focused || _menuOpen;

  void _update() {
    if (mounted) _shown.value = _resolve();
  }

  @override
  void setMenuOpen(bool open) {
    _menuOpen = open;
    _update();
  }

  @override
  Future<void> whileMenuOpen(Future<void> Function() open) async {
    setMenuOpen(true);
    try {
      await open();
    } finally {
      setMenuOpen(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.builder(context, this);
    if (!widget.enabled) return child;
    return MouseRegion(
      onEnter: (_) {
        _hovered = true;
        _update();
      },
      onExit: (_) {
        _hovered = false;
        _update();
      },
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        onFocusChange: (focused) {
          _focused = focused;
          _update();
        },
        child: child,
      ),
    );
  }
}

/// The "…" fading in and out with [shown]. Invisible, it stays in the
/// semantics tree and in the focus order, and a Tab onto it brings it back
/// into sight.
///
/// [afterRoom]: the button waits until what steps aside for it has mostly
/// made room, and leaves before it returns, so the two never overlap.
class RevealOnHover extends StatelessWidget {
  const RevealOnHover({
    super.key,
    required this.shown,
    this.afterRoom = false,
    required this.child,
  });

  final ValueListenable<bool> shown;
  final bool afterRoom;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: shown,
    child: child,
    builder: (context, shown, child) => AnimatedOpacity(
      opacity: shown ? 1 : 0,
      duration: HoverReveal.duration(context, shown),
      curve: !afterRoom
          ? Curves.easeOutCubic
          : shown
          ? const Interval(.35, 1, curve: Curves.easeOutCubic)
          : const Interval(0, .6, curve: Curves.easeOutCubic),
      alwaysIncludeSemantics: true,
      child: child,
    ),
  );
}

/// What sits beside the "…" (the priority) stepping aside for it: while the
/// "…" is out of sight it rests [HoverReveal.cornerReserve] further toward
/// the trailing edge, in the button's room. Moved by a transform, so the row
/// never lays out again; a null [shown] keeps it in place.
class MakeRoomOnHover extends StatelessWidget {
  const MakeRoomOnHover({super.key, required this.shown, required this.child});

  final ValueListenable<bool>? shown;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shown = this.shown;
    if (shown == null) return child;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return ValueListenableBuilder<bool>(
      valueListenable: shown,
      child: child,
      builder: (context, shown, child) => TweenAnimationBuilder<double>(
        tween: Tween(end: shown ? 0 : HoverReveal.cornerReserve),
        duration: HoverReveal.duration(context, shown),
        curve: Curves.easeOutCubic,
        child: child,
        builder: (context, shift, child) => Transform.translate(
          offset: Offset(rtl ? -shift : shift, 0),
          child: child,
        ),
      ),
    );
  }
}
