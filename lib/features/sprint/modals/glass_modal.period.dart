part of 'glass_modal.dart';

/// What a [GlassPeriod] is counted in: single days, whole months or whole
/// years.
enum GlassPeriodUnit { day, month, year }

/// A period picked in [showGlassPeriodPicker] (HP-18): one day, month or year,
/// or a run of them from [start] to [end], both inclusive. [start] and [end]
/// are the first day of their unit; [from] and [to] are the first and the last
/// day the period covers.
@immutable
class GlassPeriod {
  GlassPeriod({required this.unit, required DateTime start, DateTime? end})
    : start = _floor(unit, start),
      end = _floor(unit, end ?? start);

  final GlassPeriodUnit unit;
  final DateTime start;
  final DateTime end;

  /// The first day of the period.
  DateTime get from => start;

  /// The last day of the period.
  DateTime get to => switch (unit) {
    GlassPeriodUnit.day => end,
    GlassPeriodUnit.month => DateTime(end.year, end.month + 1, 0),
    GlassPeriodUnit.year => DateTime(end.year, 12, 31),
  };

  /// Whether the period is a single day, month or year.
  bool get isSingle => start == end;

  /// The period in words for [locale]: "12 Mar 2026", "Mar 2025 – Jun 2026",
  /// "2023 – 2026".
  String label(String locale) {
    String one(DateTime date, {bool short = false}) => switch (unit) {
      GlassPeriodUnit.day => DateFormat.yMMMd(locale).format(date),
      GlassPeriodUnit.month =>
        (short ? DateFormat.yMMM(locale) : DateFormat.yMMMM(locale)).format(
          date,
        ),
      GlassPeriodUnit.year => DateFormat.y(locale).format(date),
    };
    if (isSingle) return one(start);
    return '${one(start, short: true)} – ${one(end, short: true)}';
  }

  static DateTime _floor(GlassPeriodUnit unit, DateTime date) => switch (unit) {
    GlassPeriodUnit.day => DateTime(date.year, date.month, date.day),
    GlassPeriodUnit.month => DateTime(date.year, date.month),
    GlassPeriodUnit.year => DateTime(date.year),
  };

  @override
  bool operator ==(Object other) =>
      other is GlassPeriod &&
      other.unit == unit &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(unit, start, end);
}

/// Asks for a period (HP-18): a day, a month or a year, or a run of any of
/// them — one tap picks one, a second tap picks the end. A segmented control
/// on top switches between days, months and years, and carries the selection
/// over. Nothing before [firstDate] or after [lastDate] can be picked.
///
/// A card at every width, like the date-range picker it grows out of: a
/// question that fits in one panel, not a form. Resolves to the period, or
/// null when dismissed.
Future<GlassPeriod?> showGlassPeriodPicker(
  BuildContext context, {
  required DateTime firstDate,
  required DateTime lastDate,
  required String title,
  GlassPeriod? initial,
}) {
  return showGlassModal<GlassPeriod>(
    context,
    adaptive: false,
    width: 400,
    builder: (modalContext) => _GlassPeriodPicker(
      firstDate: DateUtils.dateOnly(firstDate),
      lastDate: DateUtils.dateOnly(lastDate),
      initial: initial,
      title: title,
    ),
  );
}

class _GlassPeriodPicker extends StatefulWidget {
  const _GlassPeriodPicker({
    required this.firstDate,
    required this.lastDate,
    required this.initial,
    required this.title,
  });

  final DateTime firstDate;
  final DateTime lastDate;
  final GlassPeriod? initial;
  final String title;

  @override
  State<_GlassPeriodPicker> createState() => _GlassPeriodPickerState();
}

class _GlassPeriodPickerState extends State<_GlassPeriodPicker> {
  late GlassPeriodUnit _unit = widget.initial?.unit ?? GlassPeriodUnit.day;
  late DateTime? _start = widget.initial?.start;
  late DateTime? _end = widget.initial?.end;

  /// Changes what is counted in, keeping the picked period as near as the new
  /// unit allows: 3 to 17 March becomes March, March to June becomes 1 March
  /// to 30 June, never past the last date.
  void _switchUnit(GlassPeriodUnit unit) {
    if (unit == _unit) return;
    setState(() {
      final start = _start;
      final end = _end;
      if (start != null) {
        // The last day the old selection covers, floored to the new unit.
        final last = end == null
            ? null
            : GlassPeriod(unit: _unit, start: start, end: end).to;
        final capped = last != null && last.isAfter(widget.lastDate)
            ? widget.lastDate
            : last;
        _start = GlassPeriod(unit: unit, start: start).start;
        _end = capped == null
            ? null
            : GlassPeriod(unit: unit, start: capped).start;
      }
      _unit = unit;
    });
  }

  void _onTap(DateTime value) {
    final (start, end) = _nextRangeTap(_start, _end, value);
    setState(() {
      _start = start;
      _end = end;
    });
  }

  String _subtitle(BuildContext context) {
    final start = _start;
    if (start == null) return context.t('period.prompt');
    final locale = Localizations.localeOf(context).toString();
    final picked = GlassPeriod(unit: _unit, start: start, end: _end);
    if (_end == null) {
      return '${picked.label(locale)}  ·  ${context.t('period.pickEnd')}';
    }
    return picked.label(locale);
  }

  @override
  Widget build(BuildContext context) {
    final start = _start;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlassModalHeader(
          icon: LucideIcons.calendarRange,
          title: widget.title,
          subtitle: _subtitle(context),
          subtitleMaxLines: 2,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
          child: GlassSegmented(
            labels: [
              for (final unit in GlassPeriodUnit.values)
                context.t('period.unit.${unit.name}'),
            ],
            selected: _unit.index,
            onChanged: (index) => _switchUnit(GlassPeriodUnit.values[index]),
          ),
        ),
        Flexible(
          child: switch (_unit) {
            GlassPeriodUnit.day => _DayRangeCalendar(
              key: const ValueKey('period-days'),
              firstDate: widget.firstDate,
              lastDate: widget.lastDate,
              start: _start,
              end: _end,
              onTap: _onTap,
            ),
            GlassPeriodUnit.month || GlassPeriodUnit.year => _UnitGrid(
              key: ValueKey('period-${_unit.name}'),
              unit: _unit,
              firstDate: widget.firstDate,
              lastDate: widget.lastDate,
              start: _start,
              end: _end,
              onTap: _onTap,
            ),
          },
        ),
        GlassModalFooter(
          confirmLabel: context.t('period.apply'),
          confirmIcon: LucideIcons.check,
          onConfirm: start == null
              ? null
              : () => Navigator.of(
                  context,
                ).pop(GlassPeriod(unit: _unit, start: start, end: _end)),
        ),
      ],
    );
  }
}

/// Twelve months of one year, or twelve years, as a grid of three columns to
/// pick from, with arrows to the year or the twelve years before and after.
class _UnitGrid extends StatefulWidget {
  const _UnitGrid({
    super.key,
    required this.unit,
    required this.firstDate,
    required this.lastDate,
    required this.start,
    required this.end,
    required this.onTap,
  });

  /// [GlassPeriodUnit.month] or [GlassPeriodUnit.year].
  final GlassPeriodUnit unit;
  final DateTime firstDate;
  final DateTime lastDate;
  final DateTime? start;
  final DateTime? end;
  final ValueChanged<DateTime> onTap;

  @override
  State<_UnitGrid> createState() => _UnitGridState();
}

class _UnitGridState extends State<_UnitGrid> {
  /// The year shown (months), or the last year of the page shown (years).
  late int _page = _initialPage();

  bool get _months => widget.unit == GlassPeriodUnit.month;

  int _initialPage() {
    final anchor = (widget.end ?? widget.start ?? widget.lastDate).year;
    final year = anchor.clamp(widget.firstDate.year, widget.lastDate.year);
    if (_months) return year;
    // Pages of twelve that end on the last year, so the current one is on
    // the first page a reader sees.
    final back = (widget.lastDate.year - year) ~/ 12;
    return widget.lastDate.year - back * 12;
  }

  List<DateTime> get _cells => _months
      ? [for (var m = 1; m <= 12; m++) DateTime(_page, m)]
      : [for (var y = _page - 11; y <= _page; y++) DateTime(y)];

  bool get _canGoBack => _months
      ? _page > widget.firstDate.year
      : _page - 11 > widget.firstDate.year;

  bool get _canGoForward => _page < widget.lastDate.year;

  void _turn(int direction) =>
      setState(() => _page += direction * (_months ? 1 : 12));

  bool _disabled(DateTime cell) {
    final last = _months
        ? DateTime(cell.year, cell.month + 1, 0)
        : DateTime(cell.year, 12, 31);
    return last.isBefore(widget.firstDate) || cell.isAfter(widget.lastDate);
  }

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final now = DateTime.now();
    final current = _months
        ? DateTime(now.year, now.month)
        : DateTime(now.year);
    final heading = _months
        ? DateFormat.y(locale).format(DateTime(_page))
        : '${_page - 11} – $_page';
    final cells = _cells;
    final start = widget.start;
    final end = widget.end;
    final hasRange = start != null && end != null && start != end;
    // Scrolls when a short window leaves it less than its four rows.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _PageArrow(
                icon: LucideIcons.chevronLeft,
                label: context.t(
                  _months ? 'period.previousYear' : 'period.previousYears',
                ),
                onTap: _canGoBack ? () => _turn(-1) : null,
              ),
              Expanded(
                child: Text(
                  heading,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: AppTheme.fontBrand,
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              _PageArrow(
                icon: LucideIcons.chevronRight,
                label: context.t(
                  _months ? 'period.nextYear' : 'period.nextYears',
                ),
                onTap: _canGoForward ? () => _turn(1) : null,
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (var row = 0; row < 4; row++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  for (var col = 0; col < 3; col++) ...[
                    if (col > 0) const SizedBox(width: 6),
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          final cell = cells[row * 3 + col];
                          final disabled = _disabled(cell);
                          return _UnitCell(
                            label: _months
                                ? DateFormat.MMM(locale).format(cell)
                                : '${cell.year}',
                            semanticLabel: _months
                                ? DateFormat.yMMMM(locale).format(cell)
                                : '${cell.year}',
                            disabled: disabled,
                            isCurrent: cell == current,
                            isEndpoint: cell == start || cell == end,
                            inRange:
                                hasRange &&
                                cell.isAfter(start) &&
                                cell.isBefore(end),
                            onTap: disabled ? null : () => widget.onTap(cell),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A round arrow that turns the grid a page, at the platform's hit size.
class _PageArrow extends StatelessWidget {
  const _PageArrow({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    onPressed: onTap,
    constraints: const BoxConstraints.tightFor(width: 44, height: 44),
    icon: Icon(
      icon,
      size: 18,
      color: onTap == null
          ? AppColors.inkFaint.withValues(alpha: 0.5)
          : AppColors.ink,
    ),
  );
}

/// One month or year in [_UnitGrid]: filled when it ends the period, washed
/// when it lies between the ends, ringed when it is the current one.
class _UnitCell extends StatelessWidget {
  const _UnitCell({
    required this.label,
    required this.semanticLabel,
    required this.disabled,
    required this.isCurrent,
    required this.isEndpoint,
    required this.inRange,
    required this.onTap,
  });

  final String label;
  final String semanticLabel;
  final bool disabled;
  final bool isCurrent;
  final bool isEndpoint;
  final bool inRange;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = _rangeColors(context);
    final Color text;
    if (disabled) {
      text = AppColors.inkFaint.withValues(alpha: 0.5);
    } else if (isEndpoint) {
      text = colors.onDisc;
    } else {
      text = AppColors.ink;
    }
    final radius = BorderRadius.circular(12);
    return Semantics(
      button: true,
      enabled: !disabled,
      selected: isEndpoint || inRange,
      label: semanticLabel,
      // The short label is left out, the tap is not: excluding the whole
      // subtree would take the InkWell's action with it, and a screen reader
      // could name the cell but not pick it.
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 130),
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isEndpoint
                  ? colors.disc
                  : (inRange ? colors.band : Colors.transparent),
              borderRadius: radius,
              border: isCurrent && !isEndpoint
                  ? Border.all(color: AppColors.accent, width: 1.4)
                  : null,
            ),
            child: ExcludeSemantics(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppType.label,
                  fontWeight: isEndpoint ? FontWeight.w700 : FontWeight.w500,
                  color: text,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
