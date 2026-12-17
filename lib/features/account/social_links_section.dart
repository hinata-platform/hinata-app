import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/blocs/app_config_bloc.dart';
import '../../core/i18n/i18n.dart';
import '../../core/models/social_models.dart';
import '../../core/platform/native_social_client.dart';
import '../../core/repositories/social_repository.dart';
import '../../core/responsive/responsive.dart';
import '../../core/storage/app_storage.dart';
import '../../core/theme/app_colors.dart';
import '../auth/social/social_link_return.dart';
import '../auth/social/social_models.dart';
import '../auth/sso_errors.dart';
import '../auth/sso_launch.dart';
import '../sprint/modals/glass_modal.dart'
    show GlassToastKind, showGlassConfirm, showGlassToast;
import 'account_widgets.dart';
import 'social_confirm_modal.dart';
import 'social_links_cubit.dart';

/// The domain Apple's private relay addresses end in.
const _appleRelayDomain = '@privaterelay.appleid.com';

/// Account → Security: Apple and Google linked to this account (HP-25, SPEC
/// 6.6). Rows inside the security card, after the password.
///
/// Shows nothing while the server offers neither and nothing is linked, on a
/// server without social sign-in, and for an SSO account, whose sign-in the
/// directory owns (the card says so already).
class SocialLinksSection extends StatelessWidget {
  const SocialLinksSection({
    super.key,
    required this.accountId,
    required this.email,
    required this.twoFactorOn,
    required this.onPasswordReset,
  });

  /// The signed-in account: a link started in the browser carries it, and
  /// only this account completes it.
  final String accountId;
  final String email;
  final bool twoFactorOn;

  /// Sends the mail that sets a password, for an account that has nothing
  /// else to confirm a link with.
  final VoidCallback onPasswordReset;

  @override
  Widget build(BuildContext context) {
    final storage = context.read<AppStorage>();
    final official = context.select<AppConfigBloc, bool>(
      (bloc) => bloc.state.officialBuild,
    );
    return BlocProvider(
      create: (context) => SocialLinksCubit(
        repository: context.read<SocialRepository>(),
        client: context.read<NativeSocialClient>(),
        serverUrl: () => storage.serverUrl ?? '',
        routeOf: socialRouter(officialBuild: official),
        launchBrowser: (provider) =>
            launchSocial(storage, provider, link: true, account: accountId),
      )..load(),
      child: SocialLinksView(
        accountId: accountId,
        email: email,
        twoFactorOn: twoFactorOn,
        onPasswordReset: onPasswordReset,
      ),
    );
  }
}

/// The rows, given a [SocialLinksCubit] above.
class SocialLinksView extends StatefulWidget {
  const SocialLinksView({
    super.key,
    required this.accountId,
    required this.email,
    required this.twoFactorOn,
    required this.onPasswordReset,
  });

  final String accountId;
  final String email;
  final bool twoFactorOn;
  final VoidCallback onPasswordReset;

  @override
  State<SocialLinksView> createState() => _SocialLinksViewState();
}

class _SocialLinksViewState extends State<SocialLinksView> {
  SocialLinksCubit get _cubit => context.read<SocialLinksCubit>();

  @override
  void initState() {
    super.initState();
    socialLinkReturns.addListener(_onReturn);
    // The way back from the browser is usually set before this screen opens.
    WidgetsBinding.instance.addPostFrameCallback((_) => _onReturn());
  }

  @override
  void dispose() {
    socialLinkReturns.removeListener(_onReturn);
    super.dispose();
  }

  String _name(String provider) =>
      context.t('account.security.social.$provider');

  /// A link begun in the browser came back: confirm it here, then complete.
  Future<void> _onReturn() async {
    var back = socialLinkReturns.value;
    if (back == null || !mounted) return;
    socialLinkReturns.value = null;
    if (back.account != widget.accountId) {
      // Started by another account on this device: not this person's to
      // finish, nor to hear about.
      if (back.account != null) return;
      // Started before the app knew whose it was: it cannot be finished, but
      // whoever just agreed in the browser hears that it did not go through.
      back = SocialLinkReturn(error: back.error ?? 'auth.ssoExchangeFailed');
    }
    if (back.error != null || back.code == null) {
      if (isSilentSsoReason(back.error)) return;
      showGlassToast(
        context,
        context.t(ssoErrorKey(back.error ?? 'socialFailed')),
        kind: GlassToastKind.error,
      );
      return;
    }
    final cubit = _cubit;
    if (cubit.state.status == SocialLinksStatus.loading) {
      await cubit.stream.firstWhere(
        (s) => s.status != SocialLinksStatus.loading,
        orElse: () => cubit.state,
      );
      if (!mounted || cubit.isClosed) return;
    }
    final confirmation = await _askConfirmation(null);
    if (confirmation == null || !mounted) return;
    unawaited(cubit.completeLink(back, confirmation));
  }

  /// The confirmation for a link, or null when there is none to give or the
  /// person cancelled. [provider] names it in the dialog; null for a browser
  /// link, whose provider shows only in the answer.
  Future<SocialConfirmation?> _askConfirmation(String? provider) async {
    final method = _cubit.confirmationMethod(twoFactorOn: widget.twoFactorOn);
    if (method == null) {
      _cannotConfirm();
      return null;
    }
    return showSocialConfirm(
      context,
      method: method,
      provider: provider ?? 'any',
    );
  }

  void _cannotConfirm() => showGlassToast(
    context,
    context.t('account.security.social.noConfirmation'),
    kind: GlassToastKind.warning,
    actionLabel: context.t('account.security.social.setPassword'),
    onAction: widget.onPasswordReset,
  );

  Future<void> _link(String provider) async {
    final cubit = _cubit;
    if (cubit.routeOf(provider) == SocialRoute.browser) {
      // The password cannot travel through the browser: it is asked for
      // once the way back arrives.
      if (cubit.confirmationMethod(twoFactorOn: widget.twoFactorOn) == null) {
        _cannotConfirm();
        return;
      }
      unawaited(cubit.startBrowserLink(provider));
      return;
    }
    final confirmation = await _askConfirmation(provider);
    if (confirmation == null || !mounted) return;
    unawaited(cubit.linkNative(provider, confirmation));
  }

  Future<void> _unlink(String provider) async {
    final cubit = _cubit;
    final name = _name(provider);
    final ok = await showGlassConfirm(
      context,
      icon: LucideIcons.unlink,
      title: context.t(
        'account.security.social.unlinkTitle',
        variables: {'provider': name},
      ),
      message: context.t(
        'account.security.social.unlinkBody',
        variables: {'provider': name},
      ),
      confirmLabel: context.t('account.security.social.unlink'),
      confirmIcon: LucideIcons.unlink,
      destructive: true,
    );
    if (ok == true) unawaited(cubit.unlink(provider));
  }

  void _report(BuildContext context, SocialLinksState state) {
    final outcome = state.outcome;
    if (outcome == null) return;
    _cubit.consumed();
    switch (outcome) {
      case SocialLinked(:final provider):
        showGlassToast(
          context,
          provider.isEmpty
              ? context.t('account.security.social.linkedToastAny')
              : context.t(
                  'account.security.social.linkedToast',
                  variables: {'provider': _name(provider)},
                ),
          kind: GlassToastKind.success,
        );
      case SocialUnlinked(:final provider):
        showGlassToast(
          context,
          context.t(
            'account.security.social.unlinkedToast',
            variables: {'provider': _name(provider)},
          ),
          kind: GlassToastKind.success,
        );
      case SocialLinkFailed(:final message, :final offerPasswordReset):
        showGlassToast(
          context,
          context.t(message),
          kind: GlassToastKind.error,
          actionLabel: offerPasswordReset
              ? context.t('account.security.social.setPassword')
              : null,
          onAction: offerPasswordReset ? widget.onPasswordReset : null,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<SocialLinksCubit, SocialLinksState>(
      listenWhen: (a, b) => b.outcome != null && a.outcome != b.outcome,
      listener: _report,
      builder: (context, state) {
        if (state.status != SocialLinksStatus.ready) {
          return const SizedBox.shrink();
        }
        final visible = _cubit.visibleProviders;
        final providers = [
          for (final p in socialProviderOrder)
            if (visible.contains(p) || state.links.isLinked(p)) p,
        ];
        if (providers.isEmpty) return const SizedBox.shrink();
        final relay = widget.email.toLowerCase().endsWith(_appleRelayDomain);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final provider in providers) ...[
              Divider(height: 1, color: AppColors.hairline2),
              _ProviderRow(
                name: _name(provider),
                link: state.links.linkOf(provider),
                // A provider no longer offered can be let go of, not linked.
                canLink: visible.contains(provider),
                busy: state.busy != null,
                onLink: () => unawaited(_link(provider)),
                onUnlink: () => unawaited(_unlink(provider)),
              ),
            ],
            // Nothing to confirm a link with: said where it stays, with the
            // way out, not only in a toast that goes away.
            if (providers.any(
                  (p) => visible.contains(p) && !state.links.isLinked(p),
                ) &&
                _cubit.confirmationMethod(twoFactorOn: widget.twoFactorOn) ==
                    null) ...[
              const SizedBox(height: 4),
              AccountNote(
                text: context.t('account.security.social.noConfirmation'),
                icon: LucideIcons.keyRound,
                tone: AccountNoteTone.info,
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: widget.onPasswordReset,
                  style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
                  child: Text(context.t('account.security.social.setPassword')),
                ),
              ),
            ],
            if (relay) ...[
              const SizedBox(height: 4),
              AccountNote(
                text: context.t('account.security.social.relayEmail'),
                icon: LucideIcons.mailQuestion,
                tone: AccountNoteTone.info,
              ),
              const SizedBox(height: 4),
            ],
          ],
        );
      },
    );
  }
}

class _ProviderRow extends StatelessWidget {
  const _ProviderRow({
    required this.name,
    required this.link,
    required this.canLink,
    required this.busy,
    required this.onLink,
    required this.onUnlink,
  });

  final String name;
  final SocialLink? link;
  final bool canLink;
  final bool busy;
  final VoidCallback onLink;
  final VoidCallback onUnlink;

  @override
  Widget build(BuildContext context) {
    final link = this.link;
    final since = link?.linkedAt;
    return SettingRow(
      label: name,
      description: link == null
          ? context.t('account.security.social.notLinked')
          : since == null
          ? context.t('account.security.social.linked')
          : context.t(
              'account.security.social.linkedSince',
              variables: {
                'date': MaterialLocalizations.of(
                  context,
                ).formatMediumDate(since.toLocal()),
              },
            ),
      stack: context.isCompact,
      trailing: link != null
          ? AccountActionButton(
              label: context.t('account.security.social.unlink'),
              danger: true,
              onPressed: busy ? null : onUnlink,
            )
          : canLink
          ? AccountActionButton(
              label: context.t('account.security.social.link'),
              icon: LucideIcons.link,
              onPressed: busy ? null : onLink,
            )
          : null,
    );
  }
}
