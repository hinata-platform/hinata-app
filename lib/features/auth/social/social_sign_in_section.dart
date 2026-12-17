import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/blocs/app_config_bloc.dart';
import '../../../core/blocs/auth_bloc.dart';
import '../../../core/i18n/i18n.dart';
import '../../../core/platform/native_social_client.dart';
import '../../../core/repositories/social_repository.dart';
import '../../../core/storage/app_storage.dart';
import '../../sprint/modals/glass_modal.dart' show showGlassErrorToast;
import '../sso_launch.dart';
import 'social_buttons.dart';
import 'social_link_offer.dart';
import 'social_models.dart';
import 'social_sign_in_cubit.dart';

/// The providers the sign-in screens show (HP-25): what the server offers,
/// as this build reaches them, Apple first and Google only beside it.
List<String> visibleSocialProvidersOf(BuildContext context) {
  final offered = context.select<AppConfigBloc, List<String>>(
    (bloc) => bloc.state.meta?.socialProviders ?? const [],
  );
  final official = context.select<AppConfigBloc, bool>(
    (bloc) => bloc.state.officialBuild,
  );
  return visibleSocialProviders(offered, socialRouter(officialBuild: official));
}

/// Sign in with Apple and Google on the sign-in, registration and invitation
/// screens (HP-25). Nothing while the server offers neither.
///
/// A sign-in that went through hands its tokens to the [AuthBloc], one with a
/// second factor its challenge, which the sign-in screen answers.
class SocialSignInSection extends StatelessWidget {
  const SocialSignInSection({
    super.key,
    required this.title,
    this.invite,
    this.enabled = true,
  });

  final SocialButtonTitle title;

  /// The invitation the new account completes, on the invitation screen.
  final String? invite;

  /// False while another sign-in on the same screen is under way.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final providers = visibleSocialProvidersOf(context);
    if (providers.isEmpty) return const SizedBox.shrink();
    final official = context.select<AppConfigBloc, bool>(
      (bloc) => bloc.state.officialBuild,
    );
    final storage = context.read<AppStorage>();
    return BlocProvider(
      create: (context) => SocialSignInCubit(
        repository: context.read<SocialRepository>(),
        client: context.read<NativeSocialClient>(),
        serverUrl: () => storage.serverUrl ?? '',
        routeOf: socialRouter(officialBuild: official),
        launchBrowser: (provider, {invite}) =>
            launchSocial(storage, provider, invite: invite),
      ),
      child: SocialSignInButtons(
        providers: providers,
        title: title,
        invite: invite,
        enabled: enabled,
      ),
    );
  }
}

/// The buttons, given a [SocialSignInCubit] above.
class SocialSignInButtons extends StatelessWidget {
  const SocialSignInButtons({
    super.key,
    required this.providers,
    required this.title,
    this.invite,
    this.enabled = true,
  });

  final List<String> providers;
  final SocialButtonTitle title;
  final String? invite;
  final bool enabled;

  void _report(BuildContext context, SocialSignInState state) {
    final outcome = state.outcome;
    if (outcome == null) return;
    context.read<SocialSignInCubit>().consumed();
    // Registration and the invitation stay put once signed in, and only the
    // sign-in screen asks for a second factor: both go on from here, as the
    // password path of the invitation and the browser's way back do.
    final router = GoRouter.maybeOf(context);
    switch (outcome) {
      case SocialSignedIn(:final access, :final refresh):
        context.read<AuthBloc>().add(SsoTokensReceived(access, refresh));
        router?.go('/dashboard');
      case SocialTwoFactor(:final mfaToken):
        context.read<AuthBloc>().add(TwoFactorChallenged(mfaToken));
        router?.go('/login');
      case SocialLinkOffer(:final link):
        unawaited(offerSocialLink(context, link));
      case SocialFailed(:final message):
        showGlassErrorToast(context, context.t(message));
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<SocialSignInCubit, SocialSignInState>(
      listenWhen: (a, b) => b.outcome != null && a.outcome != b.outcome,
      listener: _report,
      builder: (context, state) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, provider) in providers.indexed) ...[
            if (i > 0) const SizedBox(height: 10),
            SocialSignInButton(
              provider: provider,
              title: title,
              busy: state.busy == provider,
              onPressed: !enabled || state.busy != null
                  ? null
                  : () => context.read<SocialSignInCubit>().start(
                      provider,
                      invite: invite,
                    ),
            ),
          ],
        ],
      ),
    );
  }
}
