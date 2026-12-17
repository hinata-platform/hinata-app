import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/i18n/i18n.dart';
import '../../core/models/work_models.dart';
import '../../core/repositories/issue_repository.dart';
import '../../core/widgets/glass_popup_menu.dart';
import '../../core/widgets/tile_options_button.dart';
import '../sprint/modals/glass_modal.dart' show showGlassToast, GlassToastKind;
import 'issue_detail_sheet.dart' show issueWebLink;

/// One row of an issue card's options, above "Copy link": what the surface
/// the card sits on can do with the issue. A row with [children] opens them
/// as a card over the menu (the columns a board card can move to).
class IssueCardAction {
  const IssueCardAction({
    required this.label,
    required this.icon,
    this.onSelected,
    this.children,
  }) : assert(
         (onSelected == null) != (children == null),
         'A row either acts or opens more rows.',
       );

  final String label;
  final IconData icon;
  final VoidCallback? onSelected;
  final List<IssueCardAction>? children;
}

/// The "…" of an issue card: the options of [issue] in the glass menu, grown
/// out of the button. See [showIssueCardMenu] for what it lists.
class IssueCardOptionsButton extends StatelessWidget {
  const IssueCardOptionsButton({
    super.key,
    required this.issue,
    this.actions = const [],
    this.onMenuOpen,
  });

  final Issue issue;
  final List<IssueCardAction> actions;

  /// Told true when the menu opens and false once it is closed, for a card
  /// that keeps its "…" in sight while its menu is up.
  final ValueChanged<bool>? onMenuOpen;

  @override
  Widget build(BuildContext context) => TileOptionsButton(
    tooltip: context.t('issues.moreActions'),
    tucked: false,
    onPressed: (anchor) async {
      final box = anchor.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return;
      onMenuOpen?.call(true);
      try {
        await showIssueCardMenu(
          anchor,
          issue: issue,
          anchorRect: box.localToGlobal(Offset.zero) & box.size,
          actions: actions,
        );
      } finally {
        onMenuOpen?.call(false);
      }
    },
  );
}

/// Opens the options of [issue] as the glass menu at [anchorRect] (global):
/// the surface's own [actions] first, then "Copy link", which every issue
/// card has. Used by the "…" button and by a right click on the card, so
/// both list the same rows.
Future<void> showIssueCardMenu(
  BuildContext context, {
  required Issue issue,
  required Rect anchorRect,
  List<IssueCardAction> actions = const [],
}) async {
  // Every row is found again by its path: "0" for the first action, "0.2" for
  // the third row its card opens.
  final byPath = <String, VoidCallback>{};
  List<GlassMenuEntry<String>> rows(List<IssueCardAction> of, String prefix) {
    return [
      for (final (i, action) in of.indexed)
        GlassMenuItem<String>(
          value: '$prefix$i',
          label: action.label,
          leading: Icon(action.icon, size: 16),
          submenu: action.children == null
              ? null
              : rows(action.children!, '$prefix$i.'),
        ),
    ];
  }

  void index(List<IssueCardAction> of, String prefix) {
    for (final (i, action) in of.indexed) {
      if (action.onSelected != null) byPath['$prefix$i'] = action.onSelected!;
      if (action.children != null) index(action.children!, '$prefix$i.');
    }
  }

  index(actions, '');
  const copy = 'copy';
  final chosen = await showGlassMenu<String>(
    context: context,
    anchorRect: anchorRect,
    width: 250,
    items: [
      ...rows(actions, ''),
      GlassMenuItem(
        value: copy,
        label: context.t('issues.copyLink'),
        leading: const Icon(LucideIcons.link, size: 16),
        dividerAbove: actions.isNotEmpty,
      ),
    ],
  );
  if (chosen == null || !context.mounted) return;
  if (chosen == copy) {
    final link = issueWebLink(
      context.read<IssueRepository>().apiBaseUrl,
      issue.linkId,
    );
    await Clipboard.setData(ClipboardData(text: link));
    if (context.mounted) {
      showGlassToast(
        context,
        context.t('issues.linkCopied'),
        kind: GlassToastKind.success,
      );
    }
    return;
  }
  byPath[chosen]?.call();
}

/// Opens [showIssueCardMenu] at the pointer of a right click on a card.
Future<void> showIssueCardMenuAt(
  BuildContext context,
  TapUpDetails details, {
  required Issue issue,
  List<IssueCardAction> actions = const [],
}) => showIssueCardMenu(
  context,
  issue: issue,
  anchorRect: details.globalPosition & const Size(1, 1),
  actions: actions,
);
