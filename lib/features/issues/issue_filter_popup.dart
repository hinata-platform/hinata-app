import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassContainer, LiquidRoundedSuperellipse;

import '../../core/i18n/i18n.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/glass_panel.dart';
import '../../core/widgets/hex_mark.dart';
import '../../core/widgets/hive_widgets.dart';
import '../search/search_tokens.dart';
import 'issue_filter.dart';
import '../../core/theme/app_type.dart';
import '../../core/widgets/hover_builder.dart';

const double _kCompactBreakpoint = 610;

/// Opens the Issues filter as a liquid-glass popover anchored to the filter
/// button (read from [anchorKey]). This is the same panel as the board filter —
/// search field, scope chips and a searchable, multi-select option list — wired
/// to the Issues facets (status / assignee / priority / type / project). Every
/// toggle applies live through [onChanged].
Future<void> openIssueFilter(
  BuildContext context, {
  required GlobalKey anchorKey,
  required IssueFilter filter,
  required IssueFilterOptions options,
  required Map<String, String> names,
  Map<String, String> avatars = const {},
  required Map<String, String> projectNames,
  required ValueChanged<IssueFilter> onChanged,
}) {
  final box = anchorKey.currentContext?.findRenderObject() as RenderBox?;
  final Rect anchorRect = (box != null && box.hasSize)
      ? (box.localToGlobal(Offset.zero) & box.size)
      : Rect.zero;

  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, _, _) => _IssueFilterDialog(
      anchorRect: anchorRect,
      initial: filter,
      options: options,
      names: names,
      avatars: avatars,
      projectNames: projectNames,
      onChanged: onChanged,
    ),
    transitionBuilder: (_, _, _, child) => child,
  );
}

/// One selectable option within a scope.
class _Opt {
  const _Opt({required this.value, required this.label, required this.leading});
  final String value;
  final String label;
  final Widget leading;
}

class _IssueFilterDialog extends StatefulWidget {
  const _IssueFilterDialog({
    required this.anchorRect,
    required this.initial,
    required this.options,
    required this.names,
    required this.avatars,
    required this.projectNames,
    required this.onChanged,
  });

  final Rect anchorRect;
  final IssueFilter initial;
  final IssueFilterOptions options;
  final Map<String, String> names;
  final Map<String, String> avatars;
  final Map<String, String> projectNames;
  final ValueChanged<IssueFilter> onChanged;

  @override
  State<_IssueFilterDialog> createState() => _IssueFilterDialogState();
}

class _IssueFilterDialogState extends State<_IssueFilterDialog> {
  late IssueFilter _filter = widget.initial;
  IssueFilterFacet _scope = IssueFilterFacet.state;
  String _query = '';

  static const _facets = [
    IssueFilterFacet.state,
    IssueFilterFacet.assignee,
    IssueFilterFacet.priority,
    IssueFilterFacet.type,
    IssueFilterFacet.project,
  ];

  void _toggle(String value) {
    setState(() => _filter = _filter.toggle(_scope, value));
    widget.onChanged(_filter);
  }

  void _toggleArchived() {
    setState(
      () => _filter = _filter.copyWith(archivedOnly: !_filter.archivedOnly),
    );
    widget.onChanged(_filter);
  }

  void _clear() {
    if (_filter.isEmpty) return;
    setState(() => _filter = IssueFilter.empty);
    widget.onChanged(_filter);
  }

  void _close() {
    if (Navigator.of(context).canPop()) Navigator.of(context).pop();
  }

  String _scopeLabel(IssueFilterFacet f) => switch (f) {
    IssueFilterFacet.state => context.t('board.filterSection.status'),
    IssueFilterFacet.assignee => context.t('board.filterSection.assignee'),
    IssueFilterFacet.priority => context.t('board.filterSection.priority'),
    IssueFilterFacet.type => context.t('board.filterSection.type'),
    IssueFilterFacet.project => context.t('issues.project'),
  };

  IconData _scopeIcon(IssueFilterFacet f) => switch (f) {
    IssueFilterFacet.state => LucideIcons.circleDot,
    IssueFilterFacet.assignee => LucideIcons.user,
    IssueFilterFacet.priority => LucideIcons.flag,
    IssueFilterFacet.type => LucideIcons.shapes,
    IssueFilterFacet.project => LucideIcons.folder,
  };

  /// Builds the option list for the active scope.
  List<_Opt> _optionsFor(IssueFilterFacet f) {
    String name(String id) => widget.names[id] ?? id;
    String? avatar(String id) => widget.avatars[id];
    switch (f) {
      case IssueFilterFacet.state:
        return [
          for (final s in widget.options.states)
            _Opt(
              value: s,
              label: stateLabel(s),
              leading: _StateDot(state: s),
            ),
        ];
      case IssueFilterFacet.priority:
        return [
          for (final p in widget.options.priorities)
            _Opt(
              value: p,
              label: _facetLabel(context, 'priority', p),
              leading: SizedBox(
                width: 18,
                child: Center(child: PriorityFlag(priority: p)),
              ),
            ),
        ];
      case IssueFilterFacet.type:
        return [
          for (final t in widget.options.types)
            _Opt(
              value: t,
              label: _facetLabel(context, 'type', t),
              leading: TypeGlyph(type: t, size: 18),
            ),
        ];
      case IssueFilterFacet.assignee:
        return [
          if (widget.options.hasUnassigned)
            _Opt(
              value: IssueFilter.noAssignee,
              label: context.t('issues.unassigned'),
              leading: Icon(
                LucideIcons.userX,
                size: 18,
                color: AppColors.inkFaint,
              ),
            ),
          for (final id in widget.options.assignees)
            _Opt(
              value: id,
              label: name(id),
              leading: HiveAvatar(
                name: name(id),
                imageUrl: avatar(id),
                size: 20,
              ),
            ),
        ];
      case IssueFilterFacet.project:
        return [
          for (final id in widget.options.projects)
            _Opt(
              value: id,
              label: widget.projectNames[id] ?? id,
              leading: Icon(
                LucideIcons.folder,
                size: 17,
                color: AppColors.inkFaint,
              ),
            ),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = SearchTokens.of(Theme.of(context).brightness);
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    // Subtract the keyboard height so the panel (with its search field) rides
    // above the software keyboard instead of hiding the option list / footer.
    final insets = MediaQuery.viewInsetsOf(context);
    final compact = size.width < _kCompactBreakpoint;
    final anim = ModalRoute.of(context)!.animation!;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    const margin = 12.0;
    final panelWidth = compact
        ? math.min(380.0, size.width - margin * 2)
        : 360.0;

    final anchor = widget.anchorRect;
    double left = anchor.right - panelWidth;
    left = left.clamp(
      margin,
      math.max(margin, size.width - panelWidth - margin),
    );

    final belowTop = anchor.bottom + 8;
    final roomBelow =
        size.height - belowTop - margin - pad.bottom - insets.bottom;
    final roomAbove = anchor.top - 8 - margin - pad.top;
    final placeAbove = roomBelow < 280 && roomAbove > roomBelow;
    final maxHeight = (placeAbove ? roomAbove : roomBelow).clamp(220.0, 560.0);
    final top = placeAbove ? null : belowTop;
    final bottom = placeAbove ? (size.height - anchor.top + 8) : null;

    final panel = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: panelWidth, maxHeight: maxHeight),
      child: _shadowed(
        tokens,
        BorderRadius.circular(AppTheme.radiusPopover),
        _glassPanel(tokens),
      ),
    );

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _close,
            child: const SizedBox.expand(),
          ),
        ),
        Positioned(
          left: left,
          top: top,
          bottom: bottom,
          width: panelWidth,
          // FadeTransition, not Opacity in a builder: the fade only touches
          // the layer's alpha instead of rebuilding the panel every frame.
          child: FadeTransition(
            opacity: reduceMotion
                ? anim
                : anim.drive(CurveTween(curve: const Interval(0, 0.6))),
            child: AnimatedBuilder(
              animation: anim,
              builder: (_, child) {
                if (reduceMotion) return child!;
                final t = const Cubic(
                  0.34,
                  1.3,
                  0.64,
                  1,
                ).transform(anim.value.clamp(0.0, 1.0));
                return Transform.scale(
                  scale: 0.92 + 0.08 * t,
                  alignment: placeAbove
                      ? Alignment.bottomRight
                      : Alignment.topRight,
                  child: child,
                );
              },
              child: panel,
            ),
          ),
        ),
      ],
    );
  }

  Widget _shadowed(SearchTokens tokens, BorderRadius radius, Widget child) =>
      GlassPanelShadow(
        radius: radius,
        shadows: tokens.panelShadow,
        child: child,
      );

  Widget _glassPanel(SearchTokens tokens) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final content = Stack(
      children: [
        Material(type: MaterialType.transparency, child: _column(tokens)),
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _RimPainter(
                radius: AppTheme.radiusPopover,
                edge: tokens.edge,
                edgeSoft: tokens.edgeSoft,
              ),
            ),
          ),
        ),
      ],
    );
    return GlassContainer(
      useOwnLayer: true,
      quality: kPanelGlassQuality,
      clipBehavior: Clip.antiAlias,
      shape: const LiquidRoundedSuperellipse(
        borderRadius: AppTheme.radiusPopover,
      ),
      settings: liquidGlassPanelSettings(
        glassFill: tokens.glassFill,
        dark: dark,
      ),
      child: content,
    );
  }

  Widget _column(SearchTokens tokens) {
    final all = _optionsFor(_scope);
    final q = _query.trim().toLowerCase();
    final shown = q.isEmpty
        ? all
        : all.where((o) => o.label.toLowerCase().contains(q)).toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _field(tokens),
        _scopes(tokens),
        Flexible(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 150),
            child: shown.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 28,
                      horizontal: 18,
                    ),
                    child: Container(
                      alignment: Alignment.center,
                      height: 72,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 10,
                        children: [
                          HexMark(size: 34, color: tokens.inkFaint),
                          Text(
                            context.t('board.filterNoOptions'),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: tokens.inkFaint,
                              fontSize: AppType.label,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.builder(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.symmetric(
                      vertical: 6,
                      horizontal: 8,
                    ),
                    // shrinkWrap so the panel sizes to its content and then
                    // scrolls once the option list exceeds the available height
                    // — without it the list greedily fills the whole [maxHeight]
                    // (up to 560), leaving a large empty gap above the footer on
                    // tall windows (web). Matches board_filter_popup. The Flexible
                    // still caps the height, so long lists scroll rather than
                    // overflow.
                    shrinkWrap: true,
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final o = shown[i];
                      return _OptionRow(
                        tokens: tokens,
                        option: o,
                        selected: _filter.facet(_scope).contains(o.value),
                        onTap: () => _toggle(o.value),
                      );
                    },
                  ),
          ),
        ),
        _footer(tokens),
      ],
    );
  }

  Widget _field(SearchTokens tokens) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: tokens.hairline)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.search, size: 18, color: tokens.inkSoft),
          const SizedBox(width: 10),
          Expanded(
            child: Semantics(
              label: context.t(
                'board.filterSearch',
                variables: {'scope': _scopeLabel(_scope)},
              ),
              textField: true,
              child: TextField(
                autofocus: false,
                cursorColor: tokens.ink,
                onChanged: (v) => setState(() => _query = v),
                textInputAction: TextInputAction.search,
                style: TextStyle(
                  fontSize: AppType.body,
                  fontWeight: FontWeight.w500,
                  color: tokens.ink,
                ),
                decoration: InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  filled: false,
                  errorBorder: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  hintText: context.t(
                    'board.filterSearch',
                    variables: {'scope': _scopeLabel(_scope)},
                  ),
                  hintStyle: TextStyle(
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w400,
                    color: tokens.inkFaint,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _scopes(SearchTokens tokens) {
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: tokens.hairline)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(
          children: [
            for (final f in _facets) ...[
              _ScopeChip(
                tokens: tokens,
                icon: _scopeIcon(f),
                label: _scopeLabel(f),
                count: _filter.facet(f).length,
                active: _scope == f,
                onTap: () => setState(() {
                  _scope = f;
                  _query = '';
                }),
              ),
              const SizedBox(width: 7),
            ],
          ],
        ),
      ),
    );
  }

  Widget _footer(SearchTokens tokens) {
    final count = _filter.activeCount;
    // No vertical padding: the buttons' padded 48 dp hit areas give the bar
    // its height now (was 30 + 2 × 8), so the visible bar barely changes.
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 0, 10, 0),
      decoration: BoxDecoration(
        color: tokens.field,
        border: Border(top: BorderSide(color: tokens.hairline)),
      ),
      child: Row(
        children: [
          Text(
            context.t('board.activeFilters', variables: {'count': '$count'}),
            style: TextStyle(
              fontSize: AppType.caption,
              fontWeight: FontWeight.w600,
              color: tokens.inkSoft,
            ),
          ),
          const Spacer(),
          // Server-side "archived" facet: swaps the list to soft-deleted
          // issues (they are excluded from every default listing).
          TextButton.icon(
            onPressed: _toggleArchived,
            style: TextButton.styleFrom(
              foregroundColor: _filter.archivedOnly
                  ? AppColors.accentInk
                  : tokens.inkSoft,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: const Size(0, 30),
              tapTargetSize: MaterialTapTargetSize.padded,
              textStyle: TextStyle(
                fontSize: AppType.caption,
                fontWeight: _filter.archivedOnly
                    ? FontWeight.w700
                    : FontWeight.w600,
              ),
            ),
            icon: Icon(
              _filter.archivedOnly
                  ? LucideIcons.archiveRestore
                  : LucideIcons.archive,
              size: 14,
            ),
            label: Text(context.t('issues.filterArchived')),
          ),
          if (count > 0)
            TextButton(
              onPressed: _clear,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.accentInk,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.padded,
                textStyle: const TextStyle(
                  fontSize: AppType.caption,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: Text(context.t('board.clearFilters')),
            ),
        ],
      ),
    );
  }
}

class _OptionRow extends StatefulWidget {
  const _OptionRow({
    required this.tokens,
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final SearchTokens tokens;
  final _Opt option;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_OptionRow> createState() => _OptionRowState();
}

class _OptionRowState extends State<_OptionRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Semantics(
        button: true,
        selected: widget.selected,
        child: GestureDetector(
          onTap: widget.onTap,
          behavior: HitTestBehavior.opaque,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 1),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: widget.selected
                  ? t.selTint
                  : (_hover ? t.rowHover : Colors.transparent),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: Center(child: widget.option.leading),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.option.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppType.label,
                      fontWeight: FontWeight.w600,
                      color: t.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  widget.selected
                      ? LucideIcons.circleCheckBig
                      : LucideIcons.circle,
                  size: 18,
                  color: widget.selected ? AppColors.accentInk : t.inkFaint,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ScopeChip extends StatelessWidget {
  const _ScopeChip({
    required this.tokens,
    required this.icon,
    required this.label,
    required this.count,
    required this.active,
    required this.onTap,
  });

  final SearchTokens tokens;
  final IconData icon;
  final String label;
  final int count;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = active ? AppColors.accentStrong : tokens.inkSoft;
    return Semantics(
      button: true,
      selected: active,
      child: HoverBuilder(
        builder: (context, hovered) => GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 130),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
              color: active
                  ? AppColors.accentSoft
                  : withHoverWash(tokens.field, hovered),
              borderRadius: BorderRadius.circular(AppTheme.radiusPill),
              border: Border.all(
                color: active ? AppColors.accentLine : tokens.hairline,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: fg),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: AppType.label,
                    fontWeight: FontWeight.w600,
                    color: active ? AppColors.accentInk : tokens.ink,
                  ),
                ),
                if (count > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    constraints: const BoxConstraints(minWidth: 16),
                    height: 16,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: AppColors.accent,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '$count',
                      style: TextStyle(
                        fontFamily: AppTheme.fontMono,
                        fontSize: AppType.caption,
                        fontWeight: FontWeight.w700,
                        color: AppColors.onAccent,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StateDot extends StatelessWidget {
  const _StateDot({required this.state});
  final String state;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        color: AppColors.stateColor(state.toUpperCase()),
        shape: BoxShape.circle,
      ),
    );
  }
}

/// Localised label for an enum-like [code] under [prefix] (`type`/`priority`),
/// humanising the raw code when no translation exists.
String _facetLabel(BuildContext context, String prefix, String code) {
  final key = '$prefix.${code.toLowerCase()}';
  final value = context.t(key);
  if (value != key) return value;
  return code
      .split(RegExp(r'[_ ]'))
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
      .join(' ');
}

/// 1px specular rim — matches the global search / board-filter panels.
class _RimPainter extends CustomPainter {
  _RimPainter({
    required this.radius,
    required this.edge,
    required this.edgeSoft,
  });
  final double radius;
  final Color edge;
  final Color edgeSoft;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.5),
      Radius.circular(radius),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = ui.Gradient.linear(
        rect.topLeft,
        rect.bottomRight,
        [edge, edgeSoft, Colors.transparent, edgeSoft],
        const [0.0, 0.28, 0.52, 1.0],
      );
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_RimPainter old) =>
      old.radius != radius || old.edge != edge || old.edgeSoft != edgeSoft;
}
