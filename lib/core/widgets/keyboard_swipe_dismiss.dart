import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Height of the on-screen keyboard in logical pixels, 0 while it is down.
///
/// Read from the [View], not from `MediaQuery.viewInsetsOf`: a `Scaffold` that
/// resizes for the keyboard strips the inset from everything below it.
double _keyboardHeight(BuildContext context) {
  final view = View.of(context);
  return view.viewInsets.bottom / view.devicePixelRatio;
}

/// Closes the on-screen keyboard when a finger swipes down across its top edge,
/// the way message apps do on a phone.
///
/// Sits once above the whole app, so it covers every text field on every page
/// and in every sheet. It only listens: it joins no gesture arena, so lists
/// still scroll and buttons still press. Scrolling a page leaves the keyboard
/// alone as long as the finger stays above it, because reading the thread while
/// writing an answer is what the keyboard is up for.
///
/// Left out on purpose: a finger that rested before it moved (a long press
/// moves the cursor or picks something up) and one that is stretching a text
/// selection.
class KeyboardSwipeDismiss extends StatefulWidget {
  const KeyboardSwipeDismiss({super.key, required this.child});

  final Widget child;

  @override
  State<KeyboardSwipeDismiss> createState() => _KeyboardSwipeDismissState();
}

class _KeyboardSwipeDismissState extends State<KeyboardSwipeDismiss> {
  int? _pointer;
  Offset _start = Offset.zero;
  Duration _downAt = Duration.zero;
  bool _moved = false;

  /// The highest point of the swipe so far. A finger may scroll up first and
  /// turn around; what counts is the way down from there.
  Offset _peak = Offset.zero;
  TextSelection? _selection;

  void _onDown(PointerDownEvent event) {
    // A second finger makes it a pinch, not a swipe.
    if (_pointer != null || event.kind != PointerDeviceKind.touch) {
      _pointer = null;
      return;
    }
    if (_keyboardHeight(context) <= 0) return;
    _pointer = event.pointer;
    _start = _peak = event.position;
    _downAt = event.timeStamp;
    _moved = false;
    _selection = _focusedSelection();
  }

  void _onMove(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    if (!_moved) {
      if (event.timeStamp - _downAt >= kLongPressTimeout) {
        _pointer = null;
        return;
      }
      _moved = (event.position - _start).distance > kTouchSlop;
    }
    if (event.position.dy < _peak.dy) _peak = event.position;
    if (!_moved) return;

    final view = View.of(context);
    final keyboard = _keyboardHeight(context);
    final edge = view.physicalSize.height / view.devicePixelRatio - keyboard;
    final way = event.position - _peak;
    if (keyboard <= 0 ||
        event.position.dy < edge ||
        way.dy < kTouchSlop ||
        way.dx.abs() > way.dy) {
      return;
    }
    _pointer = null;
    final selection = _focusedSelection();
    final stretching =
        selection != null && !selection.isCollapsed && selection != _selection;
    if (!stretching) FocusManager.instance.primaryFocus?.unfocus();
  }

  void _onEnd(PointerEvent event) {
    if (event.pointer == _pointer) _pointer = null;
  }

  TextSelection? _focusedSelection() => FocusManager
      .instance
      .primaryFocus
      ?.context
      ?.findAncestorStateOfType<EditableTextState>()
      ?.textEditingValue
      .selection;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onEnd,
      onPointerCancel: _onEnd,
      child: widget.child,
    );
  }
}

/// Keeps a draggable bottom sheet in place while the on-screen keyboard is up.
///
/// Such a sheet follows a finger that pulls it down and closes. The same pull
/// is how [KeyboardSwipeDismiss] closes the keyboard, and it must not take the
/// sheet, and the text being written in it, along. So while the keyboard is up
/// the first swipe belongs to the keyboard, and the next one to the sheet. The
/// sheet's head stays a handle throughout.
///
/// Goes between the sheet's drag detector and its content.
class KeyboardHoldsSheet extends StatefulWidget {
  const KeyboardHoldsSheet({super.key, required this.child});

  /// The part of the sheet that always moves it: grabber and top bar.
  static const double headHeight = 64;

  final Widget child;

  @override
  State<KeyboardHoldsSheet> createState() => _KeyboardHoldsSheetState();
}

class _KeyboardHoldsSheetState extends State<KeyboardHoldsSheet> {
  /// Whether the scroll drag under way began with the keyboard up. Latched, so
  /// the rest of the drag that closed the keyboard does not move the sheet.
  bool _held = false;

  bool _onScroll(ScrollNotification notification) {
    if (notification is ScrollStartNotification) {
      _held = notification.dragDetails != null && _keyboardHeight(context) > 0;
    }
    final held = _held;
    if (notification is ScrollEndNotification) _held = false;
    // Swallowed on the way up to the sheet's detector.
    return held &&
        (notification is OverscrollNotification ||
            notification is ScrollEndNotification);
  }

  bool _claims(PointerEvent event) {
    if (_keyboardHeight(context) <= 0) return false;
    final box = context.findRenderObject();
    return box is RenderBox &&
        box.globalToLocal(event.position).dy > KeyboardHoldsSheet.headHeight;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: RawGestureDetector(
        excludeFromSemantics: true,
        gestures: {
          _HoldRecognizer:
              GestureRecognizerFactoryWithHandlers<_HoldRecognizer>(
                () => _HoldRecognizer(_claims),
                // A drag recognizer without a callback takes no pointer.
                (recognizer) => recognizer.onUpdate = (_) {},
              ),
        },
        child: widget.child,
      ),
    );
  }
}

/// Wins a vertical drag from the sheet's own detector, for the pointers
/// [claims] picks when they go down.
class _HoldRecognizer extends VerticalDragGestureRecognizer {
  _HoldRecognizer(this.claims);

  final bool Function(PointerEvent event) claims;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      claims(event) && super.isPointerAllowed(event);
}
