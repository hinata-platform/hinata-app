import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';

/// A small progress ring in the place of an icon: a faint track in the
/// surrounding icon colour and an arc filled clockwise from the top to [value]
/// (0 to 1). The arc is amber on the dark bar; on the light bar, whose glass
/// is amber itself, it takes the icon colour, since amber on amber would fall
/// well short of the 3:1 a graphic needs.
///
/// For a bar button that reports a state at a glance, such as how far a sprint
/// has run, and opens the details on a tap.
class ProgressRingGlyph extends StatelessWidget {
  const ProgressRingGlyph({super.key, required this.value, this.size = 18});

  final double value;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ink = IconTheme.of(context).color ?? AppColors.ink;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _RingPainter(
          value: value.clamp(0.0, 1.0),
          track: ink.withValues(alpha: 0.28),
          arc: dark ? AppColors.accent : ink,
          stroke: math.max(2, size / 7.5),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.value,
    required this.track,
    required this.arc,
    required this.stroke,
  });

  final double value;
  final Color track;
  final Color arc;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, paint..color = track);
    if (value <= 0) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * value,
      false,
      paint..color = arc,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value ||
      old.track != track ||
      old.arc != arc ||
      old.stroke != stroke;
}
