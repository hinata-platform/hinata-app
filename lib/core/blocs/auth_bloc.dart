import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../features/auth/social/social_nonce.dart' show serverOrigin;
import '../api/api_client.dart';
import '../models/core_models.dart';
import '../repositories/auth_repository.dart';
import '../storage/app_storage.dart';

sealed class AuthEvent extends Equatable {
  const AuthEvent();

  @override
  List<Object?> get props => [];
}

class AuthChecked extends AuthEvent {
  const AuthChecked();
}

class LoginSubmitted extends AuthEvent {
  const LoginSubmitted(this.identifier, this.password);

  final String identifier;
  final String password;

  @override
  List<Object?> get props => [identifier];
}

/// A 2FA code entered to complete a login challenge.
class TwoFactorSubmitted extends AuthEvent {
  const TwoFactorSubmitted(this.code);

  final String code;

  @override
  List<Object?> get props => [code];
}

/// Tokens arriving via the SSO deep link (hinata://auth-callback).
class SsoTokensReceived extends AuthEvent {
  const SsoTokensReceived(this.accessToken, this.refreshToken);

  final String accessToken;
  final String refreshToken;
}

/// A sign-in that needs the second factor before it counts: a sign-in with
/// Apple or Google, natively or through the browser (HP-25). The login screen
/// then asks for the code, as after a password.
class TwoFactorChallenged extends AuthEvent {
  const TwoFactorChallenged(this.mfaToken);

  final String mfaToken;

  @override
  List<Object?> get props => [mfaToken];
}

class LogoutRequested extends AuthEvent {
  const LogoutRequested();
}

/// A sign-in with Apple or Google met an account with the same address, and
/// the person chose to link it (HP-71): the next password sign-in carries
/// [link], and links its provider once it is complete.
class SocialLinkPledged extends AuthEvent {
  const SocialLinkPledged(this.link);

  final PendingSocialLink link;

  @override
  List<Object?> get props => [link];
}

/// The person no longer wants the pending link: the sign-in goes on without.
class SocialLinkDismissed extends AuthEvent {
  const SocialLinkDismissed();
}

/// The screen told the person what came of the link.
class SocialLinkReported extends AuthEvent {
  const SocialLinkReported();
}

enum AuthStatus {
  unknown,
  unauthenticated,
  authenticating,
  twoFactorRequired,
  authenticated,
}

class AuthState extends Equatable {
  const AuthState({
    this.status = AuthStatus.unknown,
    this.user,
    this.errorKey,
    this.mfaToken,
    this.pendingLink,
    this.linkResult,
  });

  final AuthStatus status;
  final AuthUser? user;
  final String? errorKey;

  /// Short-lived challenge token while [status] is [AuthStatus.twoFactorRequired].
  final String? mfaToken;

  /// The link the next password sign-in carries (HP-71), until it is done or
  /// dismissed.
  final PendingSocialLink? pendingLink;

  /// What came of the link the last sign-in carried, until the screen has
  /// said so.
  final SocialLinkResult? linkResult;

  AuthState copyWith({
    AuthStatus? status,
    AuthUser? user,
    String? errorKey,
    String? mfaToken,
  }) => AuthState(
    status: status ?? this.status,
    user: user ?? this.user,
    errorKey: errorKey,
    mfaToken: mfaToken ?? this.mfaToken,
    pendingLink: pendingLink,
    linkResult: linkResult,
  );

  @override
  List<Object?> get props => [
    status,
    user,
    errorKey,
    mfaToken,
    pendingLink,
    linkResult,
  ];
}

/// A provider to link with the next password sign-in, and the pledge the
/// server handed out for it (HP-71).
///
/// The pledge counts only with [verifier], kept on this device since the
/// sign-in with Apple or Google started, and only at [origin], the server
/// that handed it out.
class PendingSocialLink extends Equatable {
  const PendingSocialLink({
    required this.provider,
    required this.pledge,
    required this.verifier,
    required this.origin,
  });

  final String provider;
  final String pledge;
  final String verifier;
  final String origin;

  @override
  List<Object?> get props => [provider, pledge, verifier, origin];
}

class AuthBloc extends Bloc<AuthEvent, AuthState> {
  AuthBloc({
    required this.repository,
    required this.storage,
    this.beforeSignOut,
    this.signOutGrace = const Duration(seconds: 5),
  }) : super(const AuthState()) {
    on<AuthChecked>(_onChecked, transformer: restartable());
    on<LoginSubmitted>(_onLogin, transformer: droppable());
    on<TwoFactorSubmitted>(_onTwoFactor, transformer: droppable());
    on<SsoTokensReceived>(_onSsoTokens, transformer: droppable());
    on<TwoFactorChallenged>(
      (event, emit) => emit(
        AuthState(
          status: AuthStatus.twoFactorRequired,
          mfaToken: event.mfaToken,
        ),
      ),
    );
    on<LogoutRequested>(_onLogout);
    on<SocialLinkPledged>(
      (event, emit) => emit(
        AuthState(status: AuthStatus.unauthenticated, pendingLink: event.link),
      ),
    );
    on<SocialLinkDismissed>(
      (event, emit) => emit(
        AuthState(
          status: state.status,
          user: state.user,
          mfaToken: state.mfaToken,
          linkResult: state.linkResult,
        ),
      ),
    );
    on<SocialLinkReported>(
      (event, emit) => emit(
        AuthState(
          status: state.status,
          user: state.user,
          mfaToken: state.mfaToken,
          pendingLink: state.pendingLink,
        ),
      ),
    );
  }

  final AuthRepository repository;
  final AppStorage storage;

  /// Runs before the tokens are dropped, on a sign-out the person asked for:
  /// the device's push and Live Activity registrations go with them. A session
  /// the server ended has no tokens left to do it with; there the server moves
  /// the push registration to whoever signs in on the device next. Best effort
  /// and bounded; a sign-out never waits on it for long.
  final Future<void> Function()? beforeSignOut;

  /// How long a sign-out waits on [beforeSignOut] at most.
  final Duration signOutGrace;

  Future<void> _onChecked(AuthChecked event, Emitter<AuthState> emit) async {
    if (storage.accessToken == null) {
      // A link the person agreed to waits for their password; a check of the
      // session (the app settling its connection) does not drop it, unless
      // the app now talks to another server than the one it came from.
      emit(
        AuthState(
          status: AuthStatus.unauthenticated,
          pendingLink: _pendingLinkHere,
        ),
      );
      return;
    }
    // This handler MUST always reach an emit. It is the step every sign-in ends
    // on (SSO handoff included), and the states it runs from — `unknown` at
    // boot, `authenticating` after tokens arrive — both render as a spinner or
    // a fully disabled login form. An error that escapes here emits nothing at
    // all, and the app is left on that spinner permanently. So the failure is
    // caught in full, not just the ApiFailure the happy path expects: an
    // unexpected response shape (a cast that throws) hangs the app exactly the
    // same way a 401 would, and neither may end the turn without a state.
    AuthUser? user;
    var rejected = false;
    try {
      user = await repository.me();
    } on ApiFailure catch (failure) {
      // `ApiFailure` is what this client throws for *every* failed request, a
      // timeout and a rate limit included, so the status is what decides. See
      // [refusesTheToken] — by the time /me answers 401 the client has already
      // tried to refresh it, so this is the second half of one rule.
      rejected = refusesTheToken(failure.statusCode);
    } catch (_) {
      // Anything else (malformed body, transport oddity): don't destroy the
      // session over it, just fall back to signed-out so the UI is usable and
      // the user can retry.
    }
    if (rejected) await storage.clearTokens();
    if (emit.isDone) return;
    emit(
      user == null
          ? const AuthState(status: AuthStatus.unauthenticated)
          : AuthState(status: AuthStatus.authenticated, user: user),
    );
  }

  /// The pending link, while the current server is the one that offered it.
  PendingSocialLink? get _pendingLinkHere {
    final link = state.pendingLink;
    if (link == null) return null;
    try {
      return serverOrigin(storage.serverUrl ?? '') == link.origin ? link : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _onLogin(LoginSubmitted event, Emitter<AuthState> emit) async {
    final link = _pendingLinkHere;
    emit(AuthState(status: AuthStatus.authenticating, pendingLink: link));
    try {
      final result = await repository.login(
        event.identifier,
        event.password,
        linkPledge: link?.pledge,
        linkVerifier: link?.verifier,
      );
      if (result.mfaRequired) {
        // The pledge waits for the second step, which carries it again.
        emit(
          AuthState(
            status: AuthStatus.twoFactorRequired,
            mfaToken: result.mfaToken,
            pendingLink: link,
          ),
        );
        return;
      }
      await storage.setTokens(access: result.access!, refresh: result.refresh!);
      emit(
        AuthState(
          status: AuthStatus.authenticated,
          user: result.user,
          linkResult: _resultFor(link, result.link),
        ),
      );
    } on ApiFailure catch (failure) {
      // A wrong password spends nothing: the link waits for the next try.
      emit(_loginFailure(failure, link));
    }
  }

  /// [result] with the provider the person chose, which a refusal does not
  /// name; null without a pending link.
  static SocialLinkResult? _resultFor(
    PendingSocialLink? link,
    SocialLinkResult? result,
  ) {
    if (link == null) return null;
    return SocialLinkResult(
      provider: result?.provider ?? link.provider,
      refused: result == null ? 'expired' : result.refused,
    );
  }

  Future<void> _onTwoFactor(
    TwoFactorSubmitted event,
    Emitter<AuthState> emit,
  ) async {
    final token = state.mfaToken;
    if (token == null) return;
    final link = _pendingLinkHere;
    emit(state.copyWith(status: AuthStatus.authenticating));
    try {
      final result = await repository.verifyTwoFactor(
        token,
        event.code,
        linkPledge: link?.pledge,
        linkVerifier: link?.verifier,
      );
      await storage.setTokens(access: result.access, refresh: result.refresh);
      emit(
        AuthState(
          status: AuthStatus.authenticated,
          user: result.user,
          linkResult: _resultFor(link, result.link),
        ),
      );
    } on ApiFailure catch (failure) {
      // Stay on the challenge so the user can re-enter the code.
      emit(
        AuthState(
          status: AuthStatus.twoFactorRequired,
          mfaToken: token,
          pendingLink: link,
          errorKey: failure.statusCode == 401
              ? 'auth.invalidTwoFactorCode'
              : failure.message,
        ),
      );
    }
  }

  AuthState _loginFailure(ApiFailure failure, [PendingSocialLink? link]) =>
      AuthState(
        status: AuthStatus.unauthenticated,
        pendingLink: link,
        errorKey: failure.statusCode == 401
            ? 'auth.invalidCredentials'
            : failure.statusCode == 429
            ? 'auth.tooManyAttempts'
            : failure.message,
      );

  Future<void> _onSsoTokens(
    SsoTokensReceived event,
    Emitter<AuthState> emit,
  ) async {
    try {
      await storage.setTokens(
        access: event.accessToken,
        refresh: event.refreshToken,
      );
    } catch (_) {
      // The keychain refused the write. Rare, but it must not end the turn
      // without a state: this handler is the last step of an SSO sign-in, and
      // the callback screen sits on a spinner until the bloc answers.
      emit(const AuthState(status: AuthStatus.unauthenticated));
      return;
    }
    // Emit a transient "authenticating" BEFORE re-checking. _onChecked ends with
    // emit(AuthState(authenticated, user)); if that user equals a previous
    // attempt's, Equatable suppresses the emit, so auth.stream stays silent and
    // the router's refreshListenable never re-runs the redirect — the tokens are
    // stored yet the user is left on /login (only an app restart, which
    // re-evaluates the redirect fresh, then "fixes" it). This transient state
    // guarantees the following `authenticated` is always a distinct emit, so the
    // redirect always re-runs and navigates to the dashboard.
    emit(const AuthState(status: AuthStatus.authenticating));
    add(const AuthChecked());
  }

  Future<void> _onLogout(LogoutRequested event, Emitter<AuthState> emit) async {
    try {
      await beforeSignOut?.call().timeout(signOutGrace);
    } catch (_) {
      // Offline or slow: the server moves the registration to whoever signs
      // in on this device next.
    }
    await storage.clearTokens();
    // A sign-in or link started in the browser belongs to this session: the
    // next person on the device must not finish it.
    await storage.clearPendingSsoVerifier();
    emit(const AuthState(status: AuthStatus.unauthenticated));
  }
}
