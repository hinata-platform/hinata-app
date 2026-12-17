import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/api/api_client.dart';
import '../../core/repositories/board_repository.dart';
import '../../core/i18n/i18n.dart';
import '../../core/models/work_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/glass_popup_menu.dart';
import '../../core/widgets/project_picker.dart';
import '../deletion/delete_flows.dart';
import '../sprint/modals/glass_modal.dart';
import 'board_columns_editor.dart';
import 'board_edit_cubit.dart';
import '../../core/theme/app_type.dart';

/// Opens the board's options (rename, projects, columns, delete) as the glass
/// menu, grown out of the trigger, and runs the chosen action. Shared by the
/// board overview and the project-boards list so gating, design and flows stay
/// identical. Pass the trigger's own [context] (e.g. via a Builder) so the
/// menu anchors to it. Only call when the user may manage the board — the
/// server re-checks.
///
/// A list showing the board does **not** need to be told: renaming, re-scoping
/// and deleting all announce themselves on `BoardEvents`, which every list of
/// boards listens to. [onChanged] is for a caller that has to do something
/// *else* afterwards — re-fetch the one board it is showing, say — and
/// [onDeleted] for one that has to leave the page the board was on.
Future<void> openBoardManageMenu(
  BuildContext context, {
  required AgileBoard board,
  Future<void> Function()? onChanged,
  Future<void> Function()? onDeleted,
}) async {
  final box = context.findRenderObject() as RenderBox?;
  if (box == null || !box.hasSize) return;
  final action = await showGlassMenu<String>(
    context: context,
    anchorRect: box.localToGlobal(Offset.zero) & box.size,
    width: 240,
    items: [
      GlassMenuItem(
        value: 'rename',
        label: context.t('board.renameBoard'),
        leading: const Icon(LucideIcons.pencil, size: 16),
      ),
      GlassMenuItem(
        value: 'projects',
        label: context.t('board.editProjects'),
        leading: const Icon(LucideIcons.folderKanban, size: 16),
      ),
      GlassMenuItem(
        value: 'columns',
        label: context.t('board.editColumns'),
        leading: const Icon(LucideIcons.columns3, size: 16),
      ),
      // Set apart and in red: the one row that cannot be taken back without
      // the confirmation that follows it.
      GlassMenuItem(
        value: 'delete',
        label: context.t('board.deleteBoard'),
        color: AppColors.dangerInkOnGlass,
        dividerAbove: true,
        leading: Icon(
          LucideIcons.trash2,
          size: 16,
          color: AppColors.dangerInkOnGlass,
        ),
      ),
    ],
  );
  if (!context.mounted || action == null) return;
  if (action == 'rename') {
    final renamed = await _showRenameBoardModal(context, board);
    if (renamed == true) await onChanged?.call();
  } else if (action == 'projects') {
    final changed = await _editBoardProjects(context, board);
    if (changed) await onChanged?.call();
  } else if (action == 'columns') {
    final changed = await showBoardColumnsEditor(context, board);
    // The one action no list can see, so no broadcast carries it: only the
    // caller showing this board knows its columns moved.
    if (changed == true) await onChanged?.call();
  } else if (action == 'delete') {
    final deleted = await showDeleteBoardFlow(
      context,
      boardId: board.id,
      boardName: board.name,
    );
    if (deleted == true) await (onDeleted ?? onChanged)?.call();
  }
}

/// Liquid-Glass "Rename board" modal. Returns true if the board was renamed.
Future<bool?> _showRenameBoardModal(BuildContext context, AgileBoard board) {
  final repo = context.read<BoardRepository>();
  return showGlassModal<bool>(
    context,
    width: 460,
    builder: (_) => BlocProvider(
      create: (_) => BoardEditCubit(repo),
      child: _RenameBoardBody(board: board),
    ),
  );
}

/// Changes which projects a board spans — the surface that turns an existing
/// single-project board into a cross-project one (and back).
///
/// Opens the project picker straight from the menu, anchored where the menu was:
/// choosing projects *is* the whole interaction, so wrapping it in a modal would
/// only add a second layer of chrome around the same list. The picker's own
/// confirm button ends it, and the board is patched from the result.
///
/// Returns whether the span actually changed.
Future<bool> _editBoardProjects(BuildContext context, AgileBoard board) async {
  final box = context.findRenderObject() as RenderBox?;
  final anchor = (box != null && box.hasSize)
      ? box.localToGlobal(Offset.zero) & box.size
      : Rect.zero;
  final picked = await showProjectPicker(
    context,
    anchorRect: anchor,
    selected: {...board.projectIds},
    titleKey: 'board.editProjectsTitle',
  );
  if (picked == null || !context.mounted) return false;

  final ids = [for (final project in picked) project.id];
  final unchanged =
      ids.length == board.projectIds.length &&
      ids.toSet().containsAll(board.projectIds);
  if (ids.isEmpty || unchanged) return false;

  // A flow without a screen of its own: its cubit lives for the one change.
  final edit = BoardEditCubit(context.read<BoardRepository>());
  try {
    await edit.updateProjects(board.id, ids);
    return true;
  } on ApiFailure catch (failure) {
    if (context.mounted) {
      showGlassToast(
        context,
        context.t(failure.message),
        kind: GlassToastKind.error,
      );
    }
    return false;
  } finally {
    unawaited(edit.close());
  }
}

class _RenameBoardBody extends StatefulWidget {
  const _RenameBoardBody({required this.board});

  final AgileBoard board;

  @override
  State<_RenameBoardBody> createState() => _RenameBoardBodyState();
}

class _RenameBoardBodyState extends State<_RenameBoardBody> {
  late final TextEditingController _name = TextEditingController(
    text: widget.board.name,
  );
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<BoardEditCubit>().rename(widget.board.id, name);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiFailure catch (failure) {
      setState(() {
        _busy = false;
        _error = failure.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlassModalHeader(
          icon: LucideIcons.pencil,
          title: context.t('board.renameTitle'),
          subtitle: context.t('board.renameSubtitle'),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 6, 22, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GlassField(
                  label: context.t('board.name'),
                  child: TextField(
                    controller: _name,
                    autofocus: true,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _save(),
                    decoration: glassInputDecoration(),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: TextStyle(
                      color: AppColors.dangerInk,
                      fontSize: AppType.label,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        GlassModalFooter(
          confirmLabel: context.t('common.save'),
          busy: _busy,
          onConfirm: _name.text.trim().isEmpty ? null : _save,
        ),
      ],
    );
  }
}
