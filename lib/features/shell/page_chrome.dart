import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/responsive/golden_columns.dart' show goldenContentMax;
import '../../core/responsive/responsive.dart';
import 'shell_nav.dart';

/// A single primary action a sub-page publishes into the shell's glass app bar
/// (e.g. Save, Invite). The shell renders it in the app bar's trailing slot:
/// an icon-only frosted circle on compact, an icon+label frosted pill on wide.
/// A [primary] action is tinted amber; a [busy] one swaps its glyph for a small
/// spinner and ignores taps.
///
/// It's a value type (with [==]/[hashCode]) so the shell can diff action lists
/// cheaply and pages can rebuild them freely each frame without churning the bar.
@immutable
class PageAction {
  const PageAction({
    required this.icon,
    required this.label,
    this.onTap,
    this.primary = false,
    this.busy = false,
    this.ring,
  });

  final IconData icon;
  final String label;

  /// Draws a progress ring filled to this fraction (0 to 1) in place of
  /// [icon]: a button that shows a state at a glance and opens its details.
  final double? ring;

  /// Given the button's own rectangle, so an action that opens a menu can hang
  /// it off the button the way [PageChromeData.onTitleTap] hangs one off the
  /// title. The shell draws the button, the page owns the menu, and a rect is
  /// how the two meet; null means the button was not on screen to measure.
  final void Function(Rect? anchor)? onTap;
  final bool primary;
  final bool busy;

  /// Callbacks by `==`, not by [identical].
  ///
  /// A page that hands the bar `onTap: _newEntry` writes a *tear-off*, and Dart
  /// gives two tear-offs of the same method on the same object `==` but not
  /// `identical`. Compared by identity the action looked new on every build, so
  /// the page re-published its chrome every frame and the bar rebuilt with it.
  /// Closures are only ever `==` when they are identical, so nothing that used
  /// to compare unequal now compares equal.
  @override
  bool operator ==(Object other) =>
      other is PageAction &&
      other.icon == icon &&
      other.label == label &&
      other.onTap == onTap &&
      other.primary == primary &&
      other.busy == busy &&
      other.ring == ring;

  @override
  int get hashCode => Object.hash(icon, label, onTap, primary, busy, ring);
}

/// Chrome a sub-page hands the app shell to render in its top app bar: the
/// page's real (often dynamic) [title], an optional [onBack] override for
/// back navigation that isn't a plain route pop — e.g. an in-page master→detail
/// step — and optional trailing [actions]. When a page publishes nothing the
/// shell falls back to a route-derived title and a pop/parent-route back.
@immutable
class PageChromeData {
  const PageChromeData({
    this.location,
    this.title,
    this.onTitleTap,
    this.titleLeading = false,
    this.onBack,
    this.bottom,
    this.bottomHeight = 0,
    this.actions = const [],
    this.trailing,
    this.contentMax = Breakpoints.readingWidth,
  });

  /// The widest the page's body may grow before the shell centres it.
  ///
  /// [Breakpoints.readingWidth] is the default, and what a page of prose or of
  /// one column of controls wants. A page of cards asks for [goldenContentMax],
  /// where a third column still has something to say; a spatial layout — a
  /// week of a timesheet, a calendar — asks for [double.infinity] and takes
  /// whatever the window has.
  ///
  /// It is published by the page rather than derived from the route because
  /// only the page knows what is on screen. The shell lays the sub-page bar out
  /// in the same width, so Back on the left and Save on the right sit on the
  /// content's own edges instead of the window's — which is why a page must cap
  /// itself *here* and not in its own body. One number, one column.
  final double contentMax;

  /// The route this chrome belongs to — the key it is filed under in
  /// [PageChromeController], and the only route the shell will render it for.
  /// Chrome from a page being torn down, or from one still mounted under a
  /// pushed route, is therefore ignored rather than shown or allowed to
  /// displace the visible page's own chrome.
  final String? location;
  final String? title;

  /// Makes the title a control: the shell draws a chevron after it and calls
  /// this with the title's own rect when it is tapped, for the page to open a
  /// menu under. Null means the title is not on screen to measure, which the
  /// page answers by not opening anything — a popover pinned to the top-left
  /// corner of the display is not a better answer than none.
  ///
  /// It exists because a phone's app bar has room for exactly one trailing
  /// action. The bar centres its title in `width - 2 * max(leading, actions)`,
  /// so a second 42-point circle beside the bell and the settings gear leaves
  /// the title nothing at all — and a module whose pages are three views of one
  /// thing still has to offer the way between them. The title is already
  /// naming what you are looking at; tapping it to choose something else is the
  /// affordance that costs no width.
  final void Function(Rect? anchor)? onTitleTap;

  /// Whether the title sits on the leading edge instead of centred.
  ///
  /// A centred title is laid out in `width - 2 * max(leading, actions)`, so on
  /// a phone with a logo on one side and three round buttons on the other it
  /// gets about a hundred points — enough for "Zeit", not for "September". On
  /// the leading edge it gets everything the two sides do not use, which is
  /// half as much again, and a title that changes as the page scrolls is worth
  /// reading in full.
  final bool titleLeading;

  final VoidCallback? onBack;

  /// An optional widget the page docks into the app bar *below* the title row —
  /// e.g. a filter/sort toolbar that stays pinned and shares the bar's single
  /// glass blur (no separate blurred band). [bottomHeight] is its fixed height,
  /// added to the bar and to the injected top gutter so page content still
  /// clears the whole bar. Compact shell only; the wide shell ignores it.
  ///
  /// The bar hands [bottom] that height as a *tight* constraint, so a `SizedBox`
  /// inside it cannot come in under it — `SizedBox` enforces the incoming
  /// constraint over its own, and a control asking for 36 in a band of 46 comes
  /// out 46 tall. A page that reserves more than its controls occupy has to say
  /// where the slack goes: a `Column` (which lays its children out loosely) or
  /// an `Align`. The timesheet's docked pills were a head taller than the same
  /// pills on the two pages beside it until they did.
  final Widget? bottom;
  final double bottomHeight;

  /// Trailing primary actions the page surfaces in the shell's glass app bar,
  /// so pages no longer draw their own header/save chrome. Rendered by both the
  /// compact and wide shells (see [PageAction]).
  final List<PageAction> actions;

  /// A widget the wide shell docks at the trailing end of the sub-page bar,
  /// after [actions]. Wide shell only; the compact bar ignores it.
  ///
  /// It is for chrome that is more than a button: the settings pages put their
  /// "unsaved changes" bar here, because on a wide window the bottom edge is
  /// far from where anyone is looking and a bar there went unnoticed. The bar
  /// row is where the eye already is, and docking into it moves no content —
  /// a bar that slid in above the form would push the field being typed in
  /// down under the cursor. Compared by identity, so a page should rebuild it
  /// only when what it shows changes.
  final Widget? trailing;
}

/// Carries the chrome published by sub-pages to the shell's top bar.
///
/// Chrome is kept **per route location**, not in a single slot. A page that is
/// no longer on top stays mounted and keeps rebuilding — `/admin` sits under an
/// imperatively pushed `/admin/users`, `/board` under a pushed `/issues/:id` —
/// and every rebuild re-publishes its own (perfectly valid) chrome for its own
/// route. With one slot the background page wins whenever it publishes last,
/// and because the shell only honours chrome whose location matches the visible
/// route, the visible page's title/actions/toolbar don't just get replaced —
/// they vanish, falling back to the route-derived title with no actions at all.
///
/// Who publishes last is genuinely unpredictable: a page under a `LayoutBuilder`
/// (`ResponsiveBuilder`) builds in the layout phase, after pages that build
/// normally, so the loser flips with the widget tree. Keying by location makes
/// the outcome independent of ordering — each route reads back exactly what it
/// published.
class PageChromeController extends ChangeNotifier {
  final Map<String, PageChromeData> _byLocation = {};

  /// The [PageChrome] state behind each entry, so a page can only ever retract
  /// or move chrome it published itself.
  final Map<String, Object> _owners = {};

  PageChromeData? _dataFor(String location) => _byLocation[location];

  String? titleFor(String location) => _dataFor(location)?.title;

  bool titleLeadingFor(String location) =>
      _dataFor(location)?.titleLeading ?? false;

  void Function(Rect? anchor)? onTitleTapFor(String location) =>
      _dataFor(location)?.onTitleTap;

  VoidCallback? onBackFor(String location) => _dataFor(location)?.onBack;

  Widget? bottomFor(String location) => _dataFor(location)?.bottom;

  double bottomHeightFor(String location) =>
      _dataFor(location)?.bottomHeight ?? 0;

  List<PageAction> actionsFor(String location) =>
      _dataFor(location)?.actions ?? const [];

  Widget? trailingFor(String location) => _dataFor(location)?.trailing;

  /// Falls back to what the route itself says ([pageContentMax]) while the page
  /// has not published — which is the whole of its first frame, and, for a page
  /// that waits on a request, the whole of its load. Without that a dashboard
  /// laid itself out in one column, waited a second, and then spread over
  /// three.
  double contentMaxFor(String location) =>
      _dataFor(location)?.contentMax ?? pageContentMax(location);

  /// Records [data] as the chrome for its own [PageChromeData.location], on
  /// behalf of [owner] (the publishing [PageChrome] state).
  void publish(Object owner, PageChromeData data) {
    final location = data.location;
    // Nothing to key on — a page outside the router can't claim a route's bar.
    if (location == null) return;

    var changed = false;
    // The owner may have published under a different location before (its route
    // changed underneath it); drop that entry so it can't outlive the page.
    for (final stale in _locationsOwnedBy(owner)) {
      if (stale == location) continue;
      _byLocation.remove(stale);
      _owners.remove(stale);
      changed = true;
    }

    final previous = _byLocation[location];
    if (previous == null || !_sameChrome(previous, data)) {
      _byLocation[location] = data;
      changed = true;
    }
    _owners[location] = owner;

    if (changed) notifyListeners();
  }

  /// Drops the chrome [owner] published, on dispose.
  ///
  /// Deliberately silent: a page only unmounts on a route change (the shell
  /// rebuilds for that anyway) or because another page replaced it at the same
  /// location (which publishes on its own). Notifying here would mean marking
  /// the shell dirty from inside the build phase that is tearing the page down.
  void retract(Object owner) {
    for (final location in _locationsOwnedBy(owner)) {
      _byLocation.remove(location);
      _owners.remove(location);
    }
  }

  /// Snapshot — callers mutate the maps while iterating it.
  List<String> _locationsOwnedBy(Object owner) => [
    for (final entry in _owners.entries)
      if (identical(entry.value, owner)) entry.key,
  ];

  /// Callbacks by `==` — see [PageAction.==] for why identity is the wrong
  /// test for a tear-off.
  static bool _sameChrome(PageChromeData a, PageChromeData b) =>
      a.title == b.title &&
      a.onTitleTap == b.onTitleTap &&
      a.titleLeading == b.titleLeading &&
      a.onBack == b.onBack &&
      identical(a.bottom, b.bottom) &&
      a.bottomHeight == b.bottomHeight &&
      a.contentMax == b.contentMax &&
      listEquals(a.actions, b.actions) &&
      identical(a.trailing, b.trailing);
}

/// Provides a [PageChromeController] to the shell's top bar (which listens) and
/// to descendant pages (which publish without subscribing).
class PageChromeScope extends InheritedNotifier<PageChromeController> {
  const PageChromeScope({
    super.key,
    required PageChromeController controller,
    required super.child,
  }) : super(notifier: controller);

  /// Listening lookup — the caller rebuilds when the chrome changes.
  static PageChromeController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<PageChromeScope>();
    assert(scope != null, 'No PageChromeScope found in context');
    return scope!.notifier!;
  }

  /// Non-listening lookup — for pages that only publish.
  static PageChromeController? maybeRead(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PageChromeScope>()?.notifier;
}

/// Marks a subtree as kept alive behind the page on screen — a branch of an
/// [IndexedStack] that a reader is not looking at.
///
/// Such a branch goes on building, and a [PageChrome] inside it would publish
/// its title and its actions for whatever route is showing: the calendar's "+"
/// would sit over the list. So chrome from a hidden branch is held back until
/// the branch is the one on screen, and retracted the moment it leaves.
///
/// Read with [dependOnInheritedWidgetOfExactType], so a branch that becomes
/// visible publishes right then rather than on its next rebuild.
class PageChromeVisibility extends InheritedWidget {
  const PageChromeVisibility({
    super.key,
    required this.visible,
    required super.child,
  });

  final bool visible;

  /// Whether the subtree around [context] is the one on screen. True where
  /// nothing says otherwise: a page is visible unless somebody hid it.
  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<PageChromeVisibility>()
          ?.visible ??
      true;

  @override
  bool updateShouldNotify(PageChromeVisibility oldWidget) =>
      oldWidget.visible != visible;
}

/// Declarative helper a sub-page wraps around its body to publish [title] /
/// [onBack] to the shell's app bar. Re-publishes whenever those change and is a
/// silent no-op where no [PageChromeScope] is present (e.g. in unit tests).
class PageChrome extends StatefulWidget {
  const PageChrome({
    super.key,
    this.title,
    this.onTitleTap,
    this.titleLeading = false,
    this.onBack,
    this.bottom,
    this.bottomHeight = 0,
    this.actions = const [],
    this.trailing,
    this.contentMax = Breakpoints.readingWidth,
    required this.child,
  });

  final String? title;

  /// Makes the title a control. See [PageChromeData.onTitleTap].
  final void Function(Rect? anchor)? onTitleTap;

  /// Puts the title on the leading edge. See [PageChromeData.titleLeading].
  final bool titleLeading;

  final VoidCallback? onBack;

  /// Optional toolbar docked into the app bar below the title (compact only).
  /// See [PageChromeData.bottom].
  final Widget? bottom;
  final double bottomHeight;

  /// Trailing primary actions rendered in the shell's glass app bar.
  /// See [PageChromeData.actions].
  final List<PageAction> actions;

  /// Docked at the end of the wide sub-page bar. See [PageChromeData.trailing].
  final Widget? trailing;

  /// The widest this page's body may grow. See [PageChromeData.contentMax].
  final double contentMax;

  final Widget child;

  @override
  State<PageChrome> createState() => _PageChromeState();
}

class _PageChromeState extends State<PageChrome> {
  /// Held so [dispose] can retract this page's chrome — the context is defunct
  /// by then, so the scope can no longer be looked up.
  PageChromeController? _controller;

  /// Whether this page is the one on screen; see [PageChromeVisibility].
  bool _visible = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller = PageChromeScope.maybeRead(context);
    _visible = PageChromeVisibility.of(context);
    if (_visible) {
      _schedulePublish();
    } else {
      _controller?.retract(this);
    }
  }

  @override
  void dispose() {
    _controller?.retract(this);
    super.dispose();
  }

  @override
  void didUpdateWidget(PageChrome oldWidget) {
    super.didUpdateWidget(oldWidget);
    // [bottom] is rebuilt with fresh state on every page build, so compare by
    // identity — a new instance re-publishes so the docked toolbar reflects the
    // latest grouping/sort/filter selection.
    if (oldWidget.title != widget.title ||
        oldWidget.onTitleTap != widget.onTitleTap ||
        oldWidget.titleLeading != widget.titleLeading ||
        oldWidget.onBack != widget.onBack ||
        !identical(oldWidget.bottom, widget.bottom) ||
        oldWidget.bottomHeight != widget.bottomHeight ||
        oldWidget.contentMax != widget.contentMax ||
        !listEquals(oldWidget.actions, widget.actions) ||
        !identical(oldWidget.trailing, widget.trailing)) {
      _schedulePublish();
    }
  }

  // Publishing after the frame keeps us clear of the build phase (the shell's
  // top bar listens to the same controller) and lets us read the active route.
  void _schedulePublish() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_visible) return;
      final controller = _controller;
      if (controller == null) return;
      controller.publish(
        this,
        PageChromeData(
          location: GoRouterState.of(context).matchedLocation,
          title: widget.title,
          onTitleTap: widget.onTitleTap,
          titleLeading: widget.titleLeading,
          onBack: widget.onBack,
          bottom: widget.bottom,
          bottomHeight: widget.bottomHeight,
          actions: widget.actions,
          trailing: widget.trailing,
          contentMax: widget.contentMax,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
