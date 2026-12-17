import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/widgets/hive_empty_state.dart';
import '../../core/widgets/hive_loader.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:wolt_modal_sheet/wolt_modal_sheet.dart';

import '../../core/api/api_client.dart';
import '../../core/blocs/auth_bloc.dart';
import '../../core/blocs/fetch_cubit.dart';
import '../../core/events/board_events.dart';
import '../../core/i18n/i18n.dart';
import '../../core/models/work_models.dart';
import '../../core/responsive/responsive.dart';
import '../../core/theme/app_colors.dart';
import '../shell/page_chrome.dart';
import '../sprint/modals/glass_modal.dart'
    show
        glassWoltDialogShape,
        glassWoltSheetShape,
        glassWoltSurface,
        kGlassPopoverBreakpoint;
import 'board_edit_cubit.dart';
import 'board_links.dart';
import 'board_card.dart';
import 'load_when_shown.dart';
import 'project_boards_cubit.dart';
import '../../core/repositories/board_repository.dart';
import '../../core/repositories/project_repository.dart';
import '../../core/repositories/team_repository.dart';
import '../../core/theme/app_type.dart';

/// Lists all boards for a single project and allows creating new ones.
class ProjectBoardsScreen extends StatelessWidget {
  const ProjectBoardsScreen({super.key, required this.projectId});

  final String projectId;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => ProjectBoardsCubit(
      boards: context.read<BoardRepository>(),
      projects: context.read<ProjectRepository>(),
      teams: context.read<TeamRepository>(),
      projectId: projectId,
      me: () => context.read<AuthBloc>().state.user,
    ),
    child: _ProjectBoards(projectId: projectId),
  );
}

class _ProjectBoards extends StatefulWidget {
  const _ProjectBoards({required this.projectId});

  final String projectId;

  @override
  State<_ProjectBoards> createState() => _ProjectBoardsState();
}

class _ProjectBoardsState extends State<_ProjectBoards>
    with LoadWhenShown<_ProjectBoards> {
  late final ProjectBoardsCubit _cubit = context.read<ProjectBoardsCubit>();

  /// Re-fetch when the set of boards changes anywhere in the app — a board
  /// created or deleted from the overview belongs in this project's list too.
  StreamSubscription<void>? _boardSub;

  @override
  void initState() {
    super.initState();
    _boardSub = BoardEvents.instance.changes.listen((_) => markStale());
  }

  @override
  void dispose() {
    _boardSub?.cancel();
    super.dispose();
  }

  /// Read once the list is on screen, see [LoadWhenShown].
  @override
  Future<void> loadShown() => _cubit.load();

  Future<void> _showCreate() async {
    final boards = context.read<BoardRepository>();
    final projectName = _cubit.state.data?.projectName ?? '';
    await WoltModalSheet.show<AgileBoard?>(
      context: context,
      pageContentDecorator: glassWoltSurface,
      modalTypeBuilder: (context) =>
          MediaQuery.sizeOf(context).width >= kGlassPopoverBreakpoint
          ? const WoltDialogType(shapeBorder: glassWoltDialogShape)
          : const WoltBottomSheetType(shapeBorder: glassWoltSheetShape),
      pageListBuilder: (modalContext) => [
        WoltModalSheetPage(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          hasTopBarLayer: false,
          child: BlocProvider(
            create: (_) => BoardEditCubit(boards),
            child: _CreateBoardBody(
              projectId: widget.projectId,
              projectName: projectName,
            ),
          ),
        ),
      ],
    );
    // Nothing to do with `created`: createBoard broadcasts on BoardEvents and
    // this screen reloads from that, whichever screen the board was made on.
  }

  @override
  Widget build(BuildContext context) {
    final myId = context.read<AuthBloc>().state.user?.id;
    return BlocBuilder<ProjectBoardsCubit, FetchState<ProjectBoardsData>>(
      bloc: _cubit,
      builder: (context, state) {
        final projectName = state.data?.projectName ?? '';
        final boardList = state.data?.boards ?? const <AgileBoard>[];
        final canManageProject = state.data?.canManageProject ?? false;
        return PageChrome(
          title: projectName.isNotEmpty
              ? projectName
              : context.t('board.boards'),
          child: RefreshIndicator(
            onRefresh: _cubit.load,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    context.pageGutter,
                    16 + context.topGutter,
                    context.pageGutter,
                    8,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Row(
                      children: [
                        Expanded(
                          // The project name already heads the shell bar via
                          // PageChrome — only the section title lives here.
                          child: Text(
                            context.t('board.boards'),
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        FilledButton.icon(
                          onPressed: _showCreate,
                          style: FilledButton.styleFrom(
                            textStyle: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: AppType.label,
                            ),
                          ),
                          icon: const Icon(LucideIcons.plus, size: 18),
                          label: Text(context.t('board.newBoard')),
                        ),
                      ],
                    ),
                  ),
                ),
                // Also before the first read: the list starts unread and only
                // reads once it is on screen.
                if (boardList.isEmpty &&
                    state.errorKey == null &&
                    (state.isLoading || !state.hasData))
                  const SliverFillRemaining(child: Center(child: HiveLoader()))
                else if (state.errorKey != null && boardList.isEmpty)
                  SliverFillRemaining(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            context.t(state.errorKey!),
                            style: TextStyle(color: AppColors.textSecondary),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed: _cubit.load,
                            child: Text(context.t('common.retry')),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (boardList.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: context.pageGutter,
                        vertical: 24,
                      ),
                      child: Center(
                        child: HiveEmptyState(
                          title: context.t('board.title'),
                          message: context.t('board.emptyProject'),
                          action: FilledButton.icon(
                            onPressed: _showCreate,
                            style: FilledButton.styleFrom(),
                            icon: const Icon(LucideIcons.plus, size: 18),
                            label: Text(context.t('board.newBoard')),
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  SliverLayoutBuilder(
                    builder: (context, room) => SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        context.pageGutter,
                        context.pageGutter,
                        context.pageGutter,
                        context.pageGutter + context.bottomGutter,
                      ),
                      sliver: SliverGrid(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: context.gridColumns(
                            minTileWidth: 280,
                            width: room.crossAxisExtent,
                          ),
                          mainAxisSpacing: 16,
                          crossAxisSpacing: 16,
                          mainAxisExtent: context.tileExtent(150),
                        ),
                        delegate: SliverChildBuilderDelegate((context, index) {
                          final board = boardList[index];
                          final canManage =
                              canManageProject ||
                              (myId != null && board.ownerId == myId);
                          return BoardCard(
                            board: board,
                            // This project goes without saying; a board that
                            // spans more says how many.
                            detail: board.projectIds.length > 1
                                ? context.t(
                                    'board.projects',
                                    variables: {
                                      'count': '${board.projectIds.length}',
                                    },
                                  )
                                : '',
                            canManage: canManage,
                            // Under this project's boards, so back returns here.
                            onOpen: () => context.go(
                              projectBoardLocation(widget.projectId, board.id),
                            ),
                          );
                        }, childCount: boardList.length),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CreateBoardBody extends StatefulWidget {
  const _CreateBoardBody({required this.projectId, required this.projectName});

  final String projectId;

  /// Empty while the project has not been read yet.
  final String projectName;

  @override
  State<_CreateBoardBody> createState() => _CreateBoardBodyState();
}

class _CreateBoardBodyState extends State<_CreateBoardBody> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        24,
        24,
        32 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.t('board.newBoard'),
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            if (widget.projectName.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                context.t(
                  'board.forProject',
                  variables: {'project': widget.projectName},
                ),
                style: TextStyle(
                  fontSize: AppType.label,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 20),
            TextFormField(
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(labelText: context.t('board.name')),
              validator: (value) => (value == null || value.trim().isEmpty)
                  ? context.t('errors.required')
                  : null,
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: AppColors.dangerInk),
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(),
              child: _saving
                  ? SizedBox(
                      width: 22,
                      height: 22,
                      child: HiveLoader(
                        strokeWidth: 2,
                        color: AppColors.onAccent,
                      ),
                    )
                  : Text(context.t('common.create')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final board = await context.read<BoardEditCubit>().create(
        _name.text.trim(),
        [widget.projectId],
      );
      if (mounted) Navigator.of(context).pop(board);
    } on ApiFailure catch (failure) {
      setState(() {
        _saving = false;
        _error = failure.message;
      });
    }
  }
}
