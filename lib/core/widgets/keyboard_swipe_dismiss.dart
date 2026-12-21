import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:lexical_editor_flutter/lexical_editor_flutter.dart'
    show BaseSelection, LexicalEditableState;

/// Height of the on-screen keyboard in logical pixels, 0 while it is down.
///
/// Read from the [View], not from `MediaQuery.viewInsetsOf`: a `Scaffold` that
/// resizes for the keyboard strips the inset from everything below it.
///
/// The bar an iPad shows along the bottom edge while a hardware keyboard is
/// connected is an inset too, but there is no keyboard to put away, and
/// people scroll across it. It counts as none.
double _keyboardHeight(BuildContext context) {
  final view = View.of(context);
  final inset = view.viewInsets.bottom / view.devicePixelRatio;
  return inset < _kShortcutBar ? 0 : inset;
}

BuildContext? get _fieldContext => FocusManager.instance.primaryFocus?.context;

/// Whether [position] is on the focused field or at most [around] beside it,
/// which is where the handles of a selection hang.
bool _isOnField(Offset position, {double around = 0}) {
  final box = _fieldContext?.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return false;
  return (box.localToGlobal(Offset.zero) & box.size)
      .inflate(around)
      .contains(position);
}

/// Above any shortcut bar (about 70), below any keyboard (160 and more).
const double _kShortcutBar = 110;

/// Closes the on-screen keyboard when a finger swipes down across its top edge,
/// the way message apps do on a phone.
///
/// Sits once above the whole app, so it covers every text field on every page
/// and in every sheet. It only listens until a swipe counts: it joins no gesture
/// arena, so lists still scroll and buttons still press. Scrolling a page leaves the keyboard
/// alone as long as the finger stays above it, because reading the thread while
/// writing an answer is what the keyboard is up for.
///
/// Left out on purpose: a finger that rested before it moved (a long press
/// moves the cursor or picks something up) and one that is at work on the text,
/// dragging the cursor or a selection handle. A finger that lands elsewhere in
/// the field swipes like any other, even where the platform lets the cursor
/// jump after it.
class KeyboardSwipeDismiss extends StatefulWidget {
  const KeyboardSwipeDismiss({super.key, required this.child});

  final Widget child;

  @override
  State<KeyboardSwipeDismiss> createState() => _KeyboardSwipeDismissState();
}

class _KeyboardSwipeDismissState extends State<KeyboardSwipeDismiss> {
  /// The fingers put down since the keyboard is up; a second one makes it a
  /// pinch, not a swipe.
  final _down = <int>{};
  int? _pointer;
  Offset _start = Offset.zero;
  Duration _downAt = Duration.zero;
  bool _moved = false;

  /// The highest point of the swipe so far. A finger may scroll up first and
  /// turn around; what counts is the way down from there.
  Offset _peak = Offset.zero;

  /// The [_selectionNow] the swipe began with, if it began on the cursor.
  Object? _grabbed;

  void _onDown(PointerDownEvent event) {
    _pointer = null;
    if (_keyboardHeight(context) <= 0) {
      _down.clear();
      return;
    }
    _down.add(event.pointer);
    if (_down.length > 1 || event.kind != PointerDeviceKind.touch) return;
    if (_hasRange && _isOnField(event.position, around: 48)) return;
    _pointer = event.pointer;
    _start = _peak = event.position;
    _downAt = event.timeStamp;
    _moved = false;
    _grabbed = _isOnCursor(event.position) ? _selectionNow : null;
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
    if (_grabbed != null && !_isSame(_grabbed, _selectionNow)) return;
    FocusManager.instance.primaryFocus?.unfocus();
    // The touch ends here for everything else that follows it. A field that
    // keeps moving its cursor after the finger would raise the keyboard again.
    GestureBinding.instance.cancelPointer(event.pointer);
  }

  void _onEnd(PointerEvent event) {
    _down.remove(event.pointer);
    if (event.pointer == _pointer) _pointer = null;
  }

  LexicalEditableState? get _rich =>
      _fieldContext?.findAncestorStateOfType<LexicalEditableState>();

  EditableTextState? get _plain =>
      _fieldContext?.findAncestorStateOfType<EditableTextState>();

  /// Where the cursor is, or what is selected, in the focused field: a
  /// [TextSelection] in a plain one, a [BaseSelection] in the rich editor.
  Object? get _selectionNow =>
      _plain?.textEditingValue.selection ??
      _rich?.widget.editor.editorState.selection;

  static bool _isSame(Object? a, Object? b) => switch ((a, b)) {
    (final TextSelection a, final TextSelection b) =>
      a.baseOffset == b.baseOffset && a.extentOffset == b.extentOffset,
    (final BaseSelection a, final BaseSelection b) => a.isSameAs(b),
    _ => a == b,
  };

  /// Whether [position] is on the cursor or on the handle under it.
  bool _isOnCursor(Offset position) {
    Rect? cursor;
    if (_plain case final field?) {
      final selection = field.textEditingValue.selection;
      if (selection.isValid) {
        final render = field.renderEditable;
        cursor = MatrixUtils.transformRect(
          render.getTransformTo(null),
          render.getLocalRectForCaret(selection.extent),
        );
      }
    } else {
      cursor = _rich?.caretRect;
    }
    if (cursor == null) return false;
    return Rect.fromLTRB(
      cursor.left - 24,
      cursor.top,
      cursor.right + 24,
      cursor.bottom + 36,
    ).contains(position);
  }

  /// Whether some text is selected.
  bool get _hasRange => switch (_selectionNow) {
    final TextSelection plain => plain.isValid && !plain.isCollapsed,
    null => false,
    _ => _rich?.selectionRects.isNotEmpty ?? false,
  };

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
/// sheet's head stays a handle throughout, except for a field in it.
///
/// Goes between the sheet's drag detector and its content.
class KeyboardHoldsSheet extends StatefulWidget {
  const KeyboardHoldsSheet({
    super.key,
    this.headHeight = 72,
    required this.child,
  });

  /// The part of the sheet that always moves it: grabber and top bar.
  final double headHeight;

  final Widget child;

  @override
  State<KeyboardHoldsSheet> createState() => _KeyboardHoldsSheetState();
}

class _KeyboardHoldsSheetState extends State<KeyboardHoldsSheet> {
  /// The scrollable whose drag began with the keyboard up. Remembered until
  /// that drag ends, so the rest of the one that closed the keyboard does not
  /// move the sheet, whatever other lists in the sheet do meanwhile.
  BuildContext? _held;

  bool _onScroll(ScrollNotification notification) {
    final from = notification.context;
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _held = _keyboardHeight(context) > 0 ? from : null;
    }
    if (_held == null || !identical(from, _held)) return false;
    if (notification is ScrollEndNotification) {
      _held = null;
      return true;
    }
    // Swallowed on the way up to the sheet's detector.
    return notification is OverscrollNotification;
  }

  bool _claims(PointerEvent event) {
    if (_keyboardHeight(context) <= 0) return false;
    if (_isOnField(event.position)) return true;
    final box = context.findRenderObject();
    return box is RenderBox &&
        box.globalToLocal(event.position).dy > widget.headHeight;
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
                (recognizer) => recognizer
                  // Without a callback a drag recognizer takes no pointer.
                  ..onUpdate = ((_) {})
                  // The device's own touch slop, which Android sets finer
                  // than the default. The sheet's detector uses it, and with
                  // a coarser one here it would always win.
                  ..gestureSettings = MediaQuery.maybeGestureSettingsOf(
                    context,
                  ),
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

  /// A trackpad raises no keyboard, so it is never held.
  @override
  bool isPointerPanZoomAllowed(PointerPanZoomStartEvent event) => false;
}
