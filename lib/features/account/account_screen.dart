import 'dart:async';

import 'package:dio/dio.dart' show MultipartFile;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/repositories/account_repository.dart';
import '../../core/blocs/app_config_bloc.dart';
import '../../core/blocs/auth_bloc.dart';
import '../../core/blocs/locale_cubit.dart';
import '../../core/blocs/time_preferences_cubit.dart';
import '../../core/blocs/tint_cubit.dart';
import '../../core/i18n/i18n.dart';
import '../../core/models/account_models.dart';
import '../../core/models/core_models.dart' show PlatformFlags;
import '../../core/platform/native_social_client.dart';
import '../../core/repositories/social_repository.dart';
import '../../core/storage/app_storage.dart';
import '../../core/notifications/fcm_service.dart'
    show pushSupportedOnThisPlatform;
import '../../core/responsive/responsive.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/util/file_pick.dart';
import '../../core/widgets/glass_popup_menu.dart';
import '../../core/widgets/app_avatar.dart';
import '../../core/widgets/hex_mark.dart';
import '../../core/widgets/hive_loader.dart';
import '../../core/widgets/hive_widgets.dart' show HiveSwitch, forwardChevron;
import '../../core/widgets/honeycomb_background.dart';
import '../../core/widgets/settings_split.dart';
import '../connect/server_switcher.dart';
import '../legal/legal_links.dart';
import '../sprint/modals/glass_modal.dart' show showGlassToast, GlassToastKind;
import '../shell/page_chrome.dart';
import '../auth/social/social_link_return.dart';
import '../auth/social/social_models.dart' show socialRouter;
import 'account_cubit.dart';
import 'account_modals.dart';
import 'account_widgets.dart';
import 'tint_customizer.dart';
import '../blocks/blocked_people_section.dart';
import '../trusted_senders/trusted_senders_section.dart';
import '../moderation/help_contact_section.dart';
import '../moderation/queue/moderation_screen.dart' show moderationLocation;
import '../moderation/queue/open_cases_badge.dart';
import '../moderation/queue/moderation_summary_scope.dart';
import 'availability_section.dart';
import 'calendar_subscriptions_section.dart';
import 'notification_schedule_row.dart';
import 'time_preferences_section.dart';
import 'pat_section.dart';
import 'shift_feed_section.dart';
import 'social_links_section.dart';
import 'social_reconfirm.dart';
import 'twofa_modals.dart';
import 'package:hinata/core/widgets/user_pronouns.dart';
import '../../core/theme/app_type.dart';
import '../../core/util/published_link.dart';

part 'account_screen.widgets.dart';

/// The settings categories. On compact (phone) layouts each is its own
/// in-page sub-screen reached from the index list; on medium/expanded layouts
/// they are the entries of the settings rail, one open at a time.
enum _SettingsSection {
  security,
  sessions,
  notifications,
  time,
  access,
  tokens,
  appearance,
  data,
  blocked,
  trustedSenders,
  help,
  danger,
}

/// Icon + section for each row of the compact settings index. Titles/subtitles
/// are looked up per-section so the index row, the sub-page app bar and the
/// section card header all stay in sync.
/// Rail entries that leave the settings page for a page of their own.
enum _RailLink { admin, organization, moderation }

const _settingsMenu = <({_SettingsSection section, IconData icon})>[
  (section: _SettingsSection.security, icon: LucideIcons.shieldCheck),
  (section: _SettingsSection.sessions, icon: LucideIcons.monitorSmartphone),
  (section: _SettingsSection.notifications, icon: LucideIcons.bell),
  (section: _SettingsSection.time, icon: LucideIcons.timer),
  (section: _SettingsSection.access, icon: LucideIcons.layers),
  (section: _SettingsSection.appearance, icon: LucideIcons.sunMoon),
  (section: _SettingsSection.tokens, icon: LucideIcons.keyRound),
  (section: _SettingsSection.data, icon: LucideIcons.fileText),
  (section: _SettingsSection.blocked, icon: LucideIcons.userX),
  (section: _SettingsSection.trustedSenders, icon: LucideIcons.imageUp),
  (section: _SettingsSection.help, icon: LucideIcons.lifeBuoy),
  (section: _SettingsSection.danger, icon: LucideIcons.triangleAlert),
];

/// The self-service `/me` account surface — profile, email & security, 2FA,
/// device sessions, notification preferences, access overview, appearance and
/// the GDPR data/danger zone. Replaces the former lightweight settings screen.
class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key, this.section});

  /// The open compact sub-page, carried in the URL (`/settings?section=…`) so
  /// the shell's settings button (`go('/settings')`) returns to the index.
  final String? section;

  @override
  Widget build(BuildContext context) {
    final moderator = context.select<AuthBloc, bool>(
      (bloc) => bloc.state.user?.isModerator ?? false,
    );
    final body = _AccountBody(section: section);
    return BlocProvider(
      create: (context) => AccountCubit(context.read<AccountRepository>()),
      // The badge on Moderation (HIN-174) counts while the settings are open.
      child: moderator ? ModerationSummaryScope(child: body) : body,
    );
  }
}

class _AccountBody extends StatefulWidget {
  const _AccountBody({this.section});

  final String? section;

  @override
  State<_AccountBody> createState() => _AccountScreenState();
}

/// The stable notification taxonomy — ids mirror the server's NOTIF_EVENTS.
/// Labels/descriptions are looked up from i18n (`account.notifications.event.*`).
const _notifEvents = <({String id, IconData icon, bool locked})>[
  (id: 'mentions', icon: LucideIcons.atSign, locked: false),
  (id: 'assigned', icon: LucideIcons.userCheck, locked: false),
  (id: 'comments', icon: LucideIcons.messageSquare, locked: false),
  (id: 'status', icon: LucideIcons.refreshCw, locked: false),
  (id: 'watching', icon: LucideIcons.eye, locked: false),
  (id: 'ingest', icon: LucideIcons.inbox, locked: false),
  (id: 'sprint', icon: LucideIcons.goal, locked: false),
  (id: 'invites', icon: LucideIcons.usersRound, locked: false),
  (id: 'digest', icon: LucideIcons.newspaper, locked: false),
  // Only ever about the reader's own time — a timer the server ended at its
  // 24-hour ceiling, and from HIN-89 a timesheet decision. Push on, e-mail
  // off, and switchable off entirely: a notice about somebody's working
  // pattern that could not be turned off would sit badly against R7.
  (id: 'time', icon: LucideIcons.timer, locked: false),
  // Shift planning (HIN-46): assigned, changed, called off, the reminder a
  // day ahead. Listed only while the module is on.
  (id: 'shifts', icon: LucideIcons.calendarClock, locked: false),
  // Moderation (HIN-174): new and overdue cases, a second pair of eyes, notes
  // to the team. Listed only for moderators.
  (id: 'moderation', icon: LucideIcons.flag, locked: false),
  (id: 'security', icon: LucideIcons.shieldCheck, locked: true),
];

class _AccountScreenState extends State<_AccountBody> {
  AccountCubit get _account => context.read<AccountCubit>();

  /// Whether the embedded MCP server surface (Personal Access Tokens) is exposed
  /// — driven by the server's `mcp` feature flag.
  bool get _mcpEnabled =>
      context.read<AppConfigBloc>().state.meta?.isFlagEnabled(
        PlatformFlags.mcp,
      ) ??
      false;

  /// Whether the server knows blocking (HIN-168); an older one has no route
  /// for the list.
  bool get _moderation =>
      context.read<AppConfigBloc>().state.meta?.supportsModeration ?? false;

  /// Whether the extended time module is on. Watched rather than read: an
  /// administrator can switch it on while this page is open, and a settings
  /// list that needed a restart to show a section would be the one place in the
  /// app where the flag does not take effect immediately.
  bool get _advancedTime =>
      context.watch<AppConfigBloc>().state.meta?.advancedTimeTracking ?? false;

  Me? _me;
  List<DeviceSession> _sessions = const [];

  /// How many sessions the account has in total, which is more than the page
  /// held whenever the reader has not expanded the list.
  int _sessionsTotal = 0;

  /// Whether the full list is showing rather than the first few rows.
  bool _sessionsExpanded = false;

  /// Set while the rest of the list is being fetched after an expand.
  bool _sessionsLoadingMore = false;
  List<AccessTeam> _teams = const [];
  List<AccessProject> _projects = const [];
  NotifPrefs? _prefs;
  bool _loading = true;

  Timer? _prefsDebounce;
  bool _accessTeams = true;
  bool _avatarBusy = false;

  /// The open sub-page on compact layouts; `null` shows the index list.
  /// Derived from the route's `section` query parameter so the shell's
  /// settings button (`go('/settings')`) always returns to the index.
  _SettingsSection? get _section =>
      _SettingsSection.values.asNameMap()[widget.section];

  /// The section open on medium/expanded layouts. A `?section=` link opens
  /// that one; otherwise the page starts at the account itself.
  late _SettingsSection _wideSection = _section ?? _SettingsSection.security;

  @override
  void initState() {
    super.initState();
    emailConfirmReturns.addListener(_onEmailConfirmReturn);
    _load();
  }

  @override
  void didUpdateWidget(covariant _AccountBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A link to a section while the page is already open opens it here too.
    final next = _section;
    if (widget.section != oldWidget.section && next != null) {
      _wideSection = next;
    }
  }

  @override
  void dispose() {
    emailConfirmReturns.removeListener(_onEmailConfirmReturn);
    _prefsDebounce?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        _account.me(),
        _account.sessionsPage(
          size: _sessionsExpanded ? _sessionsPageSize : _sessionsPreview,
        ),
        _account.myTeams(),
        _account.myProjects(),
      ]);
      if (!mounted) return;
      final page = results[1] as ({List<DeviceSession> items, int total});
      // The account read that just happened carries the timer rhythm too, so
      // the cubit that holds it takes this one rather than making its own
      // request a moment later.
      context.read<TimePreferencesCubit>().adopt(
        (results[0] as Me).timePreferences,
      );
      context.read<TintCubit>().adopt((results[0] as Me).tint);
      setState(() {
        _me = results[0] as Me;
        _sessions = page.items;
        _sessionsTotal = page.total;
        _teams = results[2] as List<AccessTeam>;
        _projects = results[3] as List<AccessProject>;
        _prefs = (results[0] as Me).notificationPreferences;
        _loading = false;
      });
      // A sign-in that confirms an address change may have come back before
      // the account was there to send it for.
      if (emailConfirmReturns.value != null) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _onEmailConfirmReturn(),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String message, {GlassToastKind kind = GlassToastKind.success}) {
    if (!mounted) return;
    showGlassToast(context, context.t(message), kind: kind);
  }

  // --- mutations ------------------------------------------------------------

  Future<void> _editProfile() async {
    final authBloc = context.read<AuthBloc>();
    final toast = context.t('account.profileUpdated');
    final saved = await showEditProfile(context, _account, _me!);
    if (saved != null && mounted) {
      setState(() => _me = saved);
      // Keep the app shell (avatar / name) in sync with the edited profile.
      authBloc.add(const AuthChecked());
      _toast(toast);
    }
  }

  /// Applies a language choice instantly (local cubit) and persists it to the
  /// account so the backend localizes emails to the same language. Best-effort:
  /// a failed sync leaves the UI language applied and the `Accept-Language`
  /// header still carries it on every request.
  void _setLanguage(String code) {
    context.read<LocaleCubit>().setLocale(code);
    if (_me?.locale == code) return;
    _account
        .updateProfile(locale: code)
        .then((saved) {
          if (mounted) setState(() => _me = saved);
        })
        .catchError((_) {});
  }

  Future<void> _changeAvatar() async {
    // Capture context-derived values up front so nothing reads `context` across
    // the upload's async gap.
    final authBloc = context.read<AuthBloc>();
    final updated = context.t('account.avatar.updated');
    final failed = context.t('account.avatar.failed');

    final List<ChosenFile> picked;
    try {
      picked = await pickFilesToUpload(
        context,
        kind: FilePickKind.image,
        withData: kIsWeb,
      );
    } catch (_) {
      // A dialog that cannot open used to throw straight past this screen.
      if (mounted) _toast(failed, kind: GlassToastKind.error);
      return;
    }
    // An empty list means cancelled — nothing to report.
    if (picked.isEmpty) return;
    final file = picked.first;
    final multipart = kIsWeb
        ? (file.bytes == null
              ? null
              : MultipartFile.fromBytes(file.bytes!, filename: file.name))
        : (file.path == null
              ? null
              : await MultipartFile.fromFile(file.path!, filename: file.name));
    if (multipart == null) return;

    setState(() => _avatarBusy = true);
    try {
      // The returned URL carries a fresh `?v=` token, so AppAvatar fetches the
      // new picture under a new cache key. Refresh AuthUser so the shell avatar
      // (which reads AuthUser.avatarUrl) updates too.
      final url = await _account.uploadAvatar(multipart);
      if (!mounted) return;
      setState(() => _me = _me!.copyWith(avatarUrl: url));
      authBloc.add(const AuthChecked());
      _toast(updated);
    } catch (_) {
      if (mounted) _toast(failed, kind: GlassToastKind.error);
    } finally {
      if (mounted) setState(() => _avatarBusy = false);
    }
  }

  Future<void> _removeAvatar() async {
    final authBloc = context.read<AuthBloc>();
    final removed = context.t('account.avatar.removed');
    final failed = context.t('account.avatar.failed');
    setState(() => _avatarBusy = true);
    try {
      await _account.deleteAvatar();
      if (!mounted) return;
      setState(() => _me = _me!.copyWith(clearAvatar: true));
      authBloc.add(const AuthChecked());
      _toast(removed);
    } catch (_) {
      if (mounted) _toast(failed, kind: GlassToastKind.error);
    } finally {
      if (mounted) setState(() => _avatarBusy = false);
    }
  }

  Future<void> _editAvatar() async {
    if (_avatarBusy) return;
    final hasAvatar = (_me!.avatarUrl ?? '').isNotEmpty;
    if (!hasAvatar) {
      _changeAvatar();
      return;
    }
    final action = await showAvatarActions(context);
    if (action == AvatarAction.change) {
      _changeAvatar();
    } else if (action == AvatarAction.remove) {
      _removeAvatar();
    }
  }

  /// Signs in again with Apple or Google for [me]'s address change (HP-77).
  SocialReconfirm _reconfirm(Me me) => SocialReconfirm(
    repository: context.read<SocialRepository>(),
    client: context.read<NativeSocialClient>(),
    storage: context.read<AppStorage>(),
    routeOf: socialRouter(
      officialBuild: context.read<AppConfigBloc>().state.officialBuild,
    ),
    accountId: me.id,
  );

  Future<void> _changeEmail({SocialLinkReturn? back}) async {
    final me = _me;
    if (me == null) return;
    final toast = context.t('account.emailModal.sentToast');
    final outcome = await showChangeEmail(
      context,
      _account,
      me,
      reconfirm: _reconfirm(me),
      back: back,
    );
    if (!mounted) return;
    switch (outcome) {
      case EmailChangeOutcome.sent:
        _toast(toast);
        _load();
      case EmailChangeOutcome.setPassword:
        await _resetPassword();
      case EmailChangeOutcome.signingIn || null:
        break;
    }
  }

  /// A sign-in begun in the browser to confirm an address change is back:
  /// the dialog opens again with the address and sends it (HP-77).
  Future<void> _onEmailConfirmReturn() async {
    final back = emailConfirmReturns.value;
    // While the account still loads, [_load] takes it once it is there.
    if (back == null || !mounted || _me == null) return;
    emailConfirmReturns.value = null;
    // Started by another account on this device: not this person's to send.
    if (back.account != _me!.id) return;
    await _changeEmail(back: back);
  }

  Future<void> _resetPassword() async {
    final toast = context.t('account.passwordModal.sentToast');
    final ok = await showConfirm(
      context,
      icon: LucideIcons.keyRound,
      title: context.t('account.passwordModal.title'),
      message: context.t('account.passwordModal.message'),
      confirmLabel: context.t('account.passwordModal.confirm'),
      onConfirm: () => _account.sendPasswordReset(),
    );
    if (ok == true) _toast(toast);
  }

  Future<void> _enable2fa() async {
    final toast = context.t('twofa.enabledToast');
    final enabled = await show2faWizard(context, _account);
    if (enabled == true) {
      _toast(toast);
      _load();
    }
  }

  Future<void> _disable2fa() async {
    final toast = context.t('twofa.disabledToast');
    final disabled = await show2faDisable(context, _account);
    if (disabled == true) {
      _toast(toast);
      _load();
    }
  }

  Future<void> _revokeSession(DeviceSession s) async {
    final toast = context.t('account.sessions.revokedToast');
    final ok = await showConfirm(
      context,
      icon: LucideIcons.logOut,
      title: context.t('account.sessions.revokeTitle'),
      message: context.t(
        'account.sessions.revokeMessage',
        variables: {
          'device':
              s.client ?? s.os ?? context.t('account.sessions.thisDevice'),
        },
      ),
      confirmLabel: context.t('account.sessions.signOut'),
      danger: true,
      onConfirm: () => _account.revokeSession(s.id),
    );
    if (ok == true) {
      _toast(toast);
      _load();
    }
  }

  Future<void> _revokeOthers() async {
    final toast = context.t('account.sessions.revokeOthersToast');
    final ok = await showConfirm(
      context,
      icon: LucideIcons.logOut,
      title: context.t('account.sessions.revokeOthersTitle'),
      message: context.t('account.sessions.revokeOthersMessage'),
      confirmLabel: context.t('account.sessions.revokeOthersConfirm'),
      danger: true,
      onConfirm: () => _account.revokeOtherSessions(),
    );
    if (ok == true) {
      _toast(toast);
      _load();
    }
  }

  Future<void> _dataReport() async {
    final toast = context.t('account.data.requestedToast');
    final ok = await showConfirm(
      context,
      icon: LucideIcons.download,
      title: context.t('account.data.request'),
      message: context.t('account.data.requestModalMessage'),
      confirmLabel: context.t('account.data.requestModalConfirm'),
      onConfirm: () => _account.requestDataReport(),
    );
    if (ok == true) _toast(toast);
  }

  Future<void> _deleteAccount() async {
    final done = await showDeleteAccount(context, _account);
    if (done == true && mounted) {
      context.read<AuthBloc>().add(const LogoutRequested());
    }
  }

  void _onTogglePrefs(NotifPrefs next) {
    final failed = context.t('account.notifications.saveFailed');
    setState(() => _prefs = next);
    _prefsDebounce?.cancel();
    _prefsDebounce = Timer(const Duration(milliseconds: 450), () async {
      try {
        final saved = await _account.saveNotificationPrefs(next);
        if (mounted) setState(() => _prefs = saved);
      } catch (_) {
        if (mounted) _toast(failed, kind: GlassToastKind.error);
      }
    });
  }

  // --- build ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (_loading && _me == null) {
      return const Center(child: HiveLoader());
    }
    if (_me == null) return _unreachable();

    // Phone: an index list whose rows open one section at a time, so the
    // surface never overloads. Desktop / tablet: a rail of the same sections.
    if (context.isCompact) return _compactView();
    return _wideView();
  }

  /// The account could not be loaded: the server is down, unreachable or
  /// gone. The way out stays open: switching to another server and signing
  /// out need nothing from this one.
  Widget _unreachable() {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, 24, 24, context.bottomGutter + 24),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight - 48),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    context.t('account.retryError'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.inkSoft),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: FilledButton(
                      onPressed: _load,
                      child: Text(context.t('common.retry')),
                    ),
                  ),
                  const SizedBox(height: 28),
                  const ServerCard(),
                  const SizedBox(height: 12),
                  Center(
                    child: TextButton.icon(
                      onPressed: () =>
                          context.read<AuthBloc>().add(const LogoutRequested()),
                      icon: const Icon(LucideIcons.logOut, size: 15),
                      label: Text(context.t('account.signOut')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Desktop and tablet: the sections in a rail on the left and the one that
  /// is open on the right (HIN-110), the same sections the phone's index
  /// lists. A wall of every card at once made the reader scan a dozen of them
  /// to find one switch.
  Widget _wideView() {
    final user = context.read<AuthBloc>().state.user;
    final me = _me!;
    final visible = _visibleSections();
    final section = visible.contains(_wideSection)
        ? _wideSection
        : _SettingsSection.security;
    String group(_SettingsSection s) => context.t(switch (s) {
      _SettingsSection.security ||
      _SettingsSection.sessions ||
      _SettingsSection.access ||
      _SettingsSection.tokens => 'account.rail.account',
      _SettingsSection.notifications ||
      _SettingsSection.time ||
      _SettingsSection.appearance => 'account.rail.preferences',
      _SettingsSection.data ||
      _SettingsSection.blocked ||
      _SettingsSection.trustedSenders ||
      _SettingsSection.danger => 'account.rail.privacy',
      _SettingsSection.help => 'account.rail.help',
    });
    final adminGroup = context.t('account.rail.administration');
    return PageChrome(
      title: context.t('nav.settings'),
      child: RefreshIndicator(
        onRefresh: _load,
        child: SettingsSplitLayout<Object>(
          header: SettingsRailHeader(
            leading: AppAvatar(
              name: me.displayName,
              imageUrl: me.avatarUrl,
              radius: 16,
            ),
            title: me.displayName,
            subtitle: userHandle(me.username),
          ),
          entries: [
            for (final item in _settingsMenu)
              if (visible.contains(item.section))
                SettingsNavEntry<Object>(
                  id: item.section,
                  icon: item.icon,
                  label: _sectionTitle(item.section),
                  group: group(item.section),
                ),
            // The admin area and Organisation (HIN-129) are pages of their own:
            // the entries leave this one, as the glyph after them says.
            if (user?.isAdmin ?? false)
              SettingsNavEntry<Object>(
                id: _RailLink.admin,
                icon: LucideIcons.shieldUser,
                label: context.t('settings.adminArea'),
                group: adminGroup,
                trailing: LucideIcons.externalLink,
              ),
            if (user?.isOrgAdmin ?? false)
              SettingsNavEntry<Object>(
                id: _RailLink.organization,
                icon: LucideIcons.building2,
                label: context.t('settings.organization'),
                group: adminGroup,
                trailing: LucideIcons.externalLink,
              ),
            if (user?.isModerator ?? false)
              SettingsNavEntry<Object>(
                id: _RailLink.moderation,
                icon: LucideIcons.flag,
                label: context.t('moderation.queue.title'),
                group: adminGroup,
                trailing: LucideIcons.externalLink,
                badge: const OpenCasesBadge(gap: 6),
              ),
          ],
          selected: section,
          onSelect: (id) {
            switch (id) {
              case _RailLink.admin:
                context.go('/admin');
              case _RailLink.organization:
                context.go('/organization');
              case _RailLink.moderation:
                context.go(moderationLocation());
              case final _SettingsSection s:
                setState(() => _wideSection = s);
            }
          },
          body: KeyedSubtree(
            key: ValueKey(section),
            child: section == _SettingsSection.security
                // The profile heads the first section rather than standing
                // above every one of them: name, roles, Profil bearbeiten and
                // Abmelden are where the page opens.
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _profileHero(),
                      const SizedBox(height: 16),
                      _securitySection(),
                    ],
                  )
                : _sectionCard(section),
          ),
        ),
      ),
    );
  }

  /// The sections this account has, in the phone index's order: tokens only
  /// with the MCP server, time only with the extended time module, blocked
  /// people only on a server that knows blocking.
  List<_SettingsSection> _visibleSections() => [
    for (final item in _settingsMenu)
      if (!(item.section == _SettingsSection.tokens && !_mcpEnabled) &&
          !(item.section == _SettingsSection.time && !_advancedTime) &&
          !(item.section == _SettingsSection.blocked && !_moderation))
        item.section,
  ];

  // --- compact (phone) master → detail --------------------------------------

  /// Phone layout: list ↔ detail in-page navigation. Both steps live on the
  /// same `/settings` route, so the shell's back button is wired through
  /// [PageChrome] — in a detail it returns to the index, on the index it pops
  /// back to where settings was opened from.
  Widget _compactView() {
    final section = _section;
    if (section != null) {
      return PageChrome(
        title: _sectionTitle(section),
        onBack: () => context.go('/settings'),
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            key: ValueKey(section),
            padding: context.pagePadding,
            children: [_sectionCard(section)],
          ),
        ),
      );
    }
    // Index: the hero (profile + sign-out) above a grouped list of categories.
    // The explicit title also resets any stale chrome a closed detail published.
    return PageChrome(
      title: context.t('nav.settings'),
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: context.pagePadding,
          children: [
            _profileHero(),
            const SizedBox(height: 16),
            _sectionMenu(),
          ],
        ),
      ),
    );
  }

  /// The grouped list of category rows on the compact index. The Admin area —
  /// when the user is an admin — sits here as its own top-level entry (it
  /// navigates to `/admin` rather than opening an in-page section).
  Widget _sectionMenu() {
    final isAdmin = context.read<AuthBloc>().state.user?.isAdmin ?? false;
    final isOrgAdmin = context.read<AuthBloc>().state.user?.isOrgAdmin ?? false;
    final isModerator =
        context.read<AuthBloc>().state.user?.isModerator ?? false;
    final visible = _visibleSections().toSet();
    final tiles = <Widget>[];
    for (final item in _settingsMenu) {
      if (!visible.contains(item.section)) continue;
      tiles.add(
        _navTile(
          icon: item.icon,
          title: _sectionTitle(item.section),
          subtitle: _sectionSubtitle(item.section),
          danger: item.section == _SettingsSection.danger,
          onTap: () => context.go('/settings?section=${item.section.name}'),
        ),
      );
      if (item.section == _SettingsSection.appearance && isAdmin) {
        tiles.add(
          _navTile(
            icon: LucideIcons.shieldUser,
            title: context.t('settings.adminArea'),
            subtitle: context.t('settings.adminAreaDesc'),
            onTap: () => context.go('/admin'),
          ),
        );
      }
      // Organisation (HIN-129): its own role, beside the admin area.
      if (item.section == _SettingsSection.appearance && isOrgAdmin) {
        tiles.add(
          _navTile(
            icon: LucideIcons.building2,
            title: context.t('settings.organization'),
            subtitle: context.t('settings.organizationDesc'),
            onTap: () => context.go('/organization'),
          ),
        );
      }
      // Moderation (HIN-174), with the cases waiting.
      if (item.section == _SettingsSection.appearance && isModerator) {
        tiles.add(
          _navTile(
            icon: LucideIcons.flag,
            title: context.t('moderation.queue.title'),
            subtitle: context.t('moderation.queue.settingsHint'),
            badge: const OpenCasesBadge(gap: 8),
            onTap: () => context.go(moderationLocation()),
          ),
        );
      }
    }
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
        border: Border.all(color: AppColors.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < tiles.length; i++) ...[
            if (i > 0)
              Divider(height: 1, indent: 62, color: AppColors.hairline2),
            tiles[i],
          ],
        ],
      ),
    );
  }

  /// A tappable navigation row: amber (or red) icon tile, title, subtitle and a
  /// chevron, as the compact index lists them.
  Widget _navTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool danger = false,
    Widget? badge,
  }) {
    final accent = danger ? AppColors.danger : AppColors.accentStrong;
    final accentBg = danger
        ? AppColors.danger.withValues(alpha: 0.12)
        : AppColors.accentSoft;
    return Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: accentBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 18, color: accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontFamily: AppTheme.fontBrand,
                          fontSize: AppType.body,
                          fontWeight: FontWeight.w700,
                          color: danger ? AppColors.dangerInk : AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppType.caption,
                          height: 1.35,
                          color: AppColors.inkSoft,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ?badge,
                Icon(
                  forwardChevron(context),
                  size: 18,
                  color: AppColors.inkFaint,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _sectionTitle(_SettingsSection s) => context.t(switch (s) {
    _SettingsSection.security => 'account.security.title',
    _SettingsSection.sessions => 'account.sessions.title',
    _SettingsSection.notifications => 'account.notifications.title',
    _SettingsSection.time => 'account.timeTracking.title',
    _SettingsSection.access => 'account.access.title',
    _SettingsSection.tokens => 'account.tokens.title',
    _SettingsSection.appearance => 'account.appearance.title',
    _SettingsSection.data => 'account.data.title',
    _SettingsSection.blocked => 'account.blocked.title',
    _SettingsSection.trustedSenders => 'account.trustedSenders.title',
    _SettingsSection.help => 'account.help.title',
    _SettingsSection.danger => 'account.danger.title',
  });

  String _sectionSubtitle(_SettingsSection s) => context.t(switch (s) {
    _SettingsSection.security => 'account.security.subtitle',
    _SettingsSection.sessions => 'account.sessions.subtitle',
    _SettingsSection.notifications => 'account.notifications.subtitle',
    _SettingsSection.time => 'account.timeTracking.subtitle',
    _SettingsSection.access => 'account.access.subtitle',
    _SettingsSection.tokens => 'account.tokens.subtitle',
    _SettingsSection.appearance => 'account.appearance.subtitle',
    _SettingsSection.data => 'account.data.subtitle',
    _SettingsSection.blocked => 'account.blocked.subtitle',
    _SettingsSection.trustedSenders => 'account.trustedSenders.subtitle',
    _SettingsSection.help => 'account.help.subtitle',
    _SettingsSection.danger => 'account.danger.subtitle',
  });

  Widget _sectionCard(_SettingsSection s) => switch (s) {
    _SettingsSection.security => _securitySection(),
    _SettingsSection.sessions => _sessionsSection(),
    _SettingsSection.notifications => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _notificationsSection(),
        // Shift planning only: the personal feed of one's shifts (HIN-47).
        const ShiftFeedSlot(),
      ],
    ),
    _SettingsSection.time => const Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TimePreferencesSection(),
        SizedBox(height: 16),
        AvailabilitySection(),
        // Draws nothing, and no gap, where the organisation has the import off.
        CalendarSubscriptionsSlot(),
      ],
    ),
    _SettingsSection.access => _accessSection(),
    _SettingsSection.tokens => const PatSection(),
    _SettingsSection.appearance => _appearanceSection(),
    _SettingsSection.data => _dataSection(),
    _SettingsSection.blocked => const BlockedPeopleSection(),
    _SettingsSection.trustedSenders => const TrustedSendersSection(),
    _SettingsSection.help => const HelpContactSection(),
    _SettingsSection.danger => _dangerSection(),
  };

  // --- profile hero ---------------------------------------------------------

  Widget _profileHero() {
    final me = _me!;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppTheme.radiusCard),
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    AppColors.rail,
                    AppColors.primary,
                    AppColors.accentStrong,
                  ],
                  stops: const [0, 0.55, 1.4],
                ),
              ),
            ),
          ),
          const Positioned.fill(
            child: HoneycombBackground(opacity: 0.06, color: Colors.white),
          ),
          const Positioned(
            right: -10,
            top: -10,
            child: Opacity(
              opacity: 0.10,
              child: HexMark(size: 120, color: Colors.white),
            ),
          ),
          ResponsiveBuilder(
            builder: (context, size) {
              final column = size == LayoutSize.compact;
              final identity = _heroIdentity(me, onDark: true, compact: column);
              final actions = _heroActions(compact: column);
              return Padding(
                padding: EdgeInsets.all(column ? 16 : 20),
                child: Flex(
                  direction: column ? Axis.vertical : Axis.horizontal,
                  crossAxisAlignment: column
                      ? CrossAxisAlignment.stretch
                      : CrossAxisAlignment.center,
                  children: [
                    Expanded(flex: column ? 0 : 1, child: identity),
                    SizedBox(width: column ? 0 : 16, height: column ? 14 : 0),
                    actions,
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _heroIdentity(Me me, {required bool onDark, bool compact = false}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _EditableAvatar(
          name: me.displayName,
          imageUrl: me.avatarUrl,
          busy: _avatarBusy,
          onTap: _editAvatar,
          radius: compact ? 24 : 28,
        ),
        SizedBox(width: compact ? 12 : 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Flexible(
                    child: Text(
                      me.displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontBrand,
                        fontSize: compact ? AppType.heading : AppType.heading,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  if ((me.pronouns ?? '').trim().isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Text(
                      me.pronouns!.trim(),
                      style: TextStyle(
                        fontSize: compact ? AppType.caption : AppType.label,
                        fontWeight: FontWeight.w600,
                        color: Colors.white.withValues(alpha: 0.7),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '${userHandle(me.username)} · ${me.title ?? _originLabel(context, me)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppType.label,
                  color: Colors.white.withValues(alpha: 0.78),
                ),
              ),
              SizedBox(height: compact ? 8 : 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final role in me.roles)
                    AccountPill(
                      label: _roleLabel(role),
                      color: Colors.white,
                      background: Colors.white.withValues(alpha: 0.18),
                    ),
                  if (me.createdAt != null)
                    AccountPill(
                      label: context.t(
                        'account.memberSince',
                        variables: {'date': _monthYear(me.createdAt!)},
                      ),
                      icon: LucideIcons.calendar,
                      color: Colors.white,
                      background: Colors.white.withValues(alpha: 0.12),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _heroActions({bool compact = false}) {
    final editProfile = FilledButton.icon(
      onPressed: _editProfile,
      style: FilledButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.primary,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      ),
      icon: const Icon(LucideIcons.pencil, size: 15),
      label: Text(context.t('account.editProfile')),
    );
    final signOut = TextButton.icon(
      onPressed: () => context.read<AuthBloc>().add(const LogoutRequested()),
      style: TextButton.styleFrom(
        foregroundColor: Colors.white.withValues(alpha: 0.85),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 12 : 8,
          vertical: 11,
        ),
      ),
      icon: const Icon(LucideIcons.logOut, size: 15),
      label: Text(context.t('account.signOut')),
    );

    // Mobile: lay the two actions side by side (Edit primary, Sign out
    // secondary) instead of stacking them — saves a full button's height.
    if (compact) {
      return Row(
        children: [
          Expanded(child: editProfile),
          const SizedBox(width: 10),
          signOut,
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [editProfile, const SizedBox(height: 8), signOut],
    );
  }

  // --- email & security -----------------------------------------------------

  Widget _securitySection() {
    final me = _me!;
    final sso = me.origin.isSso;
    return AccountSection(
      icon: LucideIcons.shieldCheck,
      title: context.t('account.security.title'),
      subtitle: context.t('account.security.subtitle'),
      children: [
        SettingRow(
          label: context.t('account.security.email'),
          description: me.email,
          stack: context.isCompact,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AccountPill(
                label: me.emailVerified
                    ? context.t('account.security.verified')
                    : context.t('account.security.unverified'),
                icon: me.emailVerified
                    ? LucideIcons.circleCheck
                    : LucideIcons.info,
                color: me.emailVerified ? AppColors.success : AppColors.warning,
              ),
              if (!sso) ...[
                const SizedBox(width: 8),
                AccountActionButton(
                  label: context.t('account.security.change'),
                  icon: LucideIcons.pencil,
                  onPressed: _changeEmail,
                ),
              ],
            ],
          ),
        ),
        if (me.pendingEmail != null) ...[
          const SizedBox(height: 4),
          AccountNote(
            text: context.t(
              'account.security.pendingEmail',
              variables: {'email': me.pendingEmail!},
            ),
          ),
          const SizedBox(height: 4),
        ],
        if (sso)
          AccountNote(
            text: context.t(
              'account.security.ssoManaged',
              variables: {'provider': me.origin.protocol ?? ''},
            ),
            icon: LucideIcons.lock,
            tone: AccountNoteTone.info,
          ),
        if (!sso) ...[
          Divider(height: 1, color: AppColors.hairline2),
          SettingRow(
            label: context.t('account.security.password'),
            description: me.passwordChangedAt != null
                ? context.t(
                    'account.security.passwordChanged',
                    variables: {'date': _monthYear(me.passwordChangedAt!)},
                  )
                : context.t('account.security.passwordResetHint'),
            stack: context.isCompact,
            trailing: AccountActionButton(
              label: context.t('account.security.reset'),
              icon: LucideIcons.keyRound,
              onPressed: _resetPassword,
            ),
          ),
          // Sign-in with Apple and Google (HP-25): nothing here while the
          // server offers neither and nothing is linked.
          SocialLinksSection(
            accountId: me.id,
            email: me.email,
            twoFactorOn: me.twoFactor.enabled,
            onPasswordReset: _resetPassword,
          ),
        ],
        Divider(height: 1, color: AppColors.hairline2),
        SettingRow(
          label: context.t('account.security.twoFactor'),
          description: me.twoFactor.enabled
              ? context.t(
                  'account.security.twoFactorOn',
                  count: me.twoFactor.recoveryRemaining,
                )
              : context.t('account.security.twoFactorOff'),
          stack: context.isCompact,
          trailing: me.twoFactor.enabled
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AccountActionButton(
                      label: context.t('account.security.codes'),
                      icon: LucideIcons.keyRound,
                      onPressed: () =>
                          show2faManage(context, _account).then((_) => _load()),
                    ),
                    const SizedBox(width: 8),
                    AccountActionButton(
                      label: context.t('account.security.disable'),
                      danger: true,
                      onPressed: _disable2fa,
                    ),
                  ],
                )
              : FilledButton.icon(
                  onPressed: _enable2fa,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 9,
                    ),
                  ),
                  icon: const Icon(LucideIcons.shieldCheck, size: 15),
                  label: Text(context.t('account.security.enable')),
                ),
        ),
      ],
    );
  }

  // --- sessions -------------------------------------------------------------

  /// How many device rows the settings screen shows before the expander.
  ///
  /// Enough to answer "is anything signed in that should not be" at a glance —
  /// this device plus the three most recent — without the section becoming the
  /// longest thing on the page. Fifteen devices is an ordinary number for an
  /// account a couple of years old, and fifteen rows buried every setting
  /// underneath them.
  static const int _sessionsPreview = 4;

  /// The rows on screen: the whole list once expanded, the newest few until
  /// then. The current device is always among them — the server orders by last
  /// activity, and nothing is more recently active than the device asking.
  List<DeviceSession> get _visibleSessions =>
      _sessionsExpanded ? _sessions : _sessions.take(_sessionsPreview).toList();

  /// The largest page the server will serve; it clamps anything above this.
  static const int _sessionsPageSize = 100;

  /// Shows the rest of the list, fetching the next page when one is missing.
  Future<void> _expandSessions() async {
    if (_sessions.length >= _sessionsTotal || _sessionsLoadingMore) {
      setState(() => _sessionsExpanded = true);
      return;
    }
    setState(() {
      _sessionsExpanded = true;
      _sessionsLoadingMore = true;
    });
    try {
      // Re-fetched from the first page rather than appended: revoking a device
      // elsewhere shifts every later row, and an offset page would then repeat
      // one session and skip another. One page is also all of them in practice
      // — the server caps a page at this size, and an account with more live
      // sessions than that has a problem no expander is going to solve.
      final page = await _account.sessionsPage(size: _sessionsPageSize);
      if (!mounted) return;
      setState(() {
        _sessions = page.items;
        _sessionsTotal = page.total;
        _sessionsLoadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _sessionsLoadingMore = false;
        // Back to the preview: an expander that opened onto the same four rows
        // it already showed looks like the button is broken.
        _sessionsExpanded = false;
      });
      _toast('errors.unexpected', kind: GlassToastKind.error);
    }
  }

  Widget _sessionsSection() {
    final others = _sessions.where((s) => !s.current).toList();
    final visible = _visibleSessions;
    // What is still behind the expander, not what the account has: once the
    // page is fetched these rows are everything that will ever be shown, and
    // an expander offering "50 more" that re-fetches the same hundred is a
    // button that costs a request to change nothing.
    final hidden = _sessionsExpanded ? 0 : _sessionsTotal - visible.length;
    return AccountSection(
      icon: LucideIcons.monitorSmartphone,
      title: context.t('account.sessions.title'),
      subtitle: context.t('account.sessions.devices', count: _sessionsTotal),
      trailing: others.isEmpty
          ? null
          : AccountActionButton(
              label: context.t('account.sessions.signOutOthers'),
              icon: LucideIcons.logOut,
              danger: true,
              onPressed: _revokeOthers,
            ),
      children: [
        for (var i = 0; i < visible.length; i++) ...[
          if (i > 0) Divider(height: 1, color: AppColors.hairline2),
          _sessionRow(visible[i]),
        ],
        if (hidden > 0 ||
            _sessionsExpanded && _sessionsTotal > _sessionsPreview)
          Divider(height: 1, color: AppColors.hairline2),
        if (hidden > 0)
          _SessionsExpander(
            label: context.t('account.sessions.showAll', count: hidden),
            busy: _sessionsLoadingMore,
            expanded: false,
            onPressed: _expandSessions,
          )
        else if (_sessionsExpanded && _sessionsTotal > _sessionsPreview)
          _SessionsExpander(
            label: context.t('account.sessions.showFewer'),
            busy: false,
            expanded: true,
            onPressed: () => setState(() => _sessionsExpanded = false),
          ),
      ],
    );
  }

  Widget _sessionRow(DeviceSession s) {
    final icon = switch (s.kind) {
      'phone' => LucideIcons.smartphone,
      'tablet' => LucideIcons.tablet,
      _ => LucideIcons.monitor,
    };
    final meta = [
      if (s.location != null) s.location!,
      if (s.ipMasked != null) s.ipMasked!,
      if (s.lastActive != null) _relative(s.lastActive!),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppColors.surfaceMuted,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.hairline),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 17, color: AppColors.inkSoft),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        '${s.os ?? '—'} · ${s.client ?? s.app ?? ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppType.label,
                          fontWeight: FontWeight.w600,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    if (s.current) ...[
                      const SizedBox(width: 8),
                      AccountPill(
                        label: context.t('account.sessions.thisDevice'),
                      ),
                    ],
                  ],
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    meta,
                    style: TextStyle(
                      fontSize: AppType.caption,
                      color: AppColors.inkSoft,
                    ),
                    softWrap: true,
                  ),
                ],
              ],
            ),
          ),
          if (!s.current) ...[
            const SizedBox(width: 8),
            IconButton(
              tooltip: context.t('account.sessions.signOut'),
              visualDensity: VisualDensity.compact,
              icon: const Icon(
                LucideIcons.logOut,
                size: 17,
                color: AppColors.danger,
              ),
              onPressed: () => _revokeSession(s),
            ),
          ],
        ],
      ),
    );
  }

  // --- notifications --------------------------------------------------------

  /// The notification events this server has: the shift events only while
  /// shift planning is on. Watched, so an admin's switch shows here at once.
  List<({String id, IconData icon, bool locked})> get _visibleNotifEvents {
    final shifts =
        context.watch<AppConfigBloc>().state.meta?.shiftPlanning ?? false;
    final moderator = context.select<AuthBloc, bool>(
      (bloc) => bloc.state.user?.isModerator ?? false,
    );
    return [
      for (final e in _notifEvents)
        if ((e.id != 'shifts' || shifts) && (e.id != 'moderation' || moderator))
          e,
    ];
  }

  Widget _notificationsSection() {
    final prefs = _prefs!;
    return AccountSection(
      icon: LucideIcons.bell,
      title: context.t('account.notifications.title'),
      subtitle: context.t('account.notifications.subtitle'),
      children: [
        _channelMaster(
          context.t('account.notifications.emailChannel'),
          LucideIcons.mail,
          prefs.emailEnabled,
          (v) => _onTogglePrefs(prefs.copyWith(emailEnabled: v)),
        ),
        Divider(height: 1, color: AppColors.hairline2),
        _channelMaster(
          context.t('account.notifications.pushChannel'),
          LucideIcons.smartphone,
          prefs.pushEnabled,
          (v) => _onTogglePrefs(prefs.copyWith(pushEnabled: v)),
          undeliverableHere: !pushSupportedOnThisPlatform,
        ),
        Divider(height: 1, color: AppColors.hairline2),
        // HIN-131: when e-mail and push may arrive (HIN-129's days within).
        NotificationScheduleRow(prefs: prefs, onChanged: _onTogglePrefs),
        const SizedBox(height: 8),
        if (context.isCompact)
          ..._visibleNotifEvents.map(_notifCard)
        else ...[
          _matrixHeader(),
          for (final e in _visibleNotifEvents) _matrixRow(e),
        ],
      ],
    );
  }

  /// One channel's master switch.
  ///
  /// [undeliverableHere] says the *device* cannot receive this channel — Linux
  /// and the web build have no push service — and changes only the sentence
  /// under the label. The switch stays live and the stored value is untouched
  /// on purpose: these preferences belong to the account, not to this device,
  /// and the phone in the user's pocket is the thing they actually govern.
  /// Disabling the controls here would have let a desktop session quietly turn
  /// push off everywhere.
  Widget _channelMaster(
    String label,
    IconData icon,
    bool value,
    ValueChanged<bool> onChanged, {
    bool undeliverableHere = false,
  }) {
    return SettingRow(
      label: label,
      description: undeliverableHere
          ? context.t('account.notifications.pushUnsupported')
          : value
          ? context.t('account.notifications.channelOn')
          : context.t('account.notifications.channelOff'),
      icon: icon,
      trailing: HiveSwitch(value: value, onChanged: onChanged),
    );
  }

  Widget _matrixHeader() {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 6, left: 2, right: 2),
      child: Row(
        children: [
          const Spacer(),
          _colLabel(context.t('account.notifications.colEmail')),
          const SizedBox(width: 16),
          _colLabel(context.t('account.notifications.colPush')),
        ],
      ),
    );
  }

  String _eventLabel(String id) =>
      context.t('account.notifications.event.$id.label');
  String _eventDesc(String id) =>
      context.t('account.notifications.event.$id.desc');

  Widget _colLabel(String label) => SizedBox(
    width: 40,
    child: Text(
      label,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: AppType.caption,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.3,
        color: AppColors.inkFaint,
      ),
    ),
  );

  ChannelPair _channelOf(String id) =>
      _prefs!.events[id] ?? const ChannelPair(email: false, push: false);

  void _setChannel(String id, {bool? email, bool? push}) {
    final events = Map<String, ChannelPair>.from(_prefs!.events);
    events[id] = _channelOf(id).copyWith(email: email, push: push);
    _onTogglePrefs(_prefs!.copyWith(events: events));
  }

  Widget _matrixRow(({String id, IconData icon, bool locked}) e) {
    final pair = _channelOf(e.id);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Icon(e.icon, size: 16, color: AppColors.inkSoft),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _eventLabel(e.id),
                  style: TextStyle(
                    fontSize: AppType.label,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                Text(
                  _eventDesc(e.id),
                  style: TextStyle(
                    fontSize: AppType.caption,
                    color: AppColors.inkSoft,
                  ),
                  softWrap: true,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          _matrixCell(
            locked: e.locked,
            value: pair.email,
            enabled: _prefs!.emailEnabled,
            onChanged: (v) => _setChannel(e.id, email: v),
          ),
          const SizedBox(width: 16),
          _matrixCell(
            locked: e.locked,
            value: pair.push,
            enabled: _prefs!.pushEnabled,
            onChanged: (v) => _setChannel(e.id, push: v),
          ),
        ],
      ),
    );
  }

  Widget _matrixCell({
    required bool locked,
    required bool value,
    required bool enabled,
    required ValueChanged<bool> onChanged,
  }) {
    return SizedBox(
      width: 40,
      child: Center(
        child: locked
            ? Tooltip(
                message: context.t('account.notifications.alwaysOn'),
                child: Icon(
                  LucideIcons.lock,
                  size: 15,
                  color: AppColors.inkFaint,
                ),
              )
            : HiveSwitch(
                value: enabled && value,
                onChanged: enabled ? onChanged : null,
              ),
      ),
    );
  }

  /// Phone layout: one card per event with stacked Email / Push rows.
  Widget _notifCard(({String id, IconData icon, bool locked}) e) {
    final pair = _channelOf(e.id);
    Widget channel(
      String label,
      bool value,
      bool enabled,
      ValueChanged<bool>? onChanged,
    ) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: AppType.label,
                  color: AppColors.inkSoft,
                ),
              ),
            ),
            if (e.locked)
              AccountPill(label: context.t('account.notifications.alwaysOn'))
            else
              HiveSwitch(
                value: enabled && value,
                onChanged: enabled ? onChanged : null,
              ),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 12),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(e.icon, size: 16, color: AppColors.inkSoft),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  _eventLabel(e.id),
                  style: TextStyle(
                    fontSize: AppType.label,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            _eventDesc(e.id),
            style: TextStyle(
              fontSize: AppType.caption,
              color: AppColors.inkSoft,
            ),
            softWrap: true,
          ),
          channel(
            context.t('account.notifications.colEmail'),
            pair.email,
            _prefs!.emailEnabled,
            (v) => _setChannel(e.id, email: v),
          ),
          channel(
            context.t('account.notifications.colPush'),
            pair.push,
            _prefs!.pushEnabled,
            (v) => _setChannel(e.id, push: v),
          ),
        ],
      ),
    );
  }

  // --- access ---------------------------------------------------------------

  Widget _accessSection() {
    return AccountSection(
      icon: LucideIcons.layers,
      title: context.t('account.access.title'),
      subtitle: context.t('account.access.subtitle'),
      trailing: TileSelector<bool>(
        value: _accessTeams,
        onChanged: (v) => setState(() => _accessTeams = v),
        options: [
          TileOption(value: true, label: context.t('account.access.teams')),
          TileOption(value: false, label: context.t('account.access.projects')),
        ],
      ),
      children: [
        if (_accessTeams)
          if (_teams.isEmpty)
            _emptyRow(context.t('account.access.noTeams'))
          else
            for (var i = 0; i < _teams.length; i++) ...[
              if (i > 0) Divider(height: 1, color: AppColors.hairline2),
              _accessRow(
                glyph: _teams[i].key,
                color: HSLColor.fromAHSL(
                  1,
                  _teams[i].hue.toDouble(),
                  0.5,
                  0.55,
                ).toColor(),
                name: _teams[i].name,
                meta: context.t(
                  'account.access.members',
                  count: _teams[i].members,
                ),
                role: _roleLabel(_teams[i].role),
                onTap: () => context.go('/teams/${_teams[i].id}'),
              ),
            ]
        else if (_projects.isEmpty)
          _emptyRow(context.t('account.access.noProjects'))
        else
          for (var i = 0; i < _projects.length; i++) ...[
            if (i > 0) Divider(height: 1, color: AppColors.hairline2),
            _accessRow(
              glyph: _projects[i].key,
              color: _parseHex(_projects[i].color),
              name: _projects[i].name,
              meta: _projects[i].key,
              role: _roleLabel(_projects[i].role),
              onTap: () => context.go('/issues?projectId=${_projects[i].id}'),
            ),
          ],
      ],
    );
  }

  /// Localizes a server role label (e.g. "Member" → "Mitglied"); unknown roles
  /// pass through unchanged.
  String _roleLabel(String role) {
    final key = 'account.roles.${role.toLowerCase()}';
    final translated = context.t(key);
    return translated == key ? role : translated;
  }

  Widget _accessRow({
    required String glyph,
    required Color color,
    required String name,
    required String meta,
    required String role,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: color.withValues(alpha: 0.4)),
                ),
                alignment: Alignment.center,
                child: Text(
                  glyph.isEmpty
                      ? '?'
                      : glyph.substring(
                          0,
                          glyph.length >= 3 ? 3 : glyph.length,
                        ),
                  style: TextStyle(
                    fontFamily: AppTheme.fontMono,
                    fontSize: AppType.caption,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppType.label,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    Text(
                      meta,
                      style: TextStyle(
                        fontSize: AppType.caption,
                        color: AppColors.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              AccountPill(label: role),
              const SizedBox(width: 4),
              Icon(
                forwardChevron(context),
                size: 16,
                color: AppColors.inkFaint,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // --- appearance (folded-in settings) --------------------------------------

  Widget _appearanceSection() {
    final config = context.watch<AppConfigBloc>().state;
    final locale = context.watch<LocaleCubit>().state;
    return AccountSection(
      icon: LucideIcons.sunMoon,
      title: context.t('account.appearance.title'),
      subtitle: context.t('account.appearance.subtitle'),
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: ServerCard(),
        ),
        Divider(height: 1, color: AppColors.hairline2),
        SettingRow(
          label: context.t('settings.language'),
          icon: LucideIcons.globe,
          stack: context.isCompact,
          trailing: GlassPopupMenu<String>(
            width: 220,
            onSelected: _setLanguage,
            items: [
              for (final entry in I18n.localeNames.entries)
                GlassMenuItem(
                  value: entry.key,
                  label: entry.value,
                  checked: entry.key == locale.languageCode,
                ),
            ],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.surfaceMuted,
                borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                border: Border.all(color: AppColors.hairline),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    I18n.localeNames[locale.languageCode] ??
                        locale.languageCode,
                    style: TextStyle(
                      fontSize: AppType.label,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    LucideIcons.chevronDown,
                    size: 16,
                    color: AppColors.inkSoft,
                  ),
                ],
              ),
            ),
          ),
        ),
        Divider(height: 1, color: AppColors.hairline2),
        // Light/dark and the tint together behind one row that opens the
        // Customize panel, as on iOS 27 (HIN-150). Reads its own cubits; the
        // section itself only watches the locale and the config.
        const TintCustomizeRow(),
        Divider(height: 1, color: AppColors.hairline2),
        SettingRow(
          label: context.t('legal.privacyPolicy'),
          icon: LucideIcons.shieldAlert,
          trailing: IconButton(
            tooltip: context.t('legal.privacyPolicy'),
            icon: const Icon(LucideIcons.externalLink, size: 18),
            onPressed: () => openPrivacyPolicy(context),
          ),
        ),
        Divider(height: 1, color: AppColors.hairline2),
        SettingRow(
          label: context.t('legal.termsOfService'),
          icon: LucideIcons.scrollText,
          trailing: IconButton(
            tooltip: context.t('legal.termsOfService'),
            icon: const Icon(LucideIcons.externalLink, size: 18),
            onPressed: () => openTermsOfService(context),
          ),
        ),
        // Operator-configured external privacy notice (optional supplement to
        // the app's own policy above).
        if (publishedLink(config.meta?.privacyPolicyUrl)
            case final privacy?) ...[
          Divider(height: 1, color: AppColors.hairline2),
          SettingRow(
            label: context.t('settings.privacyPolicyExternal'),
            icon: LucideIcons.externalLink,
            trailing: IconButton(
              tooltip: context.t('settings.privacyPolicyExternal'),
              icon: const Icon(LucideIcons.externalLink, size: 17),
              onPressed: () =>
                  launchUrl(privacy, mode: LaunchMode.externalApplication),
            ),
          ),
        ],
        Divider(height: 1, color: AppColors.hairline2),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            children: [
              _aboutRow(context.t('settings.appVersion'), config.appVersion),
              _aboutRow(
                context.t('settings.serverVersion'),
                config.meta?.serverVersion ?? '–',
              ),
              _aboutRow(
                context.t('settings.organization'),
                config.meta?.organizationName ?? '–',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _aboutRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(color: AppColors.inkSoft, fontSize: AppType.label),
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: AppType.label,
          ),
        ),
      ],
    ),
  );

  // --- admin (top-level nav, admins only) -----------------------------------

  // --- data & privacy -------------------------------------------------------

  Widget _dataSection() {
    return AccountSection(
      icon: LucideIcons.fileText,
      title: context.t('account.data.title'),
      subtitle: context.t('account.data.subtitle'),
      children: [
        SettingRow(
          label: context.t('account.data.request'),
          description: context.t('account.data.requestDesc'),
          stack: context.isCompact,
          trailing: AccountActionButton(
            label: context.t('account.data.requestButton'),
            icon: LucideIcons.download,
            onPressed: _dataReport,
          ),
        ),
      ],
    );
  }

  // --- danger zone ----------------------------------------------------------

  Widget _dangerSection() {
    return AccountSection(
      icon: LucideIcons.triangleAlert,
      title: context.t('account.danger.title'),
      subtitle: context.t('account.danger.subtitle'),
      danger: true,
      children: [
        SettingRow(
          label: context.t('account.danger.delete'),
          description: context.t('account.danger.deleteDesc'),
          stack: context.isCompact,
          trailing: AccountActionButton(
            label: context.t('account.danger.deleteButton'),
            icon: LucideIcons.trash2,
            danger: true,
            onPressed: _deleteAccount,
          ),
        ),
      ],
    );
  }

  Widget _emptyRow(String message) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Text(
      message,
      style: TextStyle(fontSize: AppType.label, color: AppColors.inkFaint),
    ),
  );

  // --- helpers --------------------------------------------------------------

  /// Locale-aware "Month Year" via the active Material localizations.
  String _monthYear(DateTime d) =>
      MaterialLocalizations.of(context).formatMonthYear(d);

  String _relative(DateTime d) {
    final diff = DateTime.now().difference(d);
    if (diff.inMinutes < 2) return context.t('account.time.now');
    if (diff.inHours < 1) {
      return context.t('account.time.minutesAgo', count: diff.inMinutes);
    }
    if (diff.inDays < 1) {
      return context.t('account.time.hoursAgo', count: diff.inHours);
    }
    if (diff.inDays < 7) {
      return context.t('account.time.daysAgo', count: diff.inDays);
    }
    return context.t('account.time.weeksAgo', count: (diff.inDays / 7).floor());
  }

  Color _parseHex(String hex) {
    final clean = hex.replaceAll('#', '');
    final value = int.tryParse(
      clean.length == 6 ? 'FF$clean' : clean,
      radix: 16,
    );
    return value == null ? AppColors.stTodo : Color(value);
  }
}

/// The row that opens the rest of the device list, and closes it again.
///
/// A row rather than a button floating beside the section header: it is the
/// continuation of the list it belongs to, and reads as the next item — which
/// is exactly what pressing it produces.
class _SessionsExpander extends StatelessWidget {
  const _SessionsExpander({
    required this.label,
    required this.busy,
    required this.expanded,
    required this.onPressed,
  });

  final String label;

  /// Whether the rest of the list is still on its way.
  final bool busy;

  /// Which way the chevron points: down to reveal, up to collapse.
  final bool expanded;

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: !busy,
    child: InkWell(
      onTap: busy ? null : onPressed,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (busy)
              const HiveLoader(size: 16, strokeWidth: 2)
            else
              Icon(
                expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                size: 16,
                color: AppColors.accentInk,
              ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: AppType.label,
                fontWeight: FontWeight.w600,
                color: AppColors.accentInk,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// How the account came about, in a few words for the header: the SSO
/// protocol, the provider whose first sign-in made it, or a local account.
String _originLabel(BuildContext context, Me me) {
  final protocol = me.origin.protocol;
  if (protocol != null) return protocol;
  final provider = me.createdWith;
  if (provider == 'apple' || provider == 'google') {
    return context.t(
      'account.origin.createdWith',
      variables: {'provider': context.t('account.security.social.$provider')},
    );
  }
  return context.t('account.origin.local');
}
