import 'package:material_ui/material_ui.dart';

import '../../../core/i18n/i18n.dart';
import '../../../core/models/work_models.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_type.dart';
import '../../../core/widgets/budget/budget.dart' show BudgetLevel, HoneyGlass;

/// Sprint burndown: dashed guideline (committed → 0) with the solid actual line
/// over a honey area for the open work, drawn only up to today, animated in via
/// a stroke reveal. Honours
/// `prefers-reduced-motion` (no draw-on). Mirrors `view_sprint.jsx` insights.
class BurndownChart extends StatefulWidget {
  const BurndownChart({super.key, required this.points, required this.top});

  /// The open work's line, also drawn in the chart's legend.
  static Color get lineColor => HoneyGlass.liquid(BudgetLevel.within)[2];

  final List<BurndownPoint> points;

  /// Y-axis maximum (committed story points at sprint start).
  final double top;

  @override
  State<BurndownChart> createState() => _BurndownChartState();
}

class _BurndownChartState extends State<BurndownChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduced motion paints the finished chart; stop the draw-in from
    // ticking rebuilds nobody sees.
    if (MediaQuery.disableAnimationsOf(context)) _controller.value = 1;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final honey = HoneyGlass.liquid(BudgetLevel.within);
    return SizedBox(
      height: 240,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => CustomPaint(
          painter: _BurndownPainter(
            points: widget.points,
            top: widget.top <= 0 ? 1 : widget.top,
            progress: reduceMotion ? 1 : _controller.value,
            grid: AppColors.hairline,
            axis: AppColors.inkFaint,
            ideal: AppColors.inkFaint,
            // The app's honey, as in every other trend (HIN-157).
            actual: honey[2],
            areaTop: honey[0].withValues(alpha: 0.55),
            areaBottom: honey[1].withValues(alpha: 0.06),
            textColor: AppColors.inkFaint,
            startTick: context.t('sprint.burndownStart'),
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _BurndownPainter extends CustomPainter {
  _BurndownPainter({
    required this.points,
    required this.top,
    required this.progress,
    required this.grid,
    required this.axis,
    required this.ideal,
    required this.actual,
    required this.areaTop,
    required this.areaBottom,
    required this.textColor,
    required this.startTick,
  });

  final List<BurndownPoint> points;
  final double top;
  final double progress;
  final Color grid;
  final Color axis;
  final Color ideal;
  final Color actual;
  final Color areaTop;
  final Color areaBottom;
  final Color textColor;

  /// Localised one-letter tick for the sprint's first day (`S`, `A`, `н` …).
  final String startTick;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    const padLeft = 26.0;
    const padTop = 8.0;
    const padBottom = 20.0;
    const padRight = 8.0;
    final plotW = size.width - padLeft - padRight;
    final plotH = size.height - padTop - padBottom;
    final lastDay = points.last.day == 0 ? 1 : points.last.day;

    double xOf(int day) => padLeft + (day / lastDay) * plotW;
    double yOf(double value) =>
        padTop + (1 - (value / top).clamp(0.0, 1.0)) * plotH;

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    final textStyle = TextStyle(
      fontFamily: AppTheme.fontMono,
      fontSize: AppType.caption,
      color: textColor,
    );

    // Horizontal grid lines + Y ticks at 0/¼/½/¾/1.
    for (final g in [0.0, 0.25, 0.5, 0.75, 1.0]) {
      final y = yOf(top * g);
      canvas.drawLine(
        Offset(padLeft, y),
        Offset(size.width - padRight, y),
        gridPaint,
      );
      _text(canvas, '${(top * g).round()}', Offset(0, y - 6), textStyle);
    }
    // X ticks: S, 1..n
    // About eight day labels, the last always: a month-long sprint would
    // otherwise print its days on top of each other. A step that would sit
    // right beside the last gives way to it.
    final every = (points.length / 8).ceil().clamp(1, points.length);
    for (final p in points) {
      final isLast = p == points.last;
      if (!isLast && (p.day % every != 0 || points.last.day - p.day < every)) {
        continue;
      }
      final label = p.day == 0 ? startTick : '${p.day}';
      _text(
        canvas,
        label,
        Offset(xOf(p.day) - 4, size.height - 14),
        textStyle,
        maxWidth: 16,
        center: true,
      );
    }

    // Dashed guideline (ideal).
    final idealPath = Path();
    for (var i = 0; i < points.length; i++) {
      final o = Offset(xOf(points[i].day), yOf(points[i].ideal));
      if (i == 0) {
        idealPath.moveTo(o.dx, o.dy);
      } else {
        idealPath.lineTo(o.dx, o.dy);
      }
    }
    _drawDashed(
      canvas,
      idealPath,
      Paint()
        ..color = ideal
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke,
    );

    // Solid actual line up to today (points with a non-null remaining).
    final actualPts = [
      for (final p in points)
        if (p.remaining != null) Offset(xOf(p.day), yOf(p.remaining!)),
    ];
    if (actualPts.length >= 2) {
      final reveal = (actualPts.length - 1) * progress;
      final path = Path()..moveTo(actualPts.first.dx, actualPts.first.dy);
      var end = actualPts.first;
      for (var i = 1; i < actualPts.length; i++) {
        final seg = (reveal - (i - 1)).clamp(0.0, 1.0);
        if (seg <= 0) break;
        final a = actualPts[i - 1];
        final b = actualPts[i];
        end = Offset(a.dx + (b.dx - a.dx) * seg, a.dy + (b.dy - a.dy) * seg);
        path.lineTo(end.dx, end.dy);
      }
      // The honey under the line, as the open work it still stands for.
      final baseline = yOf(0);
      final area = Path.from(path)
        ..lineTo(end.dx, baseline)
        ..lineTo(actualPts.first.dx, baseline)
        ..close();
      canvas.drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [areaTop, areaBottom],
          ).createShader(Rect.fromLTRB(0, padTop, size.width, baseline)),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = actual
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke,
      );
    }
    // Dots on elapsed points (fade in with the reveal).
    final dotPaint = Paint()..color = actual;
    for (var i = 0; i < actualPts.length; i++) {
      final appear = (progress * actualPts.length) - i;
      if (appear <= 0) continue;
      canvas.drawCircle(actualPts[i], 3.5, dotPaint);
    }
  }

  void _text(
    Canvas canvas,
    String text,
    Offset at,
    TextStyle style, {
    double maxWidth = 24,
    bool center = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textAlign: center ? TextAlign.center : TextAlign.left,
    )..layout(maxWidth: maxWidth);
    tp.paint(canvas, at);
  }

  void _drawDashed(Canvas canvas, Path path, Paint paint) {
    const dash = 5.0;
    const gap = 5.0;
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        final end = (d + dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(d, end), paint);
        d = end + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_BurndownPainter old) =>
      old.progress != progress ||
      old.points != points ||
      old.top != top ||
      old.actual != actual ||
      old.areaTop != areaTop ||
      old.areaBottom != areaBottom ||
      old.ideal != ideal ||
      old.axis != axis ||
      old.grid != grid ||
      old.textColor != textColor ||
      old.startTick != startTick;
}
