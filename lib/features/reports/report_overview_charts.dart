part of 'report_overview.dart';

/// The four figures over the cards: open at the period's end, new and done in
/// the period, and the time recorded in it.
class _Figures extends StatelessWidget {
  const _Figures({
    required this.overview,
    required this.open,
    required this.openLabel,
  });

  final ReportOverview overview;

  /// Open on the period's last day, and the words for it.
  final int open;
  final String openLabel;

  @override
  Widget build(BuildContext context) {
    final tiles = [
      (LucideIcons.inbox, openLabel, '$open'),
      (
        LucideIcons.circlePlus,
        context.t('reports.overview.created'),
        '${overview.createdInPeriod}',
      ),
      (
        LucideIcons.circleCheck,
        context.t('reports.overview.resolved'),
        '${overview.resolvedInPeriod}',
      ),
      (
        LucideIcons.timer,
        context.t('reports.overview.recorded'),
        fmtDuration(context, overview.minutesInPeriod),
      ),
    ];
    return FigureTiles(
      tiles: [
        for (final (icon, label, value) in tiles)
          (
            icon: icon,
            label: label,
            value: value,
            note: null,
            valueColor: null,
          ),
      ],
    );
  }
}

/// Open issues over the period as a honey area, with the straight line it
/// would follow to zero dashed beside it.
class _Trend extends StatelessWidget {
  const _Trend({required this.points, required this.axis});

  final List<OverviewPoint> points;

  /// The words under the first and the last point.
  final ({String start, String end}) axis;

  @override
  Widget build(BuildContext context) {
    final colors = HoneyGlass.liquid(BudgetLevel.within);
    final top = points
        .map((p) => math.max(p.remaining, p.ideal))
        .fold<double>(1, math.max);
    final last = (points.length - 1).toDouble();
    final label = TextStyle(
      fontSize: AppType.caption,
      color: AppColors.inkFaint,
    );
    return SizedBox(
      height: 190,
      child: LineChart(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 400),
        LineChartData(
          minX: 0,
          maxX: last,
          minY: 0,
          maxY: top * 1.12,
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: math.max(1, (top / 4).ceilToDouble()),
            getDrawingHorizontalLine: (_) =>
                FlLine(color: AppColors.hairline2, strokeWidth: 1),
          ),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            rightTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 30,
                interval: math.max(1, (top / 4).ceilToDouble()),
                // The chart's own top is headroom, not a step of the scale:
                // labelled, it would sit on the last step's label.
                getTitlesWidget: (value, meta) => value >= meta.max
                    ? const SizedBox.shrink()
                    : SideTitleWidget(
                        meta: meta,
                        child: Text('${value.round()}', style: label),
                      ),
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 22,
                interval: last <= 0 ? 1 : last,
                getTitlesWidget: (value, meta) => SideTitleWidget(
                  meta: meta,
                  child: Text(value <= 0 ? axis.start : axis.end, style: label),
                ),
              ),
            ),
          ),
          borderData: FlBorderData(show: false),
          lineTouchData: const LineTouchData(enabled: false),
          lineBarsData: [
            LineChartBarData(
              spots: [for (final p in points) FlSpot(p.at.toDouble(), p.ideal)],
              color: AppColors.inkFaint,
              barWidth: 1.4,
              dashArray: const [5, 5],
              dotData: const FlDotData(show: false),
            ),
            LineChartBarData(
              spots: [
                for (final p in points) FlSpot(p.at.toDouble(), p.remaining),
              ],
              color: colors[2],
              barWidth: 2.6,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    colors[0].withValues(alpha: 0.55),
                    colors[1].withValues(alpha: 0.06),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
