part of 'glass_comment_composer.dart';

String _clock(Duration d) {
  final s = d.inSeconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

TextStyle get _timeStyle => TextStyle(
  fontFamily: AppTheme.fontMono,
  fontSize: AppType.body,
  fontFeatures: const [FontFeature.tabularFigures()],
  color: AppColors.ink,
);

bool _still(BuildContext context) =>
    GlassAccessibilityData.of(context).reduceMotion;

/// Takes the round button away and gives its width to the capsule.
class _Collapsible extends StatelessWidget {
  const _Collapsible({
    required this.visible,
    required this.duration,
    required this.child,
  });

  static const double _gap = 8;

  final bool visible;
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: duration,
      curve: Curves.easeOutCubic,
      width: visible ? _kBar + _gap : 0,
      height: _kBar,
      child: OverflowBox(
        alignment: AlignmentDirectional.centerStart,
        minWidth: _kBar,
        maxWidth: _kBar,
        // Gone for the keyboard and for screen readers as well.
        child: ExcludeFocus(
          excluding: !visible,
          child: ExcludeSemantics(
            excluding: !visible,
            child: GlassMaterialize(visible: visible, child: child),
          ),
        ),
      ),
    );
  }
}

/// Crossfades one glyph or button into the next, growing it slightly.
class _Swap extends StatelessWidget {
  const _Swap({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final still = _still(context);
    return AnimatedSwitcher(
      duration: Duration(milliseconds: still ? 0 : 200),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween(begin: 0.7, end: 1.0).animate(animation),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// A button inside the capsule. It brings no glass of its own: glass does not
/// sit on glass. The target is the full [_kBar], the circle smaller.
class _InsetButton extends StatelessWidget {
  const _InsetButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.accent = false,
    this.filled = false,
    this.busy = false,
    this.iconSize = 20,
    this.width = _kBar,
    this.glyph,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  /// The honey of the primary action: sending, and only that.
  final bool accent;

  /// A quiet circle behind the glyph.
  final bool filled;
  final bool busy;
  final double iconSize;
  final double width;

  /// Drawn in place of [icon].
  final Widget? glyph;

  @override
  Widget build(BuildContext context) {
    final dark = AppColors.brightness == Brightness.dark;
    final enabled = onTap != null && !busy;
    final ink = accent
        ? AppColors.onAccent
        : enabled
        ? AppColors.ink
        : AppColors.inkFaint;
    // The name sits on the glyph and not in the tooltip, which some screen
    // readers leave out.
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: IconButton(
        onPressed: enabled ? onTap : null,
        padding: EdgeInsets.zero,
        constraints: BoxConstraints.tightFor(width: width, height: _kBar),
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          splashFactory: NoSplash.splashFactory,
        ),
        icon: Semantics(
          label: label,
          child: Container(
            width: _kInset,
            height: _kInset,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: accent ? AppColors.accentGround(dark) : null,
              color: filled && !accent
                  ? AppColors.ink.withValues(alpha: 0.1)
                  : null,
            ),
            child: busy
                ? SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: ink,
                    ),
                  )
                : glyph ?? Icon(icon, size: iconSize, color: ink),
          ),
        ),
      ),
    );
  }
}

/// The line above the field, inside the same glass.
class _CapsuleHeader extends StatelessWidget {
  const _CapsuleHeader({
    required this.icon,
    required this.title,
    this.iconColor,
    this.subtitle,
    this.closeLabel,
    this.onClose,
    this.live = false,
  });

  final IconData icon;
  final Color? iconColor;
  final String title;
  final String? subtitle;
  final String? closeLabel;
  final VoidCallback? onClose;

  /// Announced when it appears.
  final bool live;

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    return Semantics(
      liveRegion: live,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 16, top: 2),
        child: Row(
          children: [
            Icon(icon, size: 16, color: iconColor ?? AppColors.accentInk),
            const SizedBox(width: 10),
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  vertical: onClose == null ? 8 : 4,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: AppType.label,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    if (subtitle != null && subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppType.label,
                          color: AppColors.inkSoft,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (onClose != null)
              _InsetButton(
                icon: LucideIcons.x,
                iconSize: 17,
                label: closeLabel ?? '',
                onTap: onClose,
              )
            else
              const SizedBox(width: 16),
          ],
        ),
      ),
    );
  }
}

/// The grip of the format editor: up grows the text, down shrinks it.
class _DragHandle extends StatelessWidget {
  const _DragHandle({required this.onDrag});

  final void Function(double dy) onDrag;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragUpdate: (d) => onDrag(d.delta.dy),
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeUpDown,
        child: SizedBox(
          height: 24,
          width: double.infinity,
          child: Center(
            child: Container(
              width: 36,
              height: 5,
              decoration: BoxDecoration(
                color: AppColors.ink.withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Close, the tools, send. The tools scroll sideways, so each keeps a full
/// target however narrow the phone is; the cut-off one says there are more.
class _FormatToolbar extends StatelessWidget {
  const _FormatToolbar({
    required this.tools,
    required this.doc,
    required this.sending,
    required this.onClose,
    required this.onSend,
  });

  final List<(IconData, String, VoidCallback)> tools;
  final HinataEditorController doc;
  final bool sending;
  final VoidCallback onClose;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _kBar,
      child: Row(
        children: [
          _InsetButton(
            icon: LucideIcons.x,
            filled: true,
            iconSize: 18,
            label: context.t('comments.composer.closeFormat'),
            onTap: onClose,
          ),
          Expanded(
            // The last tool in view fades out: there is more to the side.
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (box) => const LinearGradient(
                begin: AlignmentDirectional.centerStart,
                end: AlignmentDirectional.centerEnd,
                colors: [
                  Color(0x00000000),
                  Color(0xFF000000),
                  Color(0xFF000000),
                  Color(0x00000000),
                ],
                stops: [0, 0.04, 0.86, 1],
              ).createShader(box, textDirection: Directionality.of(context)),
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                children: [
                  for (final (icon, label, run) in tools)
                    _InsetButton(
                      icon: icon,
                      iconSize: 19,
                      width: 44,
                      label: label,
                      onTap: run,
                    ),
                ],
              ),
            ),
          ),
          // The only part that follows the typing.
          ListenableBuilder(
            listenable: doc,
            builder: (context, _) {
              final canSend = doc.hasContent;
              return AnimatedOpacity(
                opacity: canSend ? 1 : 0.45,
                duration: const Duration(milliseconds: 160),
                child: _InsetButton(
                  icon: LucideIcons.arrowUp,
                  label: context.t('comments.composer.send'),
                  accent: true,
                  busy: sending,
                  onTap: canSend ? onSend : null,
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _PulsingDot extends StatefulWidget {
  const _PulsingDot();

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduced motion: a steady dot still says "recording" without the pulse.
    if (_still(context)) {
      _c
        ..stop()
        ..value = 0;
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween(begin: 1.0, end: 0.3).animate(_c),
      child: Container(
        width: 10,
        height: 10,
        decoration: const BoxDecoration(
          color: AppColors.danger,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// The live waveform: the newest level on the right, older ones move left.
class _LiveWave extends StatefulWidget {
  const _LiveWave({required this.amplitude});

  final Stream<double> amplitude;

  @override
  State<_LiveWave> createState() => _LiveWaveState();
}

class _LiveWaveState extends State<_LiveWave> {
  final ValueNotifier<List<double>> _levels = ValueNotifier(const []);
  StreamSubscription<double>? _sub;

  /// More than the widest phone shows, so the list stays bounded.
  static const int _cap = 80;

  @override
  void initState() {
    super.initState();
    _sub = widget.amplitude.listen((v) {
      final all = [..._levels.value, v];
      _levels.value = all.length > _cap ? all.sublist(all.length - _cap) : all;
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _levels.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: const Size(double.infinity, 28),
        painter: _LiveWavePainter(levels: _levels, color: AppColors.inkSoft),
      ),
    );
  }
}

class _LiveWavePainter extends CustomPainter {
  _LiveWavePainter({required this.levels, required this.color})
    : super(repaint: levels);

  final ValueNotifier<List<double>> levels;
  final Color color;

  static const double _bar = 3;
  static const double _slot = 5;

  @override
  void paint(Canvas canvas, Size size) {
    final all = levels.value;
    final paint = Paint();
    final slots = size.width ~/ _slot;
    for (var i = 0; i < slots; i++) {
      final at = all.length - 1 - i;
      // What has not been recorded yet is a row of dots, so the capsule is
      // never empty in the first second.
      final h = at < 0 ? _bar : (_bar + all[at] * 24).clamp(_bar, size.height);
      final x = size.width - (i + 1) * _slot + (_slot - _bar) / 2;
      paint.color = at < 0 ? color.withValues(alpha: 0.35) : color;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, (size.height - h) / 2, _bar, h),
          const Radius.circular(_bar / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_LiveWavePainter old) =>
      old.color != color || old.levels != levels;
}

/// The finished recording's waveform: tap or drag to move the playhead.
class _VoiceScrubber extends StatelessWidget {
  const _VoiceScrubber({
    required this.peaks,
    required this.progress,
    required this.onSeek,
  });

  final List<int> peaks;
  final double progress;
  final ValueChanged<double> onSeek;

  @override
  Widget build(BuildContext context) {
    String pct(double v) => '${(v.clamp(0.0, 1.0) * 100).round()}%';
    return Semantics(
      slider: true,
      label: context.t('comments.voice.position'),
      value: pct(progress),
      increasedValue: pct(progress + 0.1),
      decreasedValue: pct(progress - 0.1),
      onIncrease: () => onSeek((progress + 0.1).clamp(0.0, 1.0)),
      onDecrease: () => onSeek((progress - 0.1).clamp(0.0, 1.0)),
      child: LayoutBuilder(
        builder: (context, box) {
          void seek(double dx) => onSeek((dx / box.maxWidth).clamp(0.0, 1.0));
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => seek(d.localPosition.dx),
            onHorizontalDragUpdate: (d) => seek(d.localPosition.dx),
            child: CustomPaint(
              size: const Size(double.infinity, _kBar),
              painter: _ScrubberPainter(
                peaks: peaks,
                progress: progress,
                played: AppColors.accentInk,
                idle: AppColors.ink.withValues(alpha: 0.3),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ScrubberPainter extends CustomPainter {
  _ScrubberPainter({
    required this.peaks,
    required this.progress,
    required this.played,
    required this.idle,
  });

  final List<int> peaks;
  final double progress;
  final Color played;
  final Color idle;

  @override
  void paint(Canvas canvas, Size size) {
    if (peaks.isEmpty) return;
    const bar = 3.0;
    final n = (size.width ~/ 5).clamp(1, peaks.length);
    final slot = size.width / n;
    final paint = Paint();
    for (var i = 0; i < n; i++) {
      final level = peaks[i * peaks.length ~/ n] / 100;
      final h = (bar + level * 24).clamp(bar, 28.0);
      paint.color = (i + 0.5) / n <= progress ? played : idle;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            i * slot + (slot - bar) / 2,
            (size.height - h) / 2,
            bar,
            h,
          ),
          const Radius.circular(bar / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_ScrubberPainter old) =>
      old.progress != progress ||
      old.played != played ||
      old.idle != idle ||
      !identical(old.peaks, peaks);
}
