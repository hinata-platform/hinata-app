part of 'glass_modal.dart';

/// A labelled form field on the glass material.
///
/// Over a text input the caption is the input's accessible name: the visible
/// caption leaves the semantics tree and the input carries it, so a screen
/// reader says "Job title, text field" once instead of the caption and then
/// the field. Over anything else (a segmented control, a picker, a row of
/// chips) the caption stays a readable heading of its own and the child
/// keeps its own role.
class GlassField extends StatelessWidget {
  const GlassField({
    super.key,
    required this.label,
    required this.child,
    this.trailing,
    this.isTextInput,
    this.wrapCaption = false,
  });

  final String label;
  final Widget child;
  final Widget? trailing;

  /// Lets a long caption wrap instead of being cut off, for a sentence of a
  /// caption over a full-width field ("What should moderation know?") that a
  /// phone at a large text size cannot fit on one line. Off by default: over a
  /// narrow field beside others the inputs have to stay in line.
  final bool wrapCaption;

  /// Whether [child] is a text input that should carry [label] as its name.
  ///
  /// Null decides by the child's type: a bare [TextField] or [TextFormField]
  /// counts. Pass true when the input is wrapped (a column with a hint or an
  /// error line under it), false to keep the caption separate regardless.
  final bool? isTextInput;

  bool get _labelsTextInput =>
      isTextInput ?? (child is TextField || child is TextFormField);

  @override
  Widget build(BuildContext context) {
    final labelsInput = _labelsTextInput;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            // Flexible and ellipsized: a caption over a narrow field — a
            // two-digit number box, a short code — is wider than the field in
            // several languages, and a Text in a bare Row overflows rather
            // than shrinking.
            Flexible(
              child: ExcludeSemantics(
                excluding: labelsInput,
                child: Text(
                  label,
                  maxLines: wrapCaption ? null : 1,
                  overflow: wrapCaption ? null : TextOverflow.ellipsis,
                  style: GlassFieldStyle.caption,
                ),
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 6), trailing!],
          ],
        ),
        const SizedBox(height: 7),
        if (labelsInput)
          // Merged so the caption lands on the input's own node; a bare
          // Semantics here would sit as a second text field around it.
          MergeSemantics(
            child: Semantics(label: label, textField: true, child: child),
          )
        else
          child,
      ],
    );
  }
}

/// Input decoration for a text field under a [GlassField] caption: the caption
/// stands above it, so the field itself is a single dense line.
///
/// It carries the glass field look itself rather than leaning on
/// [GlassFormTheme], because a few of these stand on a page and not in a
/// modal, and there the page theme would fill them white.
InputDecoration glassInputDecoration({String? hint}) {
  final look = GlassFieldStyle.inputTheme(const InputDecorationThemeData());
  return InputDecoration(
    hintText: hint,
    hintStyle: look.hintStyle,
    isDense: true,
    filled: false,
    contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
    border: look.border,
    enabledBorder: look.enabledBorder,
    disabledBorder: look.disabledBorder,
    focusedBorder: look.focusedBorder,
    errorBorder: look.errorBorder,
    focusedErrorBorder: look.focusedErrorBorder,
  );
}

/// The quiet action in a popover footer: Cancel, Clear, Back. A label and
/// nothing else, so the one button that commits is the only thing with weight.
///
/// A getter rather than a constant because [AppColors] resolves against the
/// current brightness; a `final` here would freeze the light-mode ink into
/// every dark-mode footer for the life of the isolate.
ButtonStyle get glassQuietActionStyle => TextButton.styleFrom(
  foregroundColor: AppColors.inkSoft,
  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
  minimumSize: const Size(0, 34),
  textStyle: const TextStyle(
    fontSize: AppType.label,
    fontWeight: FontWeight.w600,
  ),
);

/// The committing action in a popover footer. Deliberately smaller than
/// [GlassModalFooter]'s: a sheet fills the screen and can carry a button that
/// size, a 330-point popover cannot — there it reads as a slab.
ButtonStyle get glassCompactPrimaryStyle => FilledButton.styleFrom(
  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
  minimumSize: const Size(0, 34),
  textStyle: const TextStyle(
    fontSize: AppType.label,
    fontWeight: FontWeight.w700,
  ),
);

/// A segmented selector (e.g. sprint duration 1–4 weeks) sized to fill width.
class GlassSegmented extends StatelessWidget {
  const GlassSegmented({
    super.key,
    required this.labels,
    required this.selected,
    required this.onChanged,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: Semantics(
              button: true,
              selected: i == selected,
              inMutuallyExclusiveGroup: true,
              child: HoverBuilder(
                builder: (context, hovered) => GestureDetector(
                  onTap: () => onChanged(i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 130),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: i == selected
                          ? AppColors.navy
                          : (hovered ? hoverWash() : null),
                      borderRadius: GlassFieldStyle.radius,
                      border: Border.all(
                        color: i == selected
                            ? AppColors.navy
                            : GlassFieldStyle.rim,
                      ),
                    ),
                    child: Text(
                      labels[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppType.label,
                        fontWeight: FontWeight.w600,
                        color: i == selected ? Colors.white : AppColors.inkSoft,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// A field that shows what is chosen and opens the choice beside it: the
/// app's pattern for a choice too long for a row of chips. [label] names it
/// for a screen reader, [value] is the choice in words, or the prompt while
/// nothing is chosen ([chosen] false). [onOpen] gets the field's rectangle to
/// hang a popover off; null when it is not on screen.
class GlassChoiceField extends StatelessWidget {
  const GlassChoiceField({
    super.key,
    required this.label,
    required this.value,
    required this.onOpen,
    this.chosen = true,
  });

  final String label;
  final String value;
  final bool chosen;
  final ValueChanged<Rect?> onOpen;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    value: value,
    // The tap on the node itself: the children are left out so the choice
    // is heard once, and with them the tap of the InkWell.
    onTap: () => onOpen(anchorRectOfContext(context)),
    excludeSemantics: true,
    child: InkWell(
      onTap: () => onOpen(anchorRectOfContext(context)),
      borderRadius: BorderRadius.circular(AppTheme.radiusControl + 4),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppTheme.radiusControl + 4),
          border: Border.all(color: AppColors.hairline2),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                value,
                style: TextStyle(
                  fontSize: AppType.body,
                  color: chosen ? AppColors.ink : AppColors.inkSoft,
                ),
              ),
            ),
            Icon(LucideIcons.chevronDown, size: 18, color: AppColors.inkSoft),
          ],
        ),
      ),
    ),
  );
}

/// A read-only "commitment" / info line used in the start & complete modals.
class GlassInfoLine extends StatelessWidget {
  const GlassInfoLine({super.key, required this.icon, required this.child});

  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        border: Border.all(color: AppColors.hairline.withValues(alpha: 0.7)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: AppColors.inkSoft),
          const SizedBox(width: 10),
          Expanded(child: child),
        ],
      ),
    );
  }
}

/// One "include this too" row: a title, a sentence saying what leaving it off
/// means, and the app's single toggle.
///
/// A switch rather than a checkbox on purpose. [HiveSwitch] is the one toggle
/// the app has, so a checkbox here would be a second visual language for the
/// same yes/no — and every one of these rows sits next to other switches.
class GlassOptionRow extends StatelessWidget {
  const GlassOptionRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;

  /// Null disables the row — the option exists but cannot be changed right now.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: AppType.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: AppType.caption,
                    height: 1.35,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          HiveSwitch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

/// Header row shared by every sprint modal: an amber icon tile, title + sub,
/// and a close button.
class GlassModalHeader extends StatelessWidget {
  const GlassModalHeader({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actions = const [],
    this.subtitleMaxLines = 2,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  /// How many lines the subtitle may take before it is cut off.
  ///
  /// Two is right for a 420–540 wide modal. A header reused inside an anchored
  /// dropdown has a third of that width, where the same sentence ran out
  /// mid-word — a description that stops at "ein/aus u…" is worse than no
  /// description at all.
  final int subtitleMaxLines;

  /// Extra trailing action buttons rendered to the left of the close (X)
  /// button — e.g. a maximize/minimize toggle on the email composer.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 20, 14, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.accentSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 20, color: AppColors.accentInk),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Two lines, not one: on a phone the room beside the icon and
                // the close button is about 210 points, and "Welche Tage
                // brauchst du?" was cut after "brauchst".
                _HeaderTitle(title),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: subtitleMaxLines,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.label,
                    color: AppColors.inkSoft,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ...actions,
          IconButton(
            tooltip: context.t('common.cancel'),
            icon: Icon(LucideIcons.x, size: 20, color: AppColors.inkSoft),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    );
  }
}

/// Footer with an optional leading hint and the Cancel / confirm buttons.
class GlassModalFooter extends StatelessWidget {
  const GlassModalFooter({
    super.key,
    required this.confirmLabel,
    required this.onConfirm,
    this.confirmIcon = LucideIcons.check,
    this.hint,
    this.busy = false,
    this.confirmColor,
  });

  final String confirmLabel;
  final VoidCallback? onConfirm;
  final IconData confirmIcon;
  final Widget? hint;
  final bool busy;

  /// Background colour of the confirm button. Defaults to the app's navy;
  /// pass [AppColors.danger] for destructive confirmations.
  final Color? confirmColor;

  /// The narrowest footer that still holds a hint beside both buttons.
  static const double _hintBesideButtons = 400;

  @override
  Widget build(BuildContext context) {
    final hint = this.hint;
    final cancel = TextButton(
      onPressed: busy ? null : () => Navigator.of(context).maybePop(),
      child: Text(
        context.t('common.cancel'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
    final confirm = FilledButton.icon(
      onPressed: busy ? null : onConfirm,
      style: FilledButton.styleFrom(
        backgroundColor: confirmColor,
        foregroundColor: confirmColor == null ? null : Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
      ),
      icon: busy
          ? SizedBox(
              width: 15,
              height: 15,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: confirmColor == null ? AppColors.navy : Colors.white,
              ),
            )
          : Icon(confirmIcon, size: 15),
      label: Text(confirmLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    return Container(
      // The bottom inset is the footer's own: as a dialog it never touched the
      // screen edge, but as the last row of a bottom sheet it sits exactly where
      // the home indicator is. `top: false` because the sheet's top is the
      // header's problem, not this one's.
      padding:
          const EdgeInsets.fromLTRB(22, 14, 22, 18) +
          EdgeInsets.only(bottom: MediaQuery.viewPaddingOf(context).bottom),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: AppColors.hairline.withValues(alpha: 0.6)),
        ),
      ),
      // Neither button is shortened. The confirm button names what is about to
      // happen and half of that name is worse than useless — "Lösc…" is not a
      // thing anyone should press — and a clipped "Abbrechen" is no better.
      // Given room they sit side by side; given less, the pair takes a second
      // line, which is the one outcome that keeps both labels readable.
      //
      // A hint takes at most half of what is left over — `Expanded`, so a short
      // one simply sits in more space than it needs, which costs nothing. A
      // footer too narrow for that gives the hint a row of its own: squeezed
      // beside both buttons in the date picker, "Ältere Tage anfragen" broke
      // over three lines.
      //
      // Both buttons used to be flexible, the leading `Spacer` included, which
      // reads like "shrink if you must" and is not what a Flex does: the row
      // was divided in three and each button capped at a third of it. On a
      // phone that third is about 110 points and the confirm button wants 135,
      // so the label was cut on every sheet in the app, in every language.
      child: LayoutBuilder(
        builder: (context, constraints) {
          // A Wrap rather than a Row: two buttons carrying translated labels do
          // not fit a phone-width footer in every language, and one that
          // overflows shows a striped bar where the confirm button should be.
          // Given room they sit side by side exactly as before.
          final buttons = Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 6,
            children: [cancel, confirm],
          );
          if (hint != null && constraints.maxWidth < _hintBesideButtons) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [hint, const SizedBox(height: 6), buttons],
            );
          }
          if (hint != null) {
            // The buttons keep their natural width here and the hint takes what
            // is left: a Flex lays its inflexible children out first, so this is
            // the one arrangement where a long hint cannot push a button into a
            // second line beside it.
            return Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                // The gap rides inside the hint's own space rather than being a
                // fixed box beside it: a footer sized to exactly the two buttons
                // has no eight points to spare, and a SizedBox there overflows
                // by exactly that much.
                Expanded(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: hint,
                  ),
                ),
                buttons,
              ],
            );
          }
          // Flexible so the buttons are handed a bounded width: a Wrap measured
          // unbounded lays out in one line and overflows rather than wrapping.
          return Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [Flexible(child: buttons)],
          );
        },
      ),
    );
  }
}

/// A modal's title, at the heading size, that never breaks inside a word.
///
/// Two lines take any sentence. One long word does not wrap, though: German
/// gives "Wiederherstellungscodes", and at the heading size beside the icon
/// and the close button it was split as "…code" and "s". When the longest
/// word is wider than the room, the title steps down just far enough for it
/// to fit, never below the body size.
class _HeaderTitle extends StatelessWidget {
  const _HeaderTitle(this.title);

  final String title;

  static const _style = TextStyle(
    fontFamily: AppTheme.fontBrand,
    fontSize: AppType.heading,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
  );

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, room) {
        var style = _style;
        final words = title.split(RegExp(r'\s+'));
        final longest = words.fold<double>(0, (widest, word) {
          final painter = TextPainter(
            text: TextSpan(text: word, style: _style),
            textDirection: direction,
            textScaler: scaler,
            maxLines: 1,
          )..layout();
          final width = painter.width;
          painter.dispose();
          return width > widest ? width : widest;
        });
        if (room.hasBoundedWidth && longest > room.maxWidth) {
          final fitted = AppType.heading * room.maxWidth / longest * 0.98;
          style = _style.copyWith(
            fontSize: fitted < AppType.body ? AppType.body : fitted,
          );
        }
        return Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: style,
        );
      },
    );
  }
}
