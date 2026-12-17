import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/api/api_client.dart';
import '../../../core/blocs/auth_bloc.dart' show PendingSocialLink;
import '../../../core/models/social_models.dart';
import '../../../core/platform/native_social_client.dart';
import '../../../core/repositories/social_repository.dart';
import '../sso_launch.dart' show newSsoVerifier, ssoChallengeOf;
import 'social_models.dart';
import 'social_nonce.dart';

/// How a sign-in with Apple or Google ended, for the screen to act on once.
sealed class SocialOutcome extends Equatable {
  const SocialOutcome();

  @override
  List<Object?> get props => [];
}

/// Signed in: the pair goes to the auth bloc.
class SocialSignedIn extends SocialOutcome {
  const SocialSignedIn({required this.access, required this.refresh});

  final String access;
  final String refresh;

  @override
  List<Object?> get props => [access, refresh];
}

/// The account has two-factor: the login screen asks for the code.
class SocialTwoFactor extends SocialOutcome {
  const SocialTwoFactor(this.mfaToken);

  final String mfaToken;

  @override
  List<Object?> get props => [mfaToken];
}

/// The address belongs to an account this sign-in is not linked to (HP-71):
/// the person may sign in to it with its password and carry [link] along,
/// which links its provider once that sign-in is complete.
class SocialLinkOffer extends SocialOutcome {
  const SocialLinkOffer(this.link);

  final PendingSocialLink link;

  @override
  List<Object?> get props => [link];
}

/// Refused or failed. [message] is the server's localized sentence or an
/// i18n key of the app's own; both go through `context.t`.
class SocialFailed extends SocialOutcome {
  const SocialFailed(this.message);

  final String message;

  @override
  List<Object?> get props => [message];
}

class SocialSignInState extends Equatable {
  const SocialSignInState({this.busy, this.outcome});

  /// The provider whose sign-in is under way, or null.
  final String? busy;

  /// What the last sign-in ended in, for the screen to act on.
  final SocialOutcome? outcome;

  @override
  List<Object?> get props => [busy, outcome];
}

/// One sign-in with Apple or Google (HP-25): natively through the platform's
/// sheet, or handed to the browser, whose way back the callback screen takes.
///
/// The sheet is given the server's nonce bound to the server's origin, worked
/// out from the address this app talks to; the server gets the raw nonce.
class SocialSignInCubit extends Cubit<SocialSignInState> {
  SocialSignInCubit({
    required SocialRepository repository,
    required NativeSocialClient client,
    required String Function() serverUrl,
    required SocialRoute Function(String provider) routeOf,
    required Future<bool> Function(String provider, {String? invite})
    launchBrowser,
  }) : _repository = repository,
       _client = client,
       _serverUrl = serverUrl,
       _routeOf = routeOf,
       _launchBrowser = launchBrowser,
       super(const SocialSignInState());

  final SocialRepository _repository;
  final NativeSocialClient _client;
  final String Function() _serverUrl;
  final SocialRoute Function(String provider) _routeOf;
  final Future<bool> Function(String provider, {String? invite}) _launchBrowser;

  /// The screen can close while a sheet or request is still out; its answer
  /// then has nobody to tell.
  @override
  void emit(SocialSignInState state) {
    if (!isClosed) super.emit(state);
  }

  /// Starts a sign-in with [provider], completing the invitation [invite]
  /// when given. Ignored while another one runs.
  Future<void> start(String provider, {String? invite}) async {
    if (state.busy != null) return;
    final route = _routeOf(provider);
    if (route == SocialRoute.hidden) return;
    emit(SocialSignInState(busy: provider));
    if (route == SocialRoute.browser) {
      try {
        final opened = await _launchBrowser(provider, invite: invite);
        emit(
          SocialSignInState(
            outcome: opened
                ? null
                : const SocialFailed('auth.social.errors.browserFailed'),
          ),
        );
      } catch (_) {
        emit(
          const SocialSignInState(
            outcome: SocialFailed('auth.social.errors.browserFailed'),
          ),
        );
      }
      return;
    }
    // Kept here only: a link the server offers for an existing account is
    // bound to its challenge, so the offer counts on this device alone.
    final linkVerifier = newSsoVerifier();
    try {
      final nonce = await _repository.nonce(provider);
      final bound = boundSocialNonce(nonce, _serverUrl());
      final sheet = provider == 'apple'
          ? await _client.apple(bound)
          : await _client.google(bound);
      final result = await _repository.signInNative(
        provider,
        NativeCredential(
          idToken: sheet.idToken,
          nonce: nonce,
          authorizationCode: sheet.authorizationCode,
          name: sheet.name,
        ),
        invite: invite,
        linkChallenge: ssoChallengeOf(linkVerifier),
      );
      emit(
        SocialSignInState(
          outcome: result.mfaRequired
              ? SocialTwoFactor(result.mfaToken!)
              : SocialSignedIn(
                  access: result.access!,
                  refresh: result.refresh!,
                ),
        ),
      );
    } on SocialCancelled {
      emit(const SocialSignInState());
    } on SocialSheetFailed {
      emit(
        const SocialSignInState(
          outcome: SocialFailed('auth.social.errors.sheetFailed'),
        ),
      );
    } on ApiFailure catch (failure) {
      final pledge = failure.details['linkPledge'];
      emit(
        SocialSignInState(
          outcome: pledge != null && pledge.isNotEmpty
              ? SocialLinkOffer(
                  PendingSocialLink(
                    provider: provider,
                    pledge: pledge,
                    verifier: linkVerifier,
                    origin: serverOrigin(_serverUrl()),
                  ),
                )
              : SocialFailed(failure.message),
        ),
      );
    } on FormatException {
      // The server address has no origin a nonce could be bound to.
      emit(
        const SocialSignInState(
          outcome: SocialFailed('auth.social.errors.socialUnavailable'),
        ),
      );
    } catch (_) {
      // Anything else (a plugin, an answer that does not parse): the buttons
      // must not stay locked.
      emit(
        const SocialSignInState(
          outcome: SocialFailed('auth.social.errors.socialFailed'),
        ),
      );
    }
  }

  /// The screen acted on the outcome.
  void consumed() {
    if (state.outcome != null) emit(SocialSignInState(busy: state.busy));
  }
}
