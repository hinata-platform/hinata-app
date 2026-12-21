import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/api/api_client.dart';
import '../../../core/repositories/git_repository.dart';
import '../../../core/i18n/i18n.dart';
import '../../../core/models/git_dev_info.dart';
import '../../../core/models/work_models.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/hex_mark.dart';
import '../../../core/widgets/secret_reveal.dart';
import '../../sprint/modals/glass_modal.dart';
import '../git_tokens.dart';
import '../widgets/provider_glyph.dart';
import 'git_settings_cubit.dart';
import '../../../core/widgets/hive_widgets.dart' show backArrow, forwardChevron;
import '../../../core/theme/app_type.dart';

part 'connect_repo_wizard.data.dart';
part 'connect_repo_wizard.widgets.dart';

/// Opens the Liquid-Glass connect wizard. Resolves to the updated [Project]
/// (with `git` set) once a repository is linked, or `null` if cancelled.
Future<Project?> showConnectRepoWizard(
  BuildContext context, {
  required Project project,
  bool startToken = false,
}) {
  return showGlassModal<Project>(
    context,
    width: 640,
    // The modal is its own route and does not inherit the opener's providers.
    builder: (modalContext) => BlocProvider(
      create: (context) => GitSettingsCubit(context.read<GitRepository>()),
      child: _ConnectRepoWizard(project: project, startToken: startToken),
    ),
  );
}

class _ConnectRepoWizard extends StatefulWidget {
  const _ConnectRepoWizard({required this.project, required this.startToken});

  final Project project;
  final bool startToken;

  @override
  State<_ConnectRepoWizard> createState() => _ConnectRepoWizardState();
}

class _ConnectRepoWizardState extends State<_ConnectRepoWizard> {
  late _Step _step = widget.startToken ? _Step.token : _Step.provider;
  GitProvider? _provider;
  bool _busy = false;

  // Real OAuth: the in-flight session state + the consent URL (for re-opening)
  // while we wait for the browser round-trip to complete.
  bool _awaiting = false;
  String? _state;
  String? _authUrl;

  // Set when the backend reports no OAuth app is registered for the chosen
  // provider yet — we surface a clear "an admin must set this up" panel instead
  // of silently dropping to the manual URL + token method.
  bool _unavailable = false;

  List<GitOwner> _owners = const [];
  GitOwner? _owner;
  List<GitRepo> _repos = const [];

  /// Names of the repos picked in the repo step. Several can be connected in
  /// one go; the server skips any that are connected already.
  final Set<String> _selected = {};
  String _query = '';
  final _repoScroll = ScrollController();

  final _urlCtrl = TextEditingController();
  final _tokenCtrl = TextEditingController();

  GitSettingsCubit get _git => context.read<GitSettingsCubit>();
  String get _pid => widget.project.id;

  @override
  void dispose() {
    _urlCtrl.dispose();
    _tokenCtrl.dispose();
    _repoScroll.dispose();
    super.dispose();
  }

  void _toast(String message, {GlassToastKind kind = GlassToastKind.error}) {
    showGlassToast(context, message, kind: kind);
  }

  void _pickProvider(GitProvider p) {
    setState(() {
      _provider = p;
      _owner = null;
      _selected.clear();
      _owners = const [];
      _repos = const [];
      _unavailable = false;
      _step = _Step.authorize;
    });
  }

  Future<void> _authorize() async {
    final provider = _provider;
    if (provider == null) return;
    setState(() {
      _busy = true;
      _awaiting = false;
      _unavailable = false;
    });
    try {
      // Real server-brokered OAuth: get the provider consent URL + session state,
      // open it in the browser, then poll until the callback has exchanged the
      // code for a token. Owners/repos are then fetched with the real token.
      final start = await _git.oauthStart(_pid, provider.id);
      if (!mounted) return;
      if (!start.available ||
          start.authorizeUrl == null ||
          start.state == null) {
        // No OAuth app is registered for this provider yet. This is a
        // platform-wide, admin-only setup — surface a clear explanation
        // (works for non-admins too) instead of silently dropping to the
        // manual URL + token method.
        setState(() => _unavailable = true);
        return;
      }
      _state = start.state;
      _authUrl = start.authorizeUrl;
      final launched = await launchUrl(
        Uri.parse(start.authorizeUrl!),
        mode: LaunchMode.externalApplication,
      );
      if (!mounted) return;
      if (!launched) {
        _toast(
          context.t(
            'git.connect.browserOpenError',
            variables: {'provider': provider.label},
          ),
        );
        return;
      }
      setState(() => _awaiting = true);
      final ok = await _pollAuthorization(start.state!);
      if (!mounted) return;
      if (!ok) {
        _toast(
          context.t('git.connect.notCompleted'),
          kind: GlassToastKind.warning,
        );
        setState(() => _awaiting = false);
        return;
      }
      final owners = await _git.owners(_pid, provider.id, state: _state);
      if (!mounted) return;
      _awaiting = false;
      if (owners.length == 1) {
        _owner = owners.single;
        await _loadRepos();
        if (!mounted) return;
        setState(() => _step = _Step.repo);
      } else {
        setState(() {
          _owners = owners;
          _step = _Step.owner;
        });
      }
    } catch (e) {
      _toast(_message(e));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _awaiting = false;
        });
      }
    }
  }

  /// Polls the OAuth session (~3 min) while the user completes consent in the
  /// browser. Returns true once authorized, false on error/timeout.
  Future<bool> _pollAuthorization(String state) async {
    for (var i = 0; i < 120; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      if (!mounted) return false;
      try {
        final status = await _git.oauthSession(state);
        if (status.authorized) return true;
        if (status.failed) return false;
      } catch (_) {
        // Transient (e.g. session not yet visible) — keep polling.
      }
    }
    return false;
  }

  Future<void> _pickOwner(GitOwner owner) async {
    setState(() {
      _owner = owner;
      _selected.clear();
      _busy = true;
    });
    try {
      await _loadRepos();
      if (mounted) setState(() => _step = _Step.repo);
    } catch (e) {
      _toast(_message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadRepos() async {
    final provider = _provider!;
    final repos = await _git.repos(
      _pid,
      provider.id,
      _owner!.id,
      state: _state,
    );
    _repos = repos;
  }

  Future<void> _connect() async {
    final provider = _provider;
    final owner = _owner;
    // In list order, so the first picked-from-the-top repo becomes the
    // primary connection when the project has none yet.
    final repos = [
      for (final r in _repos)
        if (_selected.contains(r.name)) r.name,
    ];
    if (provider == null || owner == null || repos.isEmpty) return;
    setState(() => _busy = true);
    try {
      final updated = await _git.connect(
        _pid,
        provider: provider.id,
        owner: owner.id,
        repos: repos,
        state: _state,
      );
      if (mounted) Navigator.of(context).pop(updated);
    } catch (e) {
      _toast(_message(e));
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The URLs typed into the URL field: one per line (commas and spaces
  /// separate them too), blanks dropped.
  List<String> get _repoUrls => _urlCtrl.text
      .split(RegExp(r'[\s,]+'))
      .map((u) => u.trim())
      .where((u) => u.isNotEmpty)
      .toList();

  Future<void> _connectToken() async {
    final urls = _repoUrls;
    final token = _tokenCtrl.text.trim();
    if (urls.isEmpty || token.isEmpty) return;
    setState(() => _busy = true);
    try {
      final updated = await _git.connectToken(
        _pid,
        repoUrls: urls,
        token: token,
      );
      if (mounted) Navigator.of(context).pop(updated);
    } catch (e) {
      _toast(_message(e));
      if (mounted) setState(() => _busy = false);
    }
  }

  String _message(Object e) =>
      e is ApiFailure ? e.message : context.t('git.genericError');

  bool get _canFinish => switch (_step) {
    _Step.token => _repoUrls.isNotEmpty && _tokenCtrl.text.trim().isNotEmpty,
    _Step.repo => _selected.isNotEmpty,
    _ => false,
  };

  void _back() {
    setState(() {
      _step = switch (_step) {
        _Step.authorize => _Step.provider,
        _Step.owner => _Step.authorize,
        _Step.repo => _owners.length > 1 ? _Step.owner : _Step.authorize,
        _ => _step,
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _header(),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 12),
            child: _body(),
          ),
        ),
        _footer(),
      ],
    );
  }

  Widget _header() {
    final p = widget.project;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 20, 14, 8),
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
            child: Icon(
              LucideIcons.gitBranch,
              size: 20,
              color: AppColors.accentInk,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.t('git.connect.title'),
                  style: const TextStyle(
                    fontFamily: AppTheme.fontBrand,
                    fontSize: AppType.heading,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text:
                            '${context.t('git.connect.linkPrefix')}${p.name} ',
                      ),
                      TextSpan(
                        text: '(${p.key})',
                        style: const TextStyle(fontFamily: AppTheme.fontMono),
                      ),
                      TextSpan(text: context.t('git.connect.linkSuffix')),
                    ],
                  ),
                  maxLines: 2,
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
          IconButton(
            tooltip: context.t('git.connect.close'),
            icon: Icon(LucideIcons.x, size: 20, color: AppColors.inkSoft),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    );
  }

  Widget _body() {
    return switch (_step) {
      _Step.provider => _providerStep(),
      _Step.authorize => _authorizeStep(),
      _Step.owner => _ownerStep(),
      _Step.repo => _repoStep(),
      _Step.token => _tokenStep(),
    };
  }

  // ── step rail ──────────────────────────────────────────────────────────
  Widget _stepRail() {
    final p = _provider;
    final steps = <(_Step, String)>[
      (_Step.provider, context.t('git.connect.stepProvider')),
      (_Step.authorize, context.t('git.connect.stepAuthorize')),
      (
        _Step.owner,
        p == null ? context.t('git.connect.stepOwner') : _cap(p.ownerWord),
      ),
      (
        _Step.repo,
        p == null ? context.t('git.connect.stepRepository') : _cap(p.unit),
      ),
    ];
    final currentIdx = steps.indexWhere((s) => s.$1 == _step);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // On a phone four labels do not fit: only the current step keeps
          // its name, the others show their number (and still announce it).
          final compact = constraints.maxWidth < _railLabelsMinWidth;
          return Row(
            children: [
              for (var i = 0; i < steps.length; i++) ...[
                if (i > 0)
                  Container(
                    width: 20,
                    height: 2,
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      color: AppColors.hairline,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                if (compact && i != currentIdx)
                  _stepChip(i, steps[i].$2, currentIdx, showLabel: false)
                else
                  Flexible(child: _stepChip(i, steps[i].$2, currentIdx)),
              ],
            ],
          );
        },
      ),
    );
  }

  /// Below this width the step rail names only the current step.
  static const double _railLabelsMinWidth = 460;

  Widget _stepChip(
    int index,
    String label,
    int currentIdx, {
    bool showLabel = true,
  }) {
    final done = index < currentIdx;
    final on = index == currentIdx;
    final bg = done
        ? AppColors.success
        : on
        ? AppColors.primary
        : AppColors.canvas2;
    final fg = (done || on) ? Colors.white : AppColors.inkSoft;
    final chip = Row(
      key: ValueKey('git.connect.step.$index'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 20,
          height: 20,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
          child: done
              ? const Icon(LucideIcons.check, size: 12, color: Colors.white)
              : Text(
                  '${index + 1}',
                  style: TextStyle(
                    fontSize: AppType.caption,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
        ),
        if (showLabel) ...[
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppType.caption,
                fontWeight: FontWeight.w600,
                color: on ? AppColors.ink : AppColors.inkFaint,
              ),
            ),
          ),
        ],
      ],
    );
    return showLabel
        ? chip
        : Semantics(
            label: '${index + 1}. $label',
            excludeSemantics: true,
            child: chip,
          );
  }

  // ── provider step ──────────────────────────────────────────────────────
  Widget _providerStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _stepRail(),
        LayoutBuilder(
          builder: (context, c) {
            final twoCol = c.maxWidth >= 460;
            final cards = [
              for (final p in GitProvider.values) _providerCard(p),
            ];
            if (!twoCol) {
              return Column(
                children: [
                  for (var i = 0; i < cards.length; i++) ...[
                    if (i > 0) const SizedBox(height: 12),
                    cards[i],
                  ],
                ],
              );
            }
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final card in cards)
                  SizedBox(width: (c.maxWidth - 12) / 2, child: card),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        _hint(
          icon: LucideIcons.server,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: context.t('git.connect.selfManagedPrefix')),
                _linkSpan(
                  context.t('git.connect.urlTokenLink'),
                  () => setState(() => _step = _Step.token),
                ),
                TextSpan(text: context.t('git.connect.selfManagedSuffix')),
              ],
            ),
            style: TextStyle(
              fontSize: AppType.caption,
              height: 1.5,
              color: AppColors.inkSoft,
            ),
          ),
        ),
      ],
    );
  }

  Widget _providerCard(GitProvider p) {
    return _CardButton(
      onTap: () => _pickProvider(p),
      child: Row(
        children: [
          ProviderGlyph(provider: p, size: 38),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  p.label,
                  style: const TextStyle(
                    fontFamily: AppTheme.fontBrand,
                    fontWeight: FontWeight.w700,
                    fontSize: AppType.body,
                  ),
                ),
                Text(
                  p.host,
                  style: TextStyle(
                    fontSize: AppType.caption,
                    color: AppColors.inkFaint,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: AppColors.accentSoft,
              borderRadius: BorderRadius.circular(AppTheme.radiusPill),
            ),
            child: Text(
              'OAuth',
              style: TextStyle(
                fontSize: AppType.caption,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
                color: AppColors.accentInk,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── awaiting browser consent ───────────────────────────────────────────
  Widget _awaitingStep(GitProvider p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _stepRail(),
        const SizedBox(height: 6),
        _hint(
          icon: LucideIcons.externalLink,
          child: Text(
            context.t(
              'git.connect.awaitingHint',
              variables: {'provider': p.label},
            ),
            style: TextStyle(
              fontSize: AppType.caption,
              height: 1.5,
              color: AppColors.inkSoft,
            ),
          ),
        ),
        const SizedBox(height: 22),
        Center(
          child: SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
              color: AppColors.primary,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Center(
          child: Text(
            context.t(
              'git.connect.awaitingWaiting',
              variables: {'provider': p.label},
            ),
            style: TextStyle(fontSize: AppType.label, color: AppColors.inkSoft),
          ),
        ),
        const SizedBox(height: 14),
        Center(
          child: TextButton.icon(
            onPressed: () {
              final url = _authUrl;
              if (url != null) {
                launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
              }
            },
            icon: Icon(
              LucideIcons.refreshCw,
              size: 14,
              color: AppColors.inkSoft,
            ),
            label: Text(
              context.t('git.connect.reopenAuth'),
              style: TextStyle(color: AppColors.inkSoft),
            ),
          ),
        ),
      ],
    );
  }

  // ── OAuth app not registered yet ───────────────────────────────────────
  Widget _unavailableStep(GitProvider p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _stepRail(),
        const SizedBox(height: 6),
        Center(
          child: Container(
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.accentSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              LucideIcons.lock,
              size: 24,
              color: AppColors.warning,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Center(
          child: Text(
            context.t(
              'git.connect.unavailableTitle',
              variables: {'provider': p.label},
            ),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: AppTheme.fontBrand,
              fontSize: AppType.title,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Center(
          child: Text(
            context.t(
              'git.connect.unavailableBody',
              variables: {'provider': p.label},
            ),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppType.label,
              height: 1.55,
              color: AppColors.inkSoft,
            ),
          ),
        ),
        const SizedBox(height: 16),
        _hint(
          icon: LucideIcons.keyRound,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: context.t('git.connect.tokenPromptPrefix'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                TextSpan(text: context.t('git.connect.tokenPromptBody')),
                _linkSpan(
                  context.t('git.connect.tokenPromptLink'),
                  () => setState(() => _step = _Step.token),
                ),
              ],
            ),
            style: TextStyle(
              fontSize: AppType.caption,
              height: 1.5,
              color: AppColors.inkSoft,
            ),
          ),
        ),
      ],
    );
  }

  // ── authorize step ─────────────────────────────────────────────────────
  Widget _authorizeStep() {
    final p = _provider!;
    if (_awaiting) return _awaitingStep(p);
    if (_unavailable) return _unavailableStep(p);
    final perms = _permsByProvider[p.id] ?? _permsByProvider['github']!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _stepRail(),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 46,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(12),
              ),
              child: HexMark(size: 30, color: AppColors.accent),
            ),
            const SizedBox(width: 14),
            Icon(
              LucideIcons.arrowLeftRight,
              size: 18,
              color: AppColors.inkFaint,
            ),
            const SizedBox(width: 14),
            ProviderGlyph(provider: p, size: 46),
          ],
        ),
        const SizedBox(height: 14),
        Center(
          child: Text(
            context.t(
              'git.connect.authorizeTitle',
              variables: {'provider': p.label},
            ),
            style: const TextStyle(
              fontFamily: AppTheme.fontBrand,
              fontSize: AppType.title,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Center(
          child: Text(
            context.t(
              'git.connect.authorizeSubtitle',
              variables: {'provider': p.label},
            ),
            style: TextStyle(fontSize: AppType.label, color: AppColors.inkSoft),
          ),
        ),
        const SizedBox(height: 14),
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppTheme.radiusControl),
            border: Border.all(color: AppColors.hairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < perms.length; i++)
                Container(
                  decoration: BoxDecoration(
                    border: i == 0
                        ? null
                        : Border(top: BorderSide(color: AppColors.hairline2)),
                  ),
                  padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        LucideIcons.circleCheckBig,
                        size: 16,
                        color: AppColors.success,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: _permTitle(
                                      context,
                                      perms[i].titleKey,
                                    ),
                                  ),
                                  if (perms[i].required)
                                    TextSpan(
                                      text:
                                          ' · ${context.t('git.connect.required')}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w500,
                                        color: AppColors.inkFaint,
                                      ),
                                    ),
                                ],
                              ),
                              style: const TextStyle(
                                fontSize: AppType.label,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              context.t(perms[i].descKey),
                              style: TextStyle(
                                fontSize: AppType.caption,
                                color: AppColors.inkFaint,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Capped, not flexible: the title keeps the room it
                      // needs and a long translation wraps here instead of
                      // pushing the row past the sheet on a phone.
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 120),
                        child: Text(
                          context.t('git.connect.scope.${perms[i].scopeKey}'),
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            fontFamily: AppTheme.fontMono,
                            fontSize: AppType.caption,
                            color: AppColors.inkFaint,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  // ── owner step ─────────────────────────────────────────────────────────
  Widget _ownerStep() {
    final p = _provider!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _stepRail(),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            context.t(
              'git.connect.chooseOwner',
              variables: {'owner': p.ownerWord},
            ),
            style: TextStyle(fontSize: AppType.label, color: AppColors.inkSoft),
          ),
        ),
        for (final o in _owners) ...[
          _OwnerItem(
            owner: o,
            provider: p,
            selected: _owner?.id == o.id,
            onTap: _busy ? null : () => _pickOwner(o),
          ),
          const SizedBox(height: 6),
        ],
      ],
    );
  }

  // ── repo step ──────────────────────────────────────────────────────────

  /// True when [r] of the current owner is linked to this project already.
  bool _isConnected(GitRepo r) {
    final provider = _provider;
    final owner = _owner;
    if (provider == null || owner == null) return false;
    return widget.project.allRepos.any(
      (g) =>
          g.provider.toLowerCase() == provider.id.toLowerCase() &&
          g.owner.toLowerCase() == owner.id.toLowerCase() &&
          g.repo.toLowerCase() == r.name.toLowerCase(),
    );
  }

  void _toggle(GitRepo r) {
    setState(() {
      if (!_selected.remove(r.name)) _selected.add(r.name);
    });
  }

  Widget _repoStep() {
    final p = _provider!;
    final needle = _query.toLowerCase();
    final filtered = _repos
        .where((r) => needle.isEmpty || r.name.toLowerCase().contains(needle))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _stepRail(),
        // The pill itself shows focus, since the field inside is borderless.
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          child: Builder(
            builder: (context) => AnimatedContainer(
              key: const ValueKey('git.connect.search'),
              duration: const Duration(milliseconds: 150),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppTheme.radiusControl),
                border: Border.all(
                  color: Focus.of(context).hasFocus
                      ? AppColors.accent
                      : AppColors.hairline,
                  width: Focus.of(context).hasFocus ? 1.5 : 1,
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 2),
              child: Row(
                children: [
                  Icon(LucideIcons.search, size: 16, color: AppColors.inkFaint),
                  const SizedBox(width: 9),
                  Expanded(
                    // The hint is the only caption; the label keeps the field
                    // named once the user has typed.
                    child: Semantics(
                      label: context.t(
                        'git.connect.searchHint',
                        variables: {'unit': '${p.unit}s'},
                      ),
                      textField: true,
                      child: TextField(
                        autofocus: true,
                        onChanged: (v) => setState(() => _query = v),
                        // Borderless: the surrounding pill is the field. The
                        // theme's own outline and fill would draw a second box.
                        decoration: InputDecoration(
                          isDense: true,
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          errorBorder: InputBorder.none,
                          focusedErrorBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 11,
                          ),
                          hintText: context.t(
                            'git.connect.searchHint',
                            variables: {'unit': '${p.unit}s'},
                          ),
                          hintStyle: TextStyle(color: AppColors.inkFaint),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 10, 2, 6),
          child: Text(
            _selected.isEmpty
                ? context.t('git.connect.pickHint')
                : context.t(
                    'git.connect.selectedCount',
                    variables: {'count': '${_selected.length}'},
                  ),
            style: TextStyle(
              fontSize: AppType.caption,
              color: AppColors.inkSoft,
            ),
          ),
        ),
        if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: Text(
                context.t(
                  'git.connect.noMatches',
                  variables: {'unit': '${p.unit}s', 'query': _query},
                ),
                style: TextStyle(color: AppColors.inkFaint),
              ),
            ),
          )
        else
          // One inset list with a fixed ceiling: about six rows show, the
          // rest scroll inside it, so the sheet keeps its size however many
          // repos the owner has.
          Container(
            key: const ValueKey('git.connect.repoList'),
            constraints: BoxConstraints(maxHeight: _repoListMaxHeight(context)),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppTheme.radiusControl),
              border: Border.all(color: AppColors.hairline),
            ),
            clipBehavior: Clip.antiAlias,
            child: Scrollbar(
              controller: _repoScroll,
              thumbVisibility: true,
              child: ListView.separated(
                controller: _repoScroll,
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: filtered.length,
                separatorBuilder: (_, _) =>
                    Divider(height: 1, color: AppColors.hairline2),
                itemBuilder: (context, i) {
                  final r = filtered[i];
                  final connected = _isConnected(r);
                  return _RepoItem(
                    key: ValueKey('git.connect.repo.${r.name}'),
                    repo: r,
                    owner: _owner!,
                    selected: _selected.contains(r.name),
                    connected: connected,
                    onTap: connected || _busy ? null : () => _toggle(r),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }

  /// Six compact rows, less on a short window so the sheet's own header and
  /// footer stay in view.
  double _repoListMaxHeight(BuildContext context) {
    final screen = MediaQuery.sizeOf(context).height;
    return (screen * 0.42).clamp(180.0, 6 * 53.0);
  }

  // ── token fallback ─────────────────────────────────────────────────────
  Widget _tokenStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _hint(
          icon: LucideIcons.info,
          child: Text(
            context.t('git.connect.tokenIntro'),
            style: TextStyle(
              fontSize: AppType.caption,
              height: 1.5,
              color: AppColors.inkSoft,
            ),
          ),
        ),
        const SizedBox(height: 14),
        GlassField(
          label: context.t('git.connect.repoUrlsLabel'),
          child: TextField(
            controller: _urlCtrl,
            autofocus: true,
            keyboardType: TextInputType.multiline,
            autocorrect: false,
            minLines: 1,
            maxLines: 5,
            onChanged: (_) => setState(() {}),
            decoration: glassInputDecoration(
              hint: 'https://gitlab.example.com/hinata/hinata-app',
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 6, 2, 0),
          child: Text(
            context.t('git.connect.repoUrlsHelp'),
            style: TextStyle(
              fontSize: AppType.caption,
              color: AppColors.inkFaint,
            ),
          ),
        ),
        const SizedBox(height: 14),
        GlassField(
          label: context.t('git.connect.accessTokenLabel'),
          child: SecretReveal(
            builder: (context, obscured, toggle) => TextField(
              controller: _tokenCtrl,
              obscureText: obscured,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(fontFamily: AppTheme.fontMono),
              decoration: glassInputDecoration(
                hint: 'glpat-••••••••••••••••••••',
              ).copyWith(suffixIcon: toggle),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => setState(() => _step = _Step.provider),
            icon: Icon(backArrow(context), size: 14, color: AppColors.inkSoft),
            label: Text(
              context.t('git.connect.useOauthInstead'),
              style: TextStyle(color: AppColors.inkSoft),
            ),
          ),
        ),
      ],
    );
  }

  // ── footer ─────────────────────────────────────────────────────────────
  Widget _footer() {
    final showBack =
        !widget.startToken &&
        (_step == _Step.authorize ||
            _step == _Step.owner ||
            _step == _Step.repo);
    final primary = _step == _Step.authorize
        ? (_unavailable
              ? _PrimaryAction(
                  label: context.t('git.connect.useUrlToken'),
                  icon: LucideIcons.keyRound,
                  busy: false,
                  onPressed: () => setState(() => _step = _Step.token),
                )
              : _PrimaryAction(
                  label: context.t('git.connect.authorizeInstall'),
                  icon: LucideIcons.shieldCheck,
                  busy: _busy,
                  onPressed: _busy ? null : _authorize,
                ))
        : _PrimaryAction(
            label: _connectLabel(),
            icon: LucideIcons.link,
            busy: _busy,
            onPressed: (_canFinish && !_busy)
                ? (_step == _Step.token ? _connectToken : _connect)
                : null,
          );
    final back = showBack
        ? TextButton.icon(
            key: const ValueKey('git.connect.back'),
            onPressed: _busy ? null : _back,
            icon: Icon(backArrow(context), size: 14, color: AppColors.inkSoft),
            label: Text(
              context.t('common.back'),
              style: TextStyle(color: AppColors.inkSoft),
            ),
          )
        : null;
    final cancel = TextButton(
      key: const ValueKey('git.connect.cancel'),
      onPressed: _busy ? null : () => Navigator.of(context).maybePop(),
      child: Text(
        context.t('common.cancel'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 18),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: AppColors.hairline.withValues(alpha: 0.6)),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // On a phone the three actions do not fit in one row: the primary
          // action takes the full width, back and cancel sit below it.
          if (constraints.maxWidth < _footerRowMinWidth) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                primary,
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: back == null
                      ? MainAxisAlignment.center
                      : MainAxisAlignment.spaceBetween,
                  children: [
                    ?back,
                    Flexible(child: cancel),
                  ],
                ),
              ],
            );
          }
          return Row(
            children: [
              ?back,
              // Cancel keeps its full label; only the primary label may
              // shorten when a translation is long.
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    cancel,
                    const SizedBox(width: 8),
                    Flexible(child: primary),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Below this width the footer stacks its actions.
  static const double _footerRowMinWidth = 520;

  /// "Connect", "Connect web" for one pick, "Connect (3)" for several — in
  /// the repo step by selection, in the token step by the URLs typed.
  String _connectLabel() {
    final count = _step == _Step.token ? _repoUrls.length : _selected.length;
    if (count == 1 && _step == _Step.repo) {
      return context.t(
        'git.connect.connectNamed',
        variables: {'name': _selected.single},
      );
    }
    if (count > 1) {
      return context.t(
        'git.connect.connectCount',
        variables: {'count': '$count'},
      );
    }
    return context.t('git.connect.connect');
  }

  Widget _hint({required IconData icon, required Widget child}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: AppColors.accentInk),
          const SizedBox(width: 9),
          Expanded(child: child),
        ],
      ),
    );
  }

  InlineSpan _linkSpan(String text, VoidCallback onTap) {
    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      // An inline link in running text: WCAG 2.5.8 exempts it from the
      // target size, but it still needs the link role and a pointer cursor.
      child: Semantics(
        link: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: onTap,
            child: Text(
              text,
              style: TextStyle(
                fontSize: AppType.caption,
                fontWeight: FontWeight.w600,
                color: AppColors.accentInk,
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _cap(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  // Permission-row titles are either an i18n key (github: human labels) or a
  // literal OAuth scope name (gitlab/bitbucket) that stays verbatim.
  String _permTitle(BuildContext context, String titleKey) =>
      titleKey.startsWith('git.') ? context.t(titleKey) : titleKey;
}
