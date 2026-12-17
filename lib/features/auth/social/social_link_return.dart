import 'package:flutter/foundation.dart';

/// The way back from linking Apple or Google in the browser (HP-25): the code
/// to complete the link with and the verifier of its challenge, or why it did
/// not happen.
@immutable
class SocialLinkReturn {
  const SocialLinkReturn({
    this.code,
    this.verifier,
    this.account,
    this.error,
    this.email,
  });

  final String? code;
  final String? verifier;

  /// The id of the account the link was started from. Only that account
  /// completes it: on a shared device somebody else may be signed in by the
  /// time the browser comes back.
  final String? account;

  /// The reason from the way back (`cancelled`, `socialFailed`, …), or an app
  /// reason such as `auth.social.wrongServer`.
  final String? error;

  /// For a sign-in that confirms an address change (HP-77): the new address,
  /// to send once it is back.
  final String? email;
}

/// Hands a [SocialLinkReturn] from the callback screen to the account's
/// security section, which completes the link with a fresh confirmation and
/// then clears it. Held in memory only: a link that a restart interrupts is
/// started again.
final socialLinkReturns = ValueNotifier<SocialLinkReturn?>(null);

/// Hands the way back from signing in again to confirm an address change
/// (HP-77) to the account screen, which sends the change with it and then
/// clears it. Held in memory only, like [socialLinkReturns].
final emailConfirmReturns = ValueNotifier<SocialLinkReturn?>(null);
