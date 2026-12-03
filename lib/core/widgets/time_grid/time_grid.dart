/// A day/week grid with an hour axis, and the things drawn on it.
///
/// Shared on purpose. The calendar draws time entries here today; the stages
/// after this one add absences, holidays and subscribed calendar events, and
/// shift planning (HIN-44) draws shifts on the same surface. So the widget
/// knows about spans and layers, and nothing about work items.
///
/// **Times are the caller's.** Everything handed in is already in the zone the
/// grid should read — see the `zone` note on [TimeGrid.days]. A grid that
/// converted would need to know whose zone, and that answer differs between the
/// person looking (a time entry) and the thing itself (an event with a zone of
/// its own, which HIN-44 needs).
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n/i18n.dart';
import '../../theme/app_colors.dart';
import '../glass_popup_menu.dart';
import 'dashed_outline.dart';
import 'time_grid_geometry.dart';
import 'time_grid_model.dart';
import '../../theme/app_type.dart';

/// Width of the hour axis down the leading edge.
const double kTimeGridGutter = 56;

/// Height of the day heading above each column.
const double kTimeGridHeader = 46;

/// Height of one band row under the headings.
const double kTimeGridBandRow = 26;

/// Most rows one band layer is drawn in.
///
/// A band row holds one item per day, so a day with six untimed entries needs
/// six rows — and six rows of chips push the hour canvas off a phone. Past the
/// ceiling the last row says how many are left; the list view is where somebody
/// reads all of them anyway.
const int kTimeGridBandRowsMax = 3;

/// Narrowest a day column is drawn before the grid scrolls sideways instead of
/// squeezing. Seven columns of less than this on a phone is a chart nobody can
/// read, so the week scrolls.
const double kTimeGridMinColumn = 104;

/// What a drag produced, before anything has been saved.
typedef TimeGridSpan = ({DateTime start, DateTime end});

/// How tall a block has to be before the second line is worth showing.
///
/// The line boxes themselves, and the floor derived from them, live with the
/// packing in `time_grid_geometry.dart`: the height a short block is given is
/// the height the packer has to lay out against, and the two drift apart the
/// moment they are written down twice.
const double _kBlockTwoLines =
    2 * kTimeGridBlockPadV + kTimeGridBlockTitleLine + kTimeGridBlockSubLine;

/// One block, worked out: where it goes and what colour it is.
typedef _Placed = ({
  TimeGridSlot slot,
  Rect rect,
  Color tint,
  bool dashed,
  bool edge,
  List<IconData> glyphs,
});

class TimeGrid extends StatefulWidget {
  const TimeGrid({
    super.key,
    required this.days,
    required this.layers,
    this.metrics = const TimeGridMetrics(),
    this.step = const Duration(minutes: 15),
    this.now,
    this.minColumnWidth = kTimeGridMinColumn,
    this.onCreate,
    this.onMoved,
    this.onTap,
    this.onDayMenu,
    this.initialScrollHour = 8,
    this.showHeadings = true,
    this.newEntryLength = const Duration(hours: 1),
    this.scrollKey,
    this.createTint,
  });

  /// The columns, as local dates. One for a day view, seven for a week — the
  /// grid does not care which, and draws whatever it is given.
  final List<DateTime> days;

  final List<TimeGridLayer> layers;
  final TimeGridMetrics metrics;

  /// What a drag rounds to.
  final Duration step;

  /// Where the "now" line goes. Injectable so a test can place it.
  final DateTime? now;

  final double minColumnWidth;

  /// A span swept out on empty canvas. Null makes the grid read-only for
  /// creation.
  final void Function(TimeGridSpan span)? onCreate;

  /// A block moved or resized. The item carries its original span; the span is
  /// where it was dropped.
  final void Function(TimeGridItem item, TimeGridSpan span)? onMoved;

  /// A block or a band chip was tapped — both, deliberately: an entry with no
  /// clock is still an entry, and opening it is the same act as opening one on
  /// the canvas. The item is always the caller's own, never the copy a column
  /// was drawn from.
  final void Function(TimeGridItem item)? onTap;

  /// A day's heading held down or clicked with the secondary button: what can
  /// be done with the whole day — an absence, say — rather than with an hour of
  /// it. [anchor] is the heading on screen, for a menu to hang off.
  final void Function(DateTime day, Rect anchor)? onDayMenu;

  /// The hour the grid opens on, so a reader lands on the working day instead
  /// of on midnight.
  final int initialScrollHour;

  /// When it changes, the grid scrolls to [initialScrollHour] again.
  ///
  /// A grid opens on its hour once and then leaves the scrolling to the
  /// reader. A caller whose hour depends on what is drawn (the shift calendar
  /// opens a week an hour before its first shift, HIN-166) only knows it once
  /// that has arrived, and again for every week it turns to; this says when.
  /// Null, the default, never scrolls again.
  final Object? scrollKey;

  /// What the block a sweep draws is painted in while the finger is down:
  /// the tint the new entry will get, filled like a block without an edge.
  /// Null keeps the accent outline the time calendar draws.
  final Color? createTint;

  /// How long an entry is when the gesture said *where* but not *how long* —
  /// a tap, or a press that never moved.
  ///
  /// An hour rather than [step]: the step is the grain a sweep rounds to, and
  /// fifteen minutes is a useful grain and a useless default. The sheet opens
  /// on it either way, so this is a starting point, not a decision.
  final Duration newEntryLength;

  /// Whether each column writes its own date above it.
  ///
  /// A week has to: seven columns are seven days and nothing else says which.
  /// A single day drawn under a week strip does not — the strip names the day,
  /// and the page writes it out in full underneath — so the heading would be
  /// the third time in four centimetres. The band keeps its place either way.
  final bool showHeadings;

  @override
  State<TimeGrid> createState() => _TimeGridState();
}

/// What the finger is doing right now.
enum _DragKind { create, move, resize }

class _Drag {
  _Drag({
    required this.kind,
    required this.anchor,
    required this.start,
    required this.end,
    this.item,
    required this.dayIndex,
  }) : moved = false;

  final _DragKind kind;

  /// Whether the pointer ever left the point it went down on. A sweep says how
  /// long; a press that stayed put only says where.
  bool moved;

  /// Where the finger went down, and the one end of a sweep that does not move.
  ///
  /// Its own field because [start] and [end] are the *current* span and are
  /// rewritten on every pointer sample: reading the anchor back off [start], as
  /// this did, means the anchor follows the highest point the finger reached
  /// and a sweep can never be walked back down.
  final DateTime anchor;

  DateTime start;
  DateTime end;

  /// The block being moved or resized; null while creating.
  final TimeGridItem? item;

  /// Which column the drag is currently over.
  int dayIndex;

  TimeGridSpan get span => (start: start, end: end);
}

class _TimeGridState extends State<TimeGrid> {
  final _vertical = ScrollController();
  final _hBody = ScrollController();
  final _hHeader = ScrollController();

  _Drag? _drag;
  bool _didInitialScroll = false;

  /// The last placement worked out, and the inputs it was worked out from.
  ///
  /// Filtering, packing and rectangle arithmetic do not depend on the drag, and
  /// a drag rebuilds on every pointer sample: recomputing them there meant, per
  /// frame, one pass over every item per column, seven sorts, and four
  /// allocations per block. At a hundred-odd entries in a week that is a couple
  /// of thousand objects a frame — steady churn through a gesture that changes
  /// none of it.
  List<_Placed>? _placed;
  Object? _placedKey;

  /// The same, for how many rows each band layer needs: three call sites asked
  /// for it and each walked every item in the layer.
  Map<TimeGridLayer, int>? _bandRowCounts;

  @override
  void initState() {
    super.initState();
    // The two horizontal axes are two viewports over one width; the header
    // follows the body rather than the other way round, so a fling on the
    // canvas is the one that drives.
    _hBody.addListener(_followHeader);
  }

  @override
  void dispose() {
    _hBody.removeListener(_followHeader);
    _vertical.dispose();
    _hBody.dispose();
    _hHeader.dispose();
    super.dispose();
  }

  void _followHeader() {
    if (!_hHeader.hasClients) return;
    final target = _hBody.offset.clamp(0.0, _hHeader.position.maxScrollExtent);
    if ((_hHeader.offset - target).abs() > 0.5) _hHeader.jumpTo(target);
  }

  TimeGridMetrics get _metrics => widget.metrics;

  List<TimeGridLayer> get _blockLayers => widget.layers
      .where((l) => l.placement == TimeGridPlacement.blocks)
      .toList();

  /// The band layers that have something to show **on the days drawn** — not
  /// merely something in them.
  ///
  /// The difference is the whole of the "all-day" row's behaviour. A caller may
  /// hold a fortnight of entries and draw one day of it (the phone's calendar
  /// does exactly that, so a swipe to the next day has its hours already), and
  /// `!isEmpty` would then reserve a row on every one of those days because
  /// some other day has an untimed entry on it. A strip labelled "Ganztägig"
  /// with nothing in it is a claim about the day that is not true.
  List<TimeGridLayer> get _bandLayers => widget.layers
      .where((l) => l.placement == TimeGridPlacement.band && _bandRows(l) > 0)
      .toList();

  /// What a wash is actually painted in.
  ///
  /// A tint that carries its own alpha is taken at its word; one that does not is
  /// a brand colour standing in for a wash and gets the flat 0.35 it always did.
  /// The difference is what lets a wash be *measured* — the freeze has to out-read
  /// the weekend in both themes, and a forced alpha cannot do that in the dark one
  /// (see [AppColors.closed]).
  static Color _washColor(Color? tint) {
    final color = tint ?? AppColors.accentSoft;
    return color.a < 1 ? color : color.withValues(alpha: 0.35);
  }

  List<TimeGridLayer> get _washLayers => widget.layers
      .where((l) => l.placement == TimeGridPlacement.background)
      .toList();

  /// The mark a background layer puts beside this day's date, or null.
  ///
  /// First match wins. More than one wash on a day is a design that has already
  /// gone wrong — two flat rects over each other say nothing legible — so the
  /// heading says the first thing rather than stacking glyphs.
  IconData? _glyphFor(DateTime day) {
    for (final layer in _washLayers) {
      if (layer.glyph == null) continue;
      for (final item in layer.items) {
        if (_sameDay(item.start, day)) return layer.glyph;
      }
    }
    return null;
  }

  double get _bandHeight => _bandLayers
      .map((layer) => _bandRows(layer) * kTimeGridBandRow)
      .fold(0.0, (sum, height) => sum + height);

  /// How many rows [layer] needs: as many as its busiest drawn day has items,
  /// capped at [kTimeGridBandRowsMax]. Zero when no drawn day has any, which is
  /// how the row disappears rather than standing empty.
  int _bandRows(TimeGridLayer layer) {
    // Counted over every band layer, not over [_bandLayers] — that getter asks
    // this one which layers have a row, so filling the memo from it would be a
    // cycle.
    final counts = _bandRowCounts ??= {
      // Keyed on the layer, not its id: nothing requires an id to be unique,
      // and two layers sharing one would collapse to a single count while the
      // height above still summed both.
      for (final band in widget.layers)
        if (band.placement == TimeGridPlacement.band)
          band: _countBandRows(band),
    };
    return counts[layer] ?? 0;
  }

  int _countBandRows(TimeGridLayer layer) {
    var most = 0;
    for (final day in widget.days) {
      final count = _itemsOn(layer, day).length;
      if (count > most) most = count;
    }
    return most.clamp(0, kTimeGridBandRowsMax);
  }

  double _columnWidth(double available) => math.max(
    widget.minColumnWidth,
    available / math.max(1, widget.days.length),
  );

  DateTime _dayAt(int index) =>
      widget.days[index.clamp(0, widget.days.length - 1)];

  /// Which column a canvas x falls in.
  int _dayIndexAt(double dx, double columnWidth) =>
      (dx / columnWidth).floor().clamp(0, widget.days.length - 1);

  // --- interaction ------------------------------------------------------------

  /// The block under a canvas point, if any — and whether the point is on its
  /// bottom edge, which is what makes a drag a resize instead of a move.
  ///
  /// The item handed back is the caller's, never the clipped copy the column was
  /// drawn from. Clipping is geometry; a gesture is about the entry. A drag reads
  /// the item's own `start`, `end` and `duration` to work out where it lands, so
  /// grabbing the second half of a 22:00–06:00 entry and dropping it at nine
  /// would otherwise report a six-hour span — and the save that follows rewrites
  /// the entry to it. Eight hours becomes six, silently, in a working-time
  /// record.
  ({TimeGridItem item, bool onEdge})? _hitTest(
    Offset local,
    double columnWidth,
  ) {
    final index = _dayIndexAt(local.dx, columnWidth);
    final day = _dayAt(index);
    for (final layer in _blockLayers.reversed) {
      final slots = _packedOn(layer, day);
      for (final slot in slots.reversed) {
        final rect = _rectOf(slot, index, columnWidth);
        if (rect.contains(local)) {
          return (
            item: _originalOf(layer, slot.item),
            onEdge: local.dy > rect.bottom - 10,
          );
        }
      }
    }
    return null;
  }

  /// The item [drawn] was cut from, or [drawn] itself when nothing was cut.
  TimeGridItem _originalOf(TimeGridLayer layer, TimeGridItem drawn) {
    for (final item in layer.items) {
      if (item.id == drawn.id) return item;
    }
    return drawn;
  }

  /// [layer]'s items as [day]'s column sees them.
  ///
  /// A span that runs past midnight appears in every column it touches, cut to
  /// that column's hours — placed only in its start's column it was drawn from
  /// its start to the bottom of the canvas and the rest appeared nowhere, which
  /// for a night shift (HIN-44's ordinary case, not its edge) is most of the
  /// block missing.
  ///
  /// The clipped copy keeps the original's id and data, but its span is the
  /// column's — so it is for drawing and hit *testing* only. Every gesture
  /// resolves back to the caller's item through [_originalOf] before it reaches
  /// a callback, because a drag computes from the item's own span and would
  /// otherwise rewrite the entry to the half that was grabbed.
  Iterable<TimeGridItem> _itemsOn(TimeGridLayer layer, DateTime day) sync* {
    final dayStart = DateTime(day.year, day.month, day.day);
    final dayEnd = DateTime(day.year, day.month, day.day + 1);
    for (final item in layer.items) {
      if (_sameDay(item.start, day) && !item.end.isAfter(dayEnd)) {
        yield item; // the ordinary case: one day, uncut
        continue;
      }
      if (item.start.isBefore(dayEnd) && item.end.isAfter(dayStart)) {
        yield item.movedTo(
          item.start.isBefore(dayStart) ? dayStart : item.start,
          item.end.isAfter(dayEnd) ? dayEnd : item.end,
        );
      }
    }
  }

  Rect _rectOf(TimeGridSlot slot, int dayIndex, double columnWidth) =>
      blockRectOf(
        slot,
        metrics: _metrics,
        day: _dayAt(dayIndex),
        dayIndex: dayIndex,
        columnWidth: columnWidth,
      );

  /// [layer]'s items on [day], laid out so that no two of them are painted
  /// through each other.
  ///
  /// The floor travels with the request. A block is never drawn thinner than
  /// one line of text, so on the canvas a one-minute entry covers twenty-odd
  /// minutes; asked for the spans alone the packer put a stopwatch's worth of
  /// short entries in one lane and the painter drew them on top of one
  /// another.
  List<TimeGridSlot> _packedOn(TimeGridLayer layer, DateTime day) =>
      packOverlaps(_itemsOn(layer, day), minExtent: _metrics.minBlockExtent);

  void _beginDrag(Offset local, double columnWidth) {
    final index = _dayIndexAt(local.dx, columnWidth);
    final hit = _hitTest(local, columnWidth);
    if (hit != null) {
      if (!hit.item.movable || widget.onMoved == null) return;
      setState(() {
        _drag = _Drag(
          kind: hit.onEdge ? _DragKind.resize : _DragKind.move,
          anchor: hit.item.start,
          start: hit.item.start,
          end: hit.item.end,
          item: hit.item,
          dayIndex: index,
        );
      });
      return;
    }
    if (widget.onCreate == null) return;
    final at = _metrics.timeAt(local.dy, _dayAt(index), step: widget.step);
    setState(() {
      _drag = _Drag(
        kind: _DragKind.create,
        anchor: at,
        start: at,
        end: at.add(widget.step),
        dayIndex: index,
      );
    });
  }

  void _updateDrag(Offset local, double columnWidth) {
    final drag = _drag;
    if (drag == null) return;
    final index = _dayIndexAt(local.dx, columnWidth);
    drag.moved = true;
    setState(() {
      switch (drag.kind) {
        case _DragKind.create:
          // A sweep stays in the column it began in: the anchor is a time on
          // that day, and pairing it with a time read off another one produces
          // a span across midnight that the grid cannot draw and the editor
          // would not have been asked for.
          final at = _metrics.timeAt(
            local.dy,
            _dayAt(drag.dayIndex),
            step: widget.step,
          );
          // Upwards is a span too — the anchor is where the finger went down,
          // not whichever end is earlier.
          drag.start = at.isBefore(drag.anchor) ? at : drag.anchor;
          drag.end = at.isBefore(drag.anchor) ? drag.anchor : at;
          if (!drag.end.isAfter(drag.start)) {
            drag.end = drag.start.add(widget.step);
          }
        case _DragKind.move:
          final at = _metrics.timeAt(
            local.dy,
            _dayAt(index),
            step: widget.step,
          );
          final length = drag.item!.duration;
          drag.start = at;
          drag.end = at.add(length);
          drag.dayIndex = index;
        case _DragKind.resize:
          // The start stays put; only the end follows, and never past it.
          final at = _metrics.timeAt(
            local.dy,
            _dayAt(drag.dayIndex),
            step: widget.step,
          );
          drag.end = at.isAfter(drag.start) ? at : drag.start.add(widget.step);
      }
    });
  }

  void _endDrag() {
    final drag = _drag;
    setState(() => _drag = null);
    if (drag == null) return;
    if (!drag.end.isAfter(drag.start)) return;
    if (drag.kind == _DragKind.create) {
      // A press that never moved said *where*, not *how long* — the same thing
      // a tap says, and it gets the same answer. Without this the two gestures
      // would disagree by three quarters of an hour for no reason a reader
      // could name.
      widget.onCreate?.call(drag.moved ? drag.span : _spanAt(drag.anchor));
    } else {
      widget.onMoved?.call(drag.item!, drag.span);
    }
  }

  /// The pointer went away without finishing. The preview goes with it, and
  /// nothing is created — a cancelled gesture is not a smaller request.
  void _cancelDrag() {
    if (_drag == null) return;
    setState(() => _drag = null);
  }

  /// What a gesture that only named a moment asks for.
  TimeGridSpan _spanAt(DateTime at) =>
      (start: at, end: at.add(widget.newEntryLength));

  /// One tap opens the block under it; two on empty canvas start an entry.
  ///
  /// Two, not one. A single tap on empty canvas is the easiest gesture on the
  /// grid to make by accident — scrolling, dismissing something, putting the
  /// window in front — and an editor that opens by itself reads as a bug rather
  /// than as an offer. A double click is what a calendar has meant by "new
  /// entry here" for thirty years, and it is the only create gesture a mouse
  /// gets for free: pressing and holding half a second is something nobody
  /// does, which is what left the web with no way to create at all.
  ///
  /// One [SerialTapGestureRecognizer] rather than a tap and a double tap side
  /// by side, and that is the load-bearing part. Two recognizers in one arena
  /// make *every* tap wait out the double-tap window before it fires — three
  /// hundred milliseconds added to opening an entry, on every entry, to pay for
  /// a gesture used once an hour. This one reports each tap of the series as it
  /// happens and tells you which one it was.
  void _onSerialTapUp(SerialTapUpDetails details, double columnWidth) {
    final local = details.localPosition;
    final hit = _hitTest(local, columnWidth);
    if (hit != null) {
      // The second click of a double click on a block is the same block again;
      // opening it twice would stack two editors on one entry.
      if (details.count == 1) widget.onTap?.call(hit.item);
      return;
    }
    if (details.count != 2 || widget.onCreate == null) return;
    final index = _dayIndexAt(local.dx, columnWidth);
    widget.onCreate!.call(
      _spanAt(_metrics.timeAt(local.dy, _dayAt(index), step: widget.step)),
    );
  }

  // --- build ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth - kTimeGridGutter;
        final columnWidth = _columnWidth(available);
        final canvasWidth = columnWidth * widget.days.length;
        _scheduleInitialScroll();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: _headerHeight + _bandHeight,
              child: Row(
                children: [
                  SizedBox(width: kTimeGridGutter, child: _bandLabels()),
                  Expanded(
                    child: SingleChildScrollView(
                      controller: _hHeader,
                      scrollDirection: Axis.horizontal,
                      // Driven by the body, never by itself: two scrollables
                      // that both accept input fight over the same fling.
                      physics: const NeverScrollableScrollPhysics(),
                      child: SizedBox(
                        width: canvasWidth,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (widget.showHeadings)
                              SizedBox(
                                height: _headerHeight,
                                child: Row(
                                  children: [
                                    for (final day in widget.days)
                                      SizedBox(
                                        width: columnWidth,
                                        child: _DayHeading(
                                          day: day,
                                          today: _isToday(day),
                                          glyph: _glyphFor(day),
                                          onMenu: widget.onDayMenu,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            for (final layer in _bandLayers)
                              _BandRows(
                                layer: layer,
                                days: widget.days,
                                columnWidth: columnWidth,
                                rows: _bandRows(layer),
                                itemsOn: (day) => _itemsOn(layer, day),
                                onTap: widget.onTap,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, thickness: 1, color: AppColors.hairline),
            Expanded(
              child: SingleChildScrollView(
                controller: _vertical,
                child: SizedBox(
                  height: _metrics.canvasHeight,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: kTimeGridGutter,
                        child: _HourAxis(metrics: _metrics),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          controller: _hBody,
                          scrollDirection: Axis.horizontal,
                          // A canvas that already fits must not take the drag.
                          // A single day inside a horizontal pager is exactly
                          // that, and a scroller with nowhere to go still wins
                          // the gesture arena against its parent — which would
                          // eat the swipe to the next day.
                          // Half a point of slack, because the width is
                          // arrived at by dividing and multiplying back:
                          // `(available / 7) * 7` can exceed `available` by an
                          // ulp, and an exact compare would leave live physics
                          // on a canvas with a scroll extent of 1e-13.
                          physics: canvasWidth <= available + 0.5
                              ? const NeverScrollableScrollPhysics()
                              : null,
                          child: SizedBox(
                            width: canvasWidth,
                            child: _canvas(columnWidth),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  void _scheduleInitialScroll() {
    if (_didInitialScroll) return;
    _didInitialScroll = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_vertical.hasClients) return;
      // A little above the hour, not exactly on it: the axis writes each label
      // seven pixels above its line, so landing on the line cuts the label the
      // grid opened on in half.
      final target =
          (widget.initialScrollHour - _metrics.firstHour) *
              _metrics.hourExtent -
          10;
      _vertical.jumpTo(target.clamp(0.0, _vertical.position.maxScrollExtent));
    });
  }

  /// What the day headings occupy — nothing when the page writes them itself.
  ///
  /// [kTimeGridHeader] at the reader's text size, and taller as the text
  /// grows: the weekday and the date are text, and at 200 % they need about
  /// a line more than the fixed height gave them.
  double get _headerHeight {
    if (!widget.showHeadings) return 0;
    final scaler = MediaQuery.textScalerOf(context);
    // What the two lines grow by past their size at 100 %; nothing at 100 %.
    final weekday = (scaler.scale(AppType.caption) - AppType.caption) * 1.3;
    final date = _dateDisc(scaler) - 26;
    return (kTimeGridHeader + weekday + date).ceilToDouble();
  }

  Widget _bandLabels() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(height: _headerHeight),
      for (final layer in _bandLayers)
        SizedBox(
          height: _bandRows(layer) * kTimeGridBandRow,
          child: Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Align(
              alignment: AlignmentDirectional.topEnd,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                // The gutter is narrower than most words for "untimed". A band
                // of two rows or more has the height to wrap it, so "Ohne
                // Uhrzeit" reads whole there; a single row ellipsises and the
                // tooltip carries the rest.
                child: Tooltip(
                  message: layer.label ?? '',
                  child: Text(
                    layer.label ?? '',
                    maxLines: _bandRows(layer) > 1 ? 2 : 1,
                    textAlign: TextAlign.end,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppType.caption,
                      color: AppColors.inkFaint,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );

  Widget _canvas(double columnWidth) {
    final drag = _drag;
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      // Three recognizers, because a finger and a mouse are not the same
      // instrument and the same gesture is wrong for both.
      //
      // A **tap** opens what is under it, and a **double tap** on empty canvas
      // starts an entry there — both from one serial recognizer, so neither
      // waits on the other. See [_onSerialTapUp].
      //
      // A **long press, then drag** is the sweep on touch. Not a plain pan: a
      // pan started by a finger inside a scroll view never wins the arena (its
      // slop is twice the scrollable's), so drag-to-create would scroll the
      // grid instead. Holding first also keeps a stray finger from rewriting an
      // entry by brushing past it.
      //
      // A **plain pan, for pointing devices only**, is that same sweep with a
      // mouse or a stylus — where holding still for half a second before
      // dragging is a gesture nobody performs, and the web was consequently
      // left with no way to sweep at all. A precise pointer has a one-pixel
      // slop, so this wins the arena against the scrollables around it the way
      // a finger's pan cannot. Trackpads are deliberately excluded: a two-finger
      // scroll arrives as a pan-zoom event, and accepting it here would sweep
      // out an entry every time somebody scrolled the day.
      gestures: <Type, GestureRecognizerFactory>{
        SerialTapGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<SerialTapGestureRecognizer>(
              SerialTapGestureRecognizer.new,
              (recognizer) {
                recognizer.onSerialTapUp = (details) {
                  _onSerialTapUp(details, columnWidth);
                };
              },
            ),
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              LongPressGestureRecognizer.new,
              (recognizer) {
                // Block bodies, not arrows: an `=>` inside a cascade swallows
                // the `..` that follows it, and the next assignment silently
                // becomes a cascade on the *result* of this callback.
                recognizer.onLongPressStart = (details) {
                  _beginDrag(details.localPosition, columnWidth);
                };
                recognizer.onLongPressMoveUpdate = (details) {
                  _updateDrag(details.localPosition, columnWidth);
                };
                recognizer.onLongPressEnd = (_) => _endDrag();
                recognizer.onLongPressCancel = _cancelDrag;
              },
            ),
        PanGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<PanGestureRecognizer>(
              () => PanGestureRecognizer(
                supportedDevices: const {
                  PointerDeviceKind.mouse,
                  PointerDeviceKind.stylus,
                  PointerDeviceKind.invertedStylus,
                },
              ),
              (recognizer) {
                // Where the pointer went *down*, not where the drag was
                // recognised. The default reports the latter, so a drag begun
                // on a block and pulled downwards hit-tests a point already
                // past it — and moving an entry silently created a new one an
                // hour below instead.
                recognizer.dragStartBehavior = DragStartBehavior.down;
                recognizer.onStart = (details) {
                  _beginDrag(details.localPosition, columnWidth);
                };
                recognizer.onUpdate = (details) {
                  _updateDrag(details.localPosition, columnWidth);
                };
                recognizer.onEnd = (_) => _endDrag();
                recognizer.onCancel = _cancelDrag;
              },
            ),
      },
      child: Stack(
        children: [
          // Its own layer: the vertical viewport marks its child for paint on
          // every scroll offset, and without a boundary that re-records every
          // line, wash and block instead of moving a layer that is already
          // rasterised.
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                isComplex: true,
                willChange: false,
                painter: _GridPainter(
                  days: widget.days,
                  metrics: _metrics,
                  columnWidth: columnWidth,
                  now: _nowOnGrid(),
                  lineColor: AppColors.hairline,
                  hourColor: AppColors.hairline2,
                  weekendColor: AppColors.recess,
                  nowColor: AppColors.accentStrong,
                  washes: [
                    for (final layer in _washLayers)
                      for (final item in layer.items)
                        (
                          day: DateTime(
                            item.start.year,
                            item.start.month,
                            item.start.day,
                          ),
                          color: _washColor(item.tint ?? layer.tint),
                          hatched: layer.hatched,
                        ),
                  ],
                ),
              ),
            ),
          ),
          for (final placed in _placedBlocks(columnWidth))
            Positioned.fromRect(
              rect: placed.rect,
              // Each block its own layer. The painter's boundary retains the
              // lines and washes; without one here the blocks — a decoration and
              // a paragraph or two each — are still re-recorded on every scroll
              // frame, and at a hundred-odd entries they are the larger half.
              child: RepaintBoundary(
                // A button to assistive technology, named by its words: the
                // grid takes taps by hit-testing the canvas, which a screen
                // reader cannot reach.
                child: Semantics(
                  button: widget.onTap != null,
                  onTap: widget.onTap == null
                      ? null
                      : () => widget.onTap!(placed.slot.item),
                  child: _Block(
                    item: placed.slot.item,
                    tint: placed.tint,
                    dashed: placed.dashed,
                    edge: placed.edge,
                    glyphs: placed.glyphs,
                    dimmed: drag?.item?.id == placed.slot.item.id,
                  ),
                ),
              ),
            ),
          if (drag != null) ..._dragPreview(drag, columnWidth),
        ],
      ),
    );
  }

  List<_Placed> _placedBlocks(double columnWidth) {
    // A record, not a hash: records compare structurally, and a hash is a
    // fingerprint — a collision would hand back a stale placement while
    // `_hitTest`, which is not memoised, kept computing the real one. The two
    // would then disagree, and a tap would land on a block nobody can see.
    //
    // Spans rather than counts, so an edit that keeps the number of items — a
    // block dragged an hour, which is the common case — is a different key. A
    // few hundred hashCodes per build buys away an invariant the caller would
    // otherwise have to know about.
    final key = (
      columnWidth,
      _metrics.hourExtent,
      _metrics.firstHour,
      _metrics.lastHour,
      Object.hashAll(widget.days),
      Object.hashAll([
        for (final layer in widget.layers) ...[
          layer.id,
          layer.placement,
          layer.tint,
          layer.dashed,
          layer.edge,
          layer.glyph,
          for (final item in layer.items) ...[
            item.id,
            item.start,
            item.end,
            item.tint,
            item.glyph,
          ],
        ],
      ]),
    );
    final cached = _placed;
    if (cached != null && _placedKey == key) return cached;
    final placed = <_Placed>[];
    for (final layer in _blockLayers) {
      for (var index = 0; index < widget.days.length; index++) {
        for (final slot in _packedOn(layer, _dayAt(index))) {
          placed.add((
            slot: slot,
            rect: _rectOf(slot, index, columnWidth),
            tint: slot.item.tint ?? layer.tint ?? AppColors.accent,
            dashed: layer.dashed,
            edge: layer.edge,
            glyphs: [?layer.glyph, ?slot.item.glyph],
          ));
        }
      }
    }
    _placed = placed;
    _placedKey = key;
    return placed;
  }

  @override
  void didUpdateWidget(TimeGrid old) {
    super.didUpdateWidget(old);
    // The key above counts items rather than comparing them, which is cheap and
    // catches everything except an edit that keeps the count. A new layer list
    // is the signal for that, and it is the one the caller always gives.
    if (!identical(old.layers, widget.layers) ||
        !identical(old.days, widget.days)) {
      _placed = null;
      _bandRowCounts = null;
    }
    if (old.scrollKey != widget.scrollKey) _didInitialScroll = false;
  }

  List<Widget> _dragPreview(_Drag drag, double columnWidth) {
    final day = _dayAt(drag.dayIndex);
    final top = _metrics.offsetOf(drag.start, day);
    final bottom = _metrics.offsetOf(drag.end, day);
    return [
      Positioned.fromRect(
        rect: Rect.fromLTRB(
          drag.dayIndex * columnWidth + kTimeGridColumnGutter,
          top,
          (drag.dayIndex + 1) * columnWidth - kTimeGridColumnGutter,
          math.max(bottom, top + kTimeGridBlockMinHeight),
        ),
        child: _DragPreview(
          label: _spanLabel(context, drag.start, drag.end),
          tint: drag.kind == _DragKind.create ? widget.createTint : null,
        ),
      ),
    ];
  }

  /// Where the "now" line goes, to the minute.
  ///
  /// Truncated on purpose. `DateTime.now()` is microsecond-resolution, so an
  /// untruncated value differs on every single build — and it is compared in
  /// [_GridPainter.shouldRepaint], which therefore never returned false and
  /// re-recorded the whole canvas on every frame of every drag. At the grid's
  /// zoom the line moves one pixel a minute; anything finer is a repaint for a
  /// difference nobody can see.
  DateTime? _nowOnGrid() {
    final now = widget.now ?? DateTime.now();
    if (!widget.days.any((day) => _sameDay(now, day))) return null;
    return DateTime(now.year, now.month, now.day, now.hour, now.minute);
  }

  bool _isToday(DateTime day) => _sameDay(widget.now ?? DateTime.now(), day);
}

String _spanLabel(BuildContext context, DateTime start, DateTime end) {
  final localizations = MaterialLocalizations.of(context);
  final use24 = MediaQuery.alwaysUse24HourFormatOf(context);
  return '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(start), alwaysUse24HourFormat: use24)}'
      ' – '
      '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(end), alwaysUse24HourFormat: use24)}';
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

// ─────────────────────────────── parts ────────────────────────────────────

class _DayHeading extends StatelessWidget {
  const _DayHeading({
    required this.day,
    required this.today,
    this.glyph,
    this.onMenu,
  });

  final DateTime day;
  final bool today;

  /// See [TimeGrid.onDayMenu].
  final void Function(DateTime day, Rect anchor)? onMenu;

  /// What a background layer says about this day — a lock, a holiday. Beside the
  /// date rather than under it, so the column keeps its height.
  final IconData? glyph;

  void _menu(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    onMenu?.call(day, box.localToGlobal(Offset.zero) & box.size);
  }

  @override
  Widget build(BuildContext context) {
    final heading = _heading(context);
    if (onMenu == null) return heading;
    // The menu hangs off a long press, which a screen reader exposes as an
    // action of its own; the hint says what that action opens.
    return Semantics(
      onLongPressHint: context.t('time.calendar.dayActions'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: () => _menu(context),
        onSecondaryTap: () => _menu(context),
        child: heading,
      ),
    );
  }

  Widget _heading(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          localizations.narrowWeekdays[day.weekday % 7],
          style: TextStyle(
            fontSize: AppType.caption,
            fontWeight: FontWeight.w600,
            color: today ? AppColors.accentInk : AppColors.inkFaint,
          ),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: _dateDisc(MediaQuery.textScalerOf(context)),
              height: _dateDisc(MediaQuery.textScalerOf(context)),
              alignment: Alignment.center,
              decoration: today
                  ? BoxDecoration(
                      color: AppColors.accentSoft,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.accentLine),
                    )
                  : null,
              child: Text(
                '${day.day}',
                style: TextStyle(
                  fontSize: AppType.label,
                  fontWeight: FontWeight.w600,
                  color: today ? AppColors.accentInk : AppColors.ink,
                ),
              ),
            ),
            if (glyph != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 1),
                child: Icon(glyph, size: 11, color: AppColors.inkFaint),
              ),
          ],
        ),
      ],
    );
  }
}

/// How wide and tall the date's disc is: 26 at 100 %, growing with the text
/// so a two-digit date at 200 % stays whole and today's disc stays round.
double _dateDisc(TextScaler scaler) =>
    math.max(26.0, scaler.scale(AppType.label) * 1.3 + 6).ceilToDouble();

class _HourAxis extends StatelessWidget {
  const _HourAxis({required this.metrics});

  final TimeGridMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final use24 = MediaQuery.alwaysUse24HourFormatOf(context);
    return Stack(
      children: [
        for (var hour = metrics.firstHour + 1; hour < metrics.lastHour; hour++)
          Positioned(
            top: (hour - metrics.firstHour) * metrics.hourExtent - 7,
            // Both edges, so a long label ("10:00 AM") shrinks to the gutter
            // instead of running out of its leading edge and being cut there.
            left: 2,
            right: 6,
            child: Align(
              // Right, like the `right:` edge it replaces.
              alignment: Alignment.centerRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  localizations.formatTimeOfDay(
                    TimeOfDay(hour: hour, minute: 0),
                    alwaysUse24HourFormat: use24,
                  ),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: AppType.caption,
                    color: AppColors.inkFaint,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The all-day strip: one row per item a day holds, up to the ceiling.
///
/// A day with four untimed entries needs four rows, not four chips stacked in
/// the same place — which is what one row per *layer* drew, and it read as a
/// single entry with the others invisible underneath it. The strip is as tall
/// as the busiest day in the window, so the days line up and a reader can count
/// them across.
class _BandRows extends StatelessWidget {
  const _BandRows({
    required this.layer,
    required this.days,
    required this.columnWidth,
    required this.rows,
    required this.itemsOn,
    this.onTap,
  });

  final TimeGridLayer layer;
  final List<DateTime> days;
  final double columnWidth;
  final int rows;

  /// The same filter the row count was worked out from — passed in rather than
  /// reimplemented, because two answers to "which items does this column hold"
  /// is exactly how the strip came to reserve rows it never filled.
  final Iterable<TimeGridItem> Function(DateTime day) itemsOn;

  final void Function(TimeGridItem)? onTap;

  @override
  Widget build(BuildContext context) {
    final tint = layer.tint ?? AppColors.accent;
    return SizedBox(
      height: rows * kTimeGridBandRow,
      child: Stack(
        children: [
          for (var index = 0; index < days.length; index++)
            ..._chipsFor(index, tint),
        ],
      ),
    );
  }

  Iterable<Widget> _chipsFor(int index, Color tint) sync* {
    // Every column the item covers, which is what `TimeGridPlacement.band`
    // promises — an absence spanning a week is one item and belongs in all seven
    // of them. The row *count* is worked out the same way, and the two used to
    // disagree: rows were reserved across the week for a chip drawn in one
    // column, leaving blank strips beside it.
    final onDay = itemsOn(days[index]).toList();
    // The last row is given over to a count when there are more than fit, so
    // the number on screen is never a lie about how much is there.
    final shown = onDay.length > rows ? rows - 1 : onDay.length;
    for (var row = 0; row < shown; row++) {
      yield _positioned(index, row, _chip(onDay[row], tint));
    }
    if (onDay.length > shown) {
      yield _positioned(
        index,
        shown,
        _MoreChip(
          onDay: onDay,
          hidden: onDay.length - shown,
          tint: tint,
          onTap: onTap,
        ),
      );
    }
  }

  Widget _positioned(int index, int row, Widget child) => Positioned(
    left: index * columnWidth + kTimeGridColumnGutter,
    // The whole row, so a tappable chip can take its insets into the hit
    // area; the chip draws itself inside them (see [_bandSlot]).
    top: row * kTimeGridBandRow,
    width: columnWidth - 2 * kTimeGridColumnGutter,
    height: kTimeGridBandRow,
    child: child,
  );

  Widget _chip(TimeGridItem item, Color tint) {
    final pill = Tooltip(
      message: item.title,
      // The title is already the chip's text; read once, not twice.
      excludeFromSemantics: true,
      child: _bandPill(
        (item.tint ?? tint).withValues(alpha: 0.22),
        item.title,
        AppColors.ink,
      ),
    );
    return _bandSlot(
      onTap: onTap == null ? null : () => onTap!(item),
      pill: pill,
    );
  }
}

/// One chip in the band strip: a rounded slab of tint with a line of text.
Widget _bandPill(Color background, String label, Color ink) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 6),
  alignment: AlignmentDirectional.centerStart,
  decoration: BoxDecoration(
    color: background,
    borderRadius: BorderRadius.circular(5),
  ),
  child: Text(
    label,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(fontSize: AppType.caption, color: ink),
  ),
);

/// The count at the foot of a column, and the way to what it stands for.
///
/// It used to be a label and nothing else: the strip said a day held two more
/// entries and offered no way at all to reach them — on any window size, since
/// the ceiling is on rows rather than on width. A popover on the pill is the
/// same gesture the module's other counts and menus answer with, and it costs
/// the strip no height.
///
/// A widget of its own so the rows are built when somebody asks for them. The
/// band is rebuilt on every pointer sample of a drag on the canvas below, and
/// the menu's list is as long as the day: assembled in `build`, a day of forty
/// untimed entries would allocate two hundred objects a frame for a popover
/// nobody has opened. That is the same churn the grid's memos keep out of a
/// drag, in a corner they do not cover.
class _MoreChip extends StatelessWidget {
  const _MoreChip({
    required this.onDay,
    required this.hidden,
    required this.tint,
    this.onTap,
  });

  /// The whole day, not the hidden tail: what a reader wants after tapping
  /// "+2" is the day, not a remainder they then have to reconcile against the
  /// two chips above.
  final List<TimeGridItem> onDay;
  final int hidden;
  final Color tint;
  final void Function(TimeGridItem)? onTap;

  Future<void> _open(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    // Attached as well as sized: a menu asked for as the page is being popped
    // would otherwise be anchored to a box that has left the tree.
    if (box == null || !box.attached || !box.hasSize) return;
    final chosen = await showGlassMenu<String>(
      context: context,
      anchorRect: box.localToGlobal(Offset.zero) & box.size,
      width: 260,
      // A list of things, not a choice with one in force — nothing is ticked.
      value: '',
      items: [
        for (final item in onDay)
          GlassMenuItem(
            value: item.id,
            label: item.title,
            leading: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: (item.tint ?? tint).withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
      ],
    );
    final open = onTap;
    if (chosen == null || open == null) return;
    for (final item in onDay) {
      if (item.id == chosen) {
        open(item);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pill = _bandPill(
      tint.withValues(alpha: 0.12),
      '+$hidden',
      AppColors.inkSoft,
    );
    // A layer nobody can open is a layer whose count has nothing to show: the
    // chips beside it are inert for the same reason, and a popover whose every
    // row silently does nothing is worse than no popover.
    return _bandSlot(
      onTap: onTap == null ? null : () => unawaited(_open(context)),
      pill: pill,
    );
  }
}

/// One chip in its band row.
///
/// The chip is drawn inside the row's insets — the row's own inset, which is
/// not the column's: the same number, answering a different question. A
/// tappable chip takes those insets into its hit area, so the target is the
/// full 26-point row while the chip still looks 20 points tall; it is a button
/// to assistive technology, named by its text, and its ink shows through the
/// chip's translucent tint when pressed or hovered.
Widget _bandSlot({required VoidCallback? onTap, required Widget pill}) {
  const inset = EdgeInsets.symmetric(vertical: 3);
  if (onTap == null) return Padding(padding: inset, child: pill);
  return Semantics(
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: inset,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(5),
            child: pill,
          ),
        ),
      ),
    ),
  );
}

class _Block extends StatelessWidget {
  const _Block({
    required this.item,
    required this.tint,
    this.dimmed = false,
    this.dashed = false,
    this.edge = true,
    this.glyphs = const [],
  });

  final TimeGridItem item;
  final Color tint;

  /// See [TimeGridLayer.edge].
  final bool edge;

  /// The layer's mark and the item's own, drawn in the top trailing corner;
  /// see [TimeGridLayer.glyph] and [TimeGridItem.glyph].
  final List<IconData> glyphs;

  /// A suggestion rather than recorded time; see [TimeGridLayer.dashed].
  final bool dashed;

  /// The block a drag has picked up: still in its old place, but plainly not
  /// the thing being moved.
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final body = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 6,
        vertical: kTimeGridBlockPadV,
      ),
      decoration: dashed
          ? BoxDecoration(
              color: tint.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(6),
            )
          : edge
          ? BoxDecoration(
              color: tint.withValues(alpha: 0.20),
              borderRadius: BorderRadius.circular(6),
              border: Border(left: BorderSide(color: tint, width: 2.5)),
            )
          // Without the edge the tint is the fill itself (a pastel the caller
          // chose for its contrast with the ink), held apart from its
          // neighbours by a hairline rather than by colour.
          : BoxDecoration(
              color: tint,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: AppColors.hairline),
            ),
      // What fits, decided from the height the block was actually given.
      // A quarter-hour entry is fifteen points tall; two lines of text are
      // thirty-two, and the difference used to be painted as a striped bar
      // across the entry. The title is always shown — a block with no words
      // in it is not worth drawing — and the second line only where there is
      // room for a whole one.
      child: LayoutBuilder(
        builder: (context, constraints) {
          final room = constraints.maxHeight;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppType.caption,
                        // Explicit, so the line box is the number the geometry
                        // above reserves rather than whatever the font asks for.
                        height: kTimeGridBlockTitleLine / AppType.caption,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  // Decorative: the title and the line under it say the same
                  // thing in words, which is what a screen reader is given.
                  for (final glyph in glyphs)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 2),
                      child: ExcludeSemantics(
                        child: Icon(
                          glyph,
                          size: _kBlockGlyph,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                ],
              ),
              if (item.subtitle != null &&
                  room >= _kBlockTwoLines - 2 * kTimeGridBlockPadV)
                Text(
                  item.subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.caption,
                    height: kTimeGridBlockSubLine / AppType.caption,
                    color: AppColors.inkSoft,
                  ),
                ),
            ],
          );
        },
      ),
    );
    return Opacity(
      opacity: dimmed ? 0.35 : 1,
      child: dashed
          ? CustomPaint(
              foregroundPainter: DashedOutline(color: tint),
              child: body,
            )
          : body,
    );
  }
}

/// Size of a block's glyph: the cap height of its title, so a mark never
/// makes the first line taller than the geometry reserves for it.
const double _kBlockGlyph = 11;

class _DragPreview extends StatelessWidget {
  const _DragPreview({required this.label, this.tint});

  final String label;

  /// See [TimeGrid.createTint]: filled with it, no coloured edge.
  final Color? tint;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    decoration: BoxDecoration(
      // In the tint, the block's own pastel with the hairline every block
      // without an edge has: the block that will be there, not a selection.
      color: tint ?? AppColors.accentSoft,
      borderRadius: BorderRadius.circular(6),
      border: tint == null
          ? Border.all(color: AppColors.accentStrong, width: 1.5)
          : Border.all(color: AppColors.hairline),
    ),
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: AppType.caption,
        // The preview is drawn in the same rect a block gets, down to the same
        // floor, so its line has to fit in the same box.
        height: kTimeGridBlockTitleLine / AppType.caption,
        fontWeight: FontWeight.w600,
        color: tint == null ? AppColors.accentInk : AppColors.ink,
      ),
    ),
  );
}

class _GridPainter extends CustomPainter {
  const _GridPainter({
    required this.days,
    required this.metrics,
    required this.columnWidth,
    required this.lineColor,
    required this.hourColor,
    required this.weekendColor,
    required this.nowColor,
    required this.washes,
    this.now,
  });

  final List<DateTime> days;
  final TimeGridMetrics metrics;
  final double columnWidth;
  final Color lineColor;
  final Color hourColor;
  final Color weekendColor;
  final Color nowColor;
  final List<({DateTime day, Color color, bool hatched})> washes;
  final DateTime? now;

  @override
  void paint(Canvas canvas, Size size) {
    for (var index = 0; index < days.length; index++) {
      final day = days[index];
      final column = Rect.fromLTWH(
        index * columnWidth,
        0,
        columnWidth,
        size.height,
      );
      if (day.weekday == DateTime.saturday || day.weekday == DateTime.sunday) {
        canvas.drawRect(column, Paint()..color = weekendColor);
      }
      for (final wash in washes) {
        if (!_sameDay(wash.day, day)) continue;
        if (wash.hatched) {
          _hatch(canvas, column, wash.color);
        } else {
          canvas.drawRect(column, Paint()..color = wash.color);
        }
      }
    }

    final hourPaint = Paint()
      ..color = hourColor
      ..strokeWidth = 1;
    final halfPaint = Paint()
      ..color = hourColor.withValues(alpha: 0.4)
      ..strokeWidth = 1;
    for (var hour = 0; hour <= metrics.hourCount; hour++) {
      final y = hour * metrics.hourExtent;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), hourPaint);
      if (hour < metrics.hourCount && metrics.hourExtent >= 40) {
        final half = y + metrics.hourExtent / 2;
        canvas.drawLine(Offset(0, half), Offset(size.width, half), halfPaint);
      }
    }

    final columnPaint = Paint()
      ..color = lineColor
      ..strokeWidth = 1;
    for (var index = 1; index < days.length; index++) {
      final x = index * columnWidth;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), columnPaint);
    }

    final at = now;
    if (at != null) {
      final index = days.indexWhere((day) => _sameDay(day, at));
      if (index >= 0) {
        final y = metrics.offsetOf(at, days[index]);
        final paint = Paint()
          ..color = nowColor
          ..strokeWidth = 2;
        canvas.drawLine(
          Offset(index * columnWidth, y),
          Offset((index + 1) * columnWidth, y),
          paint,
        );
        canvas.drawCircle(
          Offset(index * columnWidth + 3, y),
          3.5,
          Paint()..color = nowColor,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) =>
      old.columnWidth != columnWidth ||
      old.metrics.hourExtent != metrics.hourExtent ||
      old.metrics.firstHour != metrics.firstHour ||
      old.metrics.lastHour != metrics.lastHour ||
      old.now != now ||
      old.lineColor != lineColor ||
      old.hourColor != hourColor ||
      old.weekendColor != weekendColor ||
      old.nowColor != nowColor ||
      // Element-wise, not by count: a wash that moves from Monday to Tuesday,
      // or changes colour, leaves the list exactly as long. That is the shape
      // stage 10's holidays and absences arrive in.
      !listEquals(old.washes, washes) ||
      !_sameDays(old.days, days);

  static bool _sameDays(List<DateTime> a, List<DateTime> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Diagonal hatching across [column], for a day that is claimed and not yet
  /// settled.
  ///
  /// Lines rather than a lighter rectangle: a wash is read as a state of the
  /// day, and this grid already spends two of them — the weekend and the freeze.
  /// A pattern is read as a qualification of one, which is what "asked for, not
  /// decided" is.
  static void _hatch(Canvas canvas, Rect column, Color color) {
    canvas.save();
    canvas.clipRect(column);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    // Bottom-left to top-right, every nine points: dense enough to read as a
    // texture at a glance, open enough that an entry drawn over it stays the
    // thing being read.
    //
    // One path rather than a draw call per line: a day column is as tall as the
    // whole grid, so a week of requested days came to a thousand stroked lines
    // on every repaint — and the grid repaints on the minute, for the line that
    // says where now is.
    const step = 9.0;
    final lines = Path();
    for (var x = column.left - column.height; x < column.right; x += step) {
      lines
        ..moveTo(x, column.bottom)
        ..lineTo(x + column.height, column.top);
    }
    canvas.drawPath(lines, paint);
    canvas.restore();
  }
}
