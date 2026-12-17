/// Linking Apple or Google from the sign-in (HP-71): the question when a
/// sign-in met an account with the same address, and what the person hears
/// once their password sign-in is done.
library;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/blocs/auth_bloc.dart';
import '../../../core/i18n/i18n.dart';
import '../../../core/models/core_models.dart' show SocialLinkResult;
import '../../sprint/modals/glass_modal.dart'
    show GlassToastKind, showGlassConfirm, showGlassToast;

/// The name people know [provider] by: a brand, the same in every language.
String socialProviderName(String provider) => switch (provider) {
  'apple' => 'Apple',
  'google' => 'Google',
  _ => provider,
};

/// The reasons a pledge can come back unredeemed, each with a sentence under
/// `auth.social.link.refused`. Anything else reads as [expiredLinkReason].
const socialLinkRefusals = {
  'expired',
  'notOffered',
  'linkedElsewhere',
  'alreadyLinked',
  'linkNotAllowed',
};

/// The reason an unknown refusal is shown as.
const expiredLinkReason = 'expired';

/// The reasons the browser's way back may name for offering no link, each
/// with a sentence under `auth.social.link.blocked`.
const socialLinkBlockers = {'linkNotAllowed', 'confirmationUnavailable'};

/// Asks whether to sign in with the password to link [link]'s provider, and
/// if so carries [link] into the sign-in screen's next password sign-in.
/// Returns whether the person chose to.
Future<bool> offerSocialLink(
  BuildContext context,
  PendingSocialLink link,
) async {
  final name = socialProviderName(link.provider);
  final auth = context.read<AuthBloc>();
  final router = GoRouter.maybeOf(context);
  final chosen = await showGlassConfirm(
    context,
    icon: LucideIcons.link,
    title: context.t('auth.social.link.title', variables: {'provider': name}),
    message: context.t(
      'auth.social.link.message',
      variables: {'provider': name},
    ),
    confirmLabel: context.t('auth.social.link.confirm'),
    confirmIcon: LucideIcons.logIn,
  );
  if (chosen != true) return false;
  auth.add(SocialLinkPledged(link));
  router?.go('/login');
  return true;
}

/// Tells the person what came of the link their sign-in carried.
void reportSocialLink(BuildContext context, SocialLinkResult result) {
  final name = socialProviderName(result.provider ?? '');
  if (result.linked) {
    showGlassToast(
      context,
      context.t('auth.social.link.done', variables: {'provider': name}),
      kind: GlassToastKind.success,
    );
    return;
  }
  final reason = socialLinkRefusals.contains(result.refused)
      ? result.refused!
      : expiredLinkReason;
  showGlassToast(
    context,
    context.t(
      'auth.social.link.refused.$reason',
      variables: {'provider': name},
    ),
    kind: GlassToastKind.error,
  );
}

/// The sentence for a browser way back that offered no link, or null when
/// [blocker] is not one the app knows.
String? socialLinkBlockedMessage(
  BuildContext context,
  String? blocker,
  String? provider,
) {
  if (!socialLinkBlockers.contains(blocker)) return null;
  return context.t(
    'auth.social.link.blocked.$blocker',
    variables: {'provider': socialProviderName(provider ?? '')},
  );
}
