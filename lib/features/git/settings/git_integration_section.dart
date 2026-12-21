import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/api/api_client.dart';
import '../../../core/repositories/git_repository.dart';
import '../../../core/i18n/i18n.dart';
import '../../../core/models/core_models.dart';
import '../../../core/models/git_connection.dart';
import '../../../core/models/git_dev_info.dart';
import '../../../core/models/work_models.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/hue_colors.dart';
import '../../../core/widgets/hive_widgets.dart';
import '../../projects/settings/settings_common.dart';
import '../../sprint/modals/glass_modal.dart';
import '../widgets/copy_field.dart';
import '../widgets/provider_glyph.dart';
import 'connect_repo_wizard.dart';
import 'git_settings_cubit.dart';
import '../../../core/widgets/folded_hint.dart';
import '../../../core/theme/app_type.dart';

/// Project-settings section: per-project repository connection + development
/// automation + branch-naming template. Connect/disconnect/automation each
/// persist immediately (their own endpoints), independent of the settings
/// draft/save bar — every mutation returns the updated project via
/// [onProjectChanged].
class GitIntegrationSection extends StatelessWidget {
  const GitIntegrationSection({
    super.key,
    required this.project,
    required this.users,
    required this.onProjectChanged,
  });

  final Project project;
  final Map<String, DirectoryUser> users;
  final ValueChanged<Project> onProjectChanged;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => GitSettingsCubit(context.read<GitRepository>()),
    child: _GitIntegrationBody(
      project: project,
      users: users,
      onProjectChanged: onProjectChanged,
    ),
  );
}

class _GitIntegrationBody extends StatefulWidget {
  const _GitIntegrationBody({
    required this.project,
    required this.users,
    required this.onProjectChanged,
  });

  final Project project;
  final Map<String, DirectoryUser> users;
  final ValueChanged<Project> onProjectChanged;

  @override
  State<_GitIntegrationBody> createState() => _GitIntegrationSectionState();
}

class _GitIntegrationSectionState extends State<_GitIntegrationBody> {
  GitAutomation? _automationOverride;
  String? _templateOverride;
  bool _busy = false;

  GitSettingsCubit get _settings => context.read<GitSettingsCubit>();
  GitConnection? get _git => widget.project.git;
  GitProvider? get _provider =>
      _git == null ? null : gitProviderFrom(_git!.provider);

  @override
  void didUpdateWidget(_GitIntegrationBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A server round-trip landed → drop the optimistic overrides.
    if (widget.project.git?.automation != oldWidget.project.git?.automation) {
      _automationOverride = null;
    }
    if (widget.project.git?.branchTemplate !=
        oldWidget.project.git?.branchTemplate) {
      _templateOverride = null;
    }
  }

  void _toast(String message) => settingsToast(context, message);

  String _message(Object e) =>
      e is ApiFailure ? e.message : context.t('git.genericError');

  Future<void> _connect({bool token = false}) async {
    final updated = await showConnectRepoWizard(
      context,
      project: widget.project,
      startToken: token,
    );
    if (updated != null && mounted) {
      widget.onProjectChanged(updated);
      final count = updated.allRepos.length - widget.project.allRepos.length;
      final added = updated.allRepos.isNotEmpty ? updated.allRepos.last : null;
      _toast(
        count > 1
            ? context.t('git.connectedMany', variables: {'count': '$count'})
            : added == null
            ? context.t('git.repoConnected')
            : context.t(
                'git.connected',
                variables: {'repo': '${added.owner}/${added.repo}'},
              ),
      );
    }
  }

  Future<void> _disconnect(GitConnection repo) async {
    final confirmed = await showGlassConfirm(
      context,
      icon: LucideIcons.unlink,
      title: context.t(
        'git.disconnectTitle',
        variables: {'repo': '${repo.owner}/${repo.repo}'},
      ),
      message: context.t('git.disconnectMessage'),
      confirmLabel: context.t('git.disconnect'),
      confirmIcon: LucideIcons.unlink,
      destructive: true,
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      final updated = await _settings.disconnect(
        widget.project.id,
        repoId: repo.id,
      );
      if (mounted) {
        widget.onProjectChanged(updated);
        _toast(
          context.t(
            'git.disconnected',
            variables: {'repo': '${repo.owner}/${repo.repo}'},
          ),
        );
      }
    } catch (e) {
      _toast(_message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resync(GitConnection repo) async {
    setState(() => _busy = true);
    try {
      final updated = await _settings.resync(
        widget.project.id,
        repoId: repo.id,
      );
      if (mounted) {
        widget.onProjectChanged(updated);
        _toast(context.t('git.synced'));
      }
    } catch (e) {
      _toast(_message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _updateAutomation(GitAutomation next) async {
    setState(() => _automationOverride = next);
    try {
      final updated = await _settings.setAutomation(widget.project.id, next);
      if (mounted) widget.onProjectChanged(updated);
    } catch (e) {
      if (mounted) setState(() => _automationOverride = null);
      _toast(_message(e));
    }
  }

  Future<void> _updateTemplate(String next) async {
    setState(() => _templateOverride = next);
    try {
      final updated = await _settings.setBranchTemplate(
        widget.project.id,
        next,
      );
      if (mounted) widget.onProjectChanged(updated);
    } catch (e) {
      if (mounted) setState(() => _templateOverride = null);
      _toast(_message(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final git = _git;
    final prov = _provider;
    return SettingsSection(
      title: context.t('git.title'),
      trailing: (git != null && prov != null)
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ProviderGlyph(provider: prov, size: 16),
                const SizedBox(width: 6),
                Text(
                  prov.label,
                  style: TextStyle(
                    fontSize: AppType.caption,
                    fontWeight: FontWeight.w600,
                    color: AppColors.inkFaint,
                  ),
                ),
              ],
            )
          : null,
      child: (git != null && prov != null) ? _connected(git, prov) : _cta(),
    );
  }

  // ── not connected ────────────────────────────────────────────────────────
  Widget _cta() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final p in GitProvider.values) ...[
              if (p != GitProvider.values.first) const SizedBox(width: 10),
              ProviderGlyph(provider: p, size: 36),
            ],
          ],
        ),
        const SizedBox(height: 12),
        Text(
          context.t(
            'git.connectTo',
            variables: {'project': widget.project.name},
          ),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: AppTheme.fontBrand,
            fontSize: AppType.title,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Text(
            context.t('git.ctaBody'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppType.label,
              height: 1.6,
              color: AppColors.inkSoft,
            ),
          ),
        ),
        const SizedBox(height: 14),
        PrimaryButton(
          label: context.t('git.connectRepository'),
          icon: LucideIcons.link,
          onPressed: () => _connect(),
        ),
        const SizedBox(height: 10),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: context.t('git.ctaOauthPrefix')),
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                // An inline link in running text: WCAG 2.5.8 exempts it from
                // the target size, but it still needs the link role and a
                // pointer cursor.
                child: Semantics(
                  link: true,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () => _connect(token: true),
                      child: Text(
                        context.t('git.ctaTokenLink'),
                        style: TextStyle(
                          fontSize: AppType.caption,
                          fontWeight: FontWeight.w600,
                          color: AppColors.accentInk,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const TextSpan(text: '.'),
            ],
          ),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: AppType.caption,
            color: AppColors.inkFaint,
          ),
        ),
        const SizedBox(height: 6),
      ],
    );
  }

  // ── connected ────────────────────────────────────────────────────────────
  Widget _connected(GitConnection git, GitProvider prov) {
    final repos = widget.project.allRepos;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < repos.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          _repoCard(repos[i], gitProviderFrom(repos[i].provider) ?? prov),
        ],
        const SizedBox(height: 12),
        _addRepoButton(),
        const SizedBox(height: 20),
        _automation(git, prov),
        const SizedBox(height: 20),
        _branchNaming(git),
        const SizedBox(height: 16),
        _keyCallout(prov),
      ],
    );
  }

  Widget _addRepoButton() {
    return GhostButton(
      label: context.t('git.addRepository'),
      icon: LucideIcons.plus,
      onPressed: _busy ? null : () => _connect(),
    );
  }

  Widget _repoCard(GitConnection git, GitProvider prov) {
    final by = git.connectedBy == null ? null : widget.users[git.connectedBy];
    final connectedName = by?.displayName.split(' ').first;
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ProviderGlyph(provider: prov, size: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '${git.owner}/',
                                style: TextStyle(color: AppColors.inkSoft),
                              ),
                              TextSpan(text: git.repo),
                            ],
                          ),
                          style: const TextStyle(
                            fontFamily: AppTheme.fontMono,
                            fontSize: AppType.body,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        _branchChip(git.defaultBranch),
                      ],
                    ),
                    const SizedBox(height: 5),
                    _metaLine(git, connectedName),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              GhostButton(
                label: context.t('git.reSync'),
                icon: LucideIcons.refreshCw,
                onPressed: _busy ? null : () => _resync(git),
              ),
              const Spacer(),
              _iconAction(
                icon: LucideIcons.unlink,
                tooltip: context.t('git.disconnectTooltip'),
                onTap: _busy ? null : () => _disconnect(git),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metaLine(GitConnection git, String? connectedName) {
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              LucideIcons.refreshCw,
              size: 13,
              color: AppColors.success,
            ),
            const SizedBox(width: 5),
            Text(
              context.t(
                'git.syncedAgo',
                variables: {'ago': _syncedLabel(context, git.lastSyncAt)},
              ),
              style: TextStyle(
                fontSize: AppType.caption,
                fontWeight: FontWeight.w600,
                color: AppColors.successInk,
              ),
            ),
          ],
        ),
        _dot(),
        Text(
          [
            if (connectedName != null)
              context.t('git.connectedBy', variables: {'name': connectedName}),
            if (git.connectedAt != null) agoSuffixed(git.connectedAt),
          ].where((s) => s.isNotEmpty).join(' · '),
          style: TextStyle(
            fontSize: AppType.caption,
            color: AppColors.inkFaint,
          ),
        ),
        _dot(),
        _methodBadge(
          context.t(git.isOAuth ? 'git.methodOauth' : 'git.methodToken'),
        ),
      ],
    );
  }

  String _syncedLabel(BuildContext context, DateTime? at) {
    final s = agoSuffixed(at);
    return s.isEmpty ? context.t('git.recently') : s;
  }

  // ── automation ─────────────────────────────────────────────────────────
  Widget _automation(GitConnection git, GitProvider prov) {
    final auto = _automationOverride ?? git.automation;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _subHeader(LucideIcons.workflow, context.t('git.automationTitle')),
        const SizedBox(height: 4),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: context.t('git.automationDescPrefix')),
              TextSpan(
                text: '${git.owner}/${git.repo}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              TextSpan(text: context.t('git.automationDescMid')),
              TextSpan(
                text: widget.project.name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              TextSpan(text: context.t('git.automationDescSuffix')),
            ],
          ),
          style: TextStyle(
            fontSize: AppType.caption,
            height: 1.55,
            color: AppColors.inkSoft,
          ),
        ),
        const SizedBox(height: 10),
        _ruleRow(
          icon: LucideIcons.gitBranch,
          verb: context.t('git.branchCreatedVerb'),
          when: context.t('git.branchCreatedWhen'),
          rule: auto.branchCreated,
          onChanged: (r) => _updateAutomation(auto.copyWith(branchCreated: r)),
        ),
        _ruleRow(
          icon: LucideIcons.gitCommitHorizontal,
          verb: context.t('git.commitPushedVerb'),
          when: context.t('git.commitPushedWhen'),
          rule: auto.commitPushed,
          onChanged: (r) => _updateAutomation(auto.copyWith(commitPushed: r)),
        ),
        _ruleRow(
          icon: LucideIcons.gitPullRequest,
          verb: context.t('git.prOpenedVerb', variables: {'pr': prov.prShort}),
          when: context.t(
            'git.prOpenedWhen',
            variables: {'pr': prov.prTerm.toLowerCase()},
          ),
          rule: auto.prOpened,
          onChanged: (r) => _updateAutomation(auto.copyWith(prOpened: r)),
        ),
        _ruleRow(
          icon: LucideIcons.gitMerge,
          verb: context.t('git.prMergedVerb', variables: {'pr': prov.prShort}),
          when: context.t(
            'git.prMergedWhen',
            variables: {'pr': prov.prTerm.toLowerCase()},
          ),
          rule: auto.prMerged,
          onChanged: (r) => _updateAutomation(auto.copyWith(prMerged: r)),
        ),
        _smartCommitsRow(auto),
      ],
    );
  }

  Widget _ruleRow({
    required IconData icon,
    required String verb,
    required String when,
    required GitRule rule,
    required ValueChanged<GitRule> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.hairline2)),
      ),
      child: Opacity(
        opacity: rule.on ? 1 : 0.62,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _ruleIcon(icon),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        verb,
                        style: const TextStyle(
                          fontSize: AppType.label,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Icon(
                        forwardArrow(context),
                        size: 14,
                        color: AppColors.inkFaint,
                      ),
                      _stateSelect(rule, onChanged),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    when,
                    style: TextStyle(
                      fontSize: AppType.caption,
                      color: AppColors.inkFaint,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: HiveSwitch(
                value: rule.on,
                onChanged: (v) => onChanged(rule.copyWith(on: v)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stateSelect(GitRule rule, ValueChanged<GitRule> onChanged) {
    WorkflowState? target;
    for (final s in widget.project.workflowStates) {
      if (s.id == rule.toStateId) target = s;
    }
    final enabled = rule.on;
    return Builder(
      builder: (chipContext) => Opacity(
        opacity: enabled ? 1 : 0.5,
        // The state name inside names the control; the ripple is its
        // pressed state.
        child: Semantics(
          button: true,
          enabled: enabled,
          child: Material(
            color: AppColors.surface,
            shape: StadiumBorder(side: BorderSide(color: AppColors.hairline)),
            child: InkWell(
              onTap: enabled
                  ? () => _pickState(
                      chipContext,
                      rule,
                      (id) => onChanged(rule.copyWith(toStateId: id)),
                    )
                  : null,
              customBorder: const StadiumBorder(),
              // One point more than before: the border no longer insets the
              // content.
              child: Padding(
                padding: const EdgeInsets.fromLTRB(11, 6, 9, 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (target != null) ...[
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: hueColor(target.hue),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 7),
                    ],
                    Text(
                      target?.name ?? context.t('git.chooseState'),
                      style: const TextStyle(
                        fontSize: AppType.caption,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      LucideIcons.chevronDown,
                      size: 15,
                      color: AppColors.inkFaint,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickState(
    BuildContext chipContext,
    GitRule rule,
    ValueChanged<String> onPicked,
  ) async {
    final box = chipContext.findRenderObject() as RenderBox?;
    Rect? anchor;
    if (box != null && box.hasSize) {
      anchor = box.localToGlobal(Offset.zero) & box.size;
    }
    final picked = await showGlassOptions<String>(
      context,
      title: context.t('git.moveTo'),
      anchorRect: anchor,
      options: [
        for (final s in widget.project.workflowStates)
          (
            value: s.id,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: hueColor(s.hue),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 9),
                Text(
                  s.name,
                  style: const TextStyle(
                    fontSize: AppType.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
    if (picked != null && picked != rule.toStateId) onPicked(picked);
  }

  Widget _smartCommitsRow(GitAutomation auto) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.hairline2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ruleIcon(LucideIcons.terminal),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.t('git.smartCommits'),
                  style: const TextStyle(
                    fontSize: AppType.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                FoldedHint(
                  context.t('git.smartCommitsDesc'),
                  style: TextStyle(
                    fontSize: AppType.caption,
                    color: AppColors.inkFaint,
                  ),
                ),
                if (auto.smartCommits) ...[
                  const SizedBox(height: 10),
                  _scExample(
                    '${widget.project.key}-42',
                    '#comment',
                    'ready for QA',
                    context.t('git.scAddsComment'),
                  ),
                  const SizedBox(height: 6),
                  _scExample(
                    '${widget.project.key}-42',
                    '#time',
                    '2h 30m',
                    context.t('git.scLogsWork'),
                  ),
                  const SizedBox(height: 6),
                  _scExample(
                    '${widget.project.key}-42',
                    '#done',
                    '',
                    context.t('git.scTransitions'),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: HiveSwitch(
              value: auto.smartCommits,
              onChanged: (v) =>
                  _updateAutomation(auto.copyWith(smartCommits: v)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _scExample(String key, String cmd, String rest, String explain) {
    return Wrap(
      spacing: 9,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: AppColors.canvas2,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: key,
                  style: TextStyle(color: AppColors.inkSoft),
                ),
                const TextSpan(text: ' '),
                TextSpan(
                  text: cmd,
                  style: TextStyle(
                    color: AppColors.accentInk,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (rest.isNotEmpty) TextSpan(text: ' $rest'),
              ],
            ),
            style: TextStyle(
              fontFamily: AppTheme.fontMono,
              fontSize: AppType.caption,
              color: AppColors.ink,
            ),
          ),
        ),
        Text(
          explain,
          style: TextStyle(
            fontSize: AppType.caption,
            color: AppColors.inkFaint,
          ),
        ),
      ],
    );
  }

  // ── branch naming ────────────────────────────────────────────────────────
  Widget _branchNaming(GitConnection git) {
    final template = _templateOverride ?? git.branchTemplate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _subHeader(LucideIcons.gitBranch, context.t('git.branchNaming')),
        const SizedBox(height: 4),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: context.t('git.branchNamingPrefix')),
              _mono('{key}'),
              TextSpan(text: context.t('git.branchNamingAnd')),
              _mono('{summary}'),
              TextSpan(text: context.t('git.branchNamingSuffix')),
            ],
          ),
          style: TextStyle(
            fontSize: AppType.caption,
            height: 1.55,
            color: AppColors.inkSoft,
          ),
        ),
        const SizedBox(height: 10),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CopyField(
                text: template,
                onCopied: () => _toast(context.t('git.copied')),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _tokenChip('+ {key}', () => _appendToken(template, '{key}')),
                  _tokenChip(
                    '+ {summary}',
                    () => _appendToken(template, '{summary}'),
                  ),
                  _tokenChip(
                    context.t('git.reset'),
                    () => _updateTemplate('{key}-{summary}'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _appendToken(String current, String token) {
    final joined =
        current +
        (current.isNotEmpty && !current.endsWith('-') ? '-' : '') +
        token;
    _updateTemplate(joined);
  }

  // ── key callout ──────────────────────────────────────────────────────────
  Widget _keyCallout(GitProvider prov) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.accentSoft,
        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
        border: Border.all(color: AppColors.accentLine),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(LucideIcons.info, size: 16, color: AppColors.accentInk),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: context.t('git.calloutPrefix')),
                  _mono('${widget.project.key}-123', boldAccent: true),
                  TextSpan(
                    text: context.t(
                      'git.calloutSuffix',
                      variables: {'pr': prov.prTerm.toLowerCase()},
                    ),
                  ),
                ],
              ),
              style: TextStyle(
                fontSize: AppType.label,
                height: 1.55,
                color: AppColors.accentInk,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── small shared bits ─────────────────────────────────────────────────────
  Widget _subHeader(IconData icon, String label) => Row(
    children: [
      Icon(icon, size: 16, color: AppColors.accentInk),
      const SizedBox(width: 8),
      Text(
        label,
        style: const TextStyle(
          fontSize: AppType.label,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );

  Widget _ruleIcon(IconData icon) => Container(
    width: 32,
    height: 32,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: AppColors.accentSoft,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Icon(icon, size: 16, color: AppColors.accentInk),
  );

  Widget _branchChip(String branch) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(
      color: AppColors.accentSoft,
      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
      border: Border.all(color: AppColors.accentLine),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(LucideIcons.gitBranch, size: 12, color: AppColors.accentInk),
        const SizedBox(width: 5),
        Text(
          branch,
          style: TextStyle(
            fontFamily: AppTheme.fontMono,
            fontSize: AppType.caption,
            fontWeight: FontWeight.w600,
            color: AppColors.accentInk,
          ),
        ),
      ],
    ),
  );

  Widget _methodBadge(String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: AppColors.canvas2,
      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
    ),
    child: Text(
      label.toUpperCase(),
      style: TextStyle(
        fontSize: AppType.caption,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.5,
        color: AppColors.inkSoft,
      ),
    ),
  );

  // The chip text names the control; the ripple is its pressed state.
  Widget _tokenChip(String label, VoidCallback onTap) => Semantics(
    button: true,
    child: Material(
      color: AppColors.accentSoft,
      shape: StadiumBorder(side: BorderSide(color: AppColors.accentLine)),
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        // One point more than before: the border no longer insets the content.
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: AppTheme.fontMono,
              fontSize: AppType.caption,
              color: AppColors.accentInk,
            ),
          ),
        ),
      ),
    ),
  );

  Widget _iconAction({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onTap,
  }) => Tooltip(
    message: tooltip,
    child: Semantics(
      button: true,
      enabled: onTap != null,
      // The outer detector catches the 4-point ring around the 40-point face,
      // which brings the target to 48×48; a tap on the face itself is won by
      // the InkWell below, so it fires once and still shows its ripple.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Material(
            color: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusControl),
              side: BorderSide(color: AppColors.hairline),
            ),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(AppTheme.radiusControl),
              child: SizedBox(
                width: 40,
                height: 40,
                child: Icon(icon, size: 16, color: AppColors.inkSoft),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _dot() => Container(
    width: 3,
    height: 3,
    decoration: BoxDecoration(
      color: AppColors.inkFaint,
      shape: BoxShape.circle,
    ),
  );

  InlineSpan _mono(String text, {bool boldAccent = false}) => TextSpan(
    text: text,
    style: TextStyle(
      fontFamily: AppTheme.fontMono,
      fontWeight: boldAccent ? FontWeight.w700 : FontWeight.w400,
    ),
  );
}
