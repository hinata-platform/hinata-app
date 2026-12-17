import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/api/api_client.dart';
import '../../core/models/social_models.dart';
import '../../core/platform/native_social_client.dart';
import '../../core/repositories/social_repository.dart';
import '../auth/social/social_link_return.dart';
import '../auth/social/social_models.dart';
import '../auth/social/social_nonce.dart';

enum SocialLinksStatus { loading, ready, failure }

/// How a link or an unlink ended, for the section to report once.
sealed class SocialLinkOutcome extends Equatable {
  const SocialLinkOutcome();

  @override
  List<Object?> get props => [];
}

/// [provider] is linked now.
class SocialLinked extends SocialLinkOutcome {
  const SocialLinked(this.provider);

  final String provider;

  @override
  List<Object?> get props => [provider];
}

/// [provider] is no longer linked.
class SocialUnlinked extends SocialLinkOutcome {
  const SocialUnlinked(this.provider);

  final String provider;

  @override
  List<Object?> get props => [provider];
}

/// Refused or failed. [message] is the server's localized sentence or an i18n
/// key of the app's own; both go through `context.t`. [offerPasswordReset]
/// when nothing can confirm a link yet and a password would.
class SocialLinkFailed extends SocialLinkOutcome {
  const SocialLinkFailed(this.message, {this.offerPasswordReset = false});

  final String message;
  final bool offerPasswordReset;

  @override
  List<Object?> get props => [message, offerPasswordReset];
}

class SocialLinksState extends Equatable {
  const SocialLinksState({
    this.status = SocialLinksStatus.loading,
    this.links = const SocialLinks(),
    this.busy,
    this.outcome,
    this.confirmWith,
  });

  final SocialLinksStatus status;
  final SocialLinks links;

  /// The provider being linked or unlinked, or null.
  final String? busy;

  final SocialLinkOutcome? outcome;

  /// What the server last said it wants as confirmation, ahead of what the
  /// account's own state suggests.
  final SocialConfirmMethod? confirmWith;

  SocialLinksState copyWith({
    SocialLinksStatus? status,
    SocialLinks? links,
    String? Function()? busy,
    SocialLinkOutcome? Function()? outcome,
    SocialConfirmMethod? Function()? confirmWith,
  }) => SocialLinksState(
    status: status ?? this.status,
    links: links ?? this.links,
    busy: busy == null ? this.busy : busy(),
    outcome: outcome == null ? this.outcome : outcome(),
    confirmWith: confirmWith == null ? this.confirmWith : confirmWith(),
  );

  @override
  List<Object?> get props => [status, links, busy, outcome, confirmWith];
}

/// Linking Apple and Google to the signed-in account and letting go of them
/// (HP-25, SPEC 6.6).
///
/// A link needs a fresh confirmation, sent together with the provider's proof:
/// the server spends that proof on the first attempt, so asking for the
/// password only after a refusal would mean a second sheet. The section asks
/// first, through [confirmationMethod]; the browser path asks once it is back.
class SocialLinksCubit extends Cubit<SocialLinksState> {
  SocialLinksCubit({
    required SocialRepository repository,
    required NativeSocialClient client,
    required String Function() serverUrl,
    required SocialRoute Function(String provider) routeOf,
    required Future<bool> Function(String provider) launchBrowser,
  }) : _repository = repository,
       _client = client,
       _serverUrl = serverUrl,
       _routeOf = routeOf,
       _launchBrowser = launchBrowser,
       super(const SocialLinksState());

  final SocialRepository _repository;
  final NativeSocialClient _client;
  final String Function() _serverUrl;
  final SocialRoute Function(String provider) _routeOf;
  final Future<bool> Function(String provider) _launchBrowser;

  /// The screen can close while a sheet or request is still out; its answer
  /// then has nobody to tell.
  @override
  void emit(SocialLinksState state) {
    if (!isClosed) super.emit(state);
  }

  SocialRoute routeOf(String provider) => _routeOf(provider);

  /// The providers this account could link here: what the server offers, as
  /// this build can reach them, and Google only beside Apple.
  List<String> get visibleProviders =>
      visibleSocialProviders(state.links.offered, _routeOf);

  Future<void> load() async {
    try {
      final links = await _repository.links();
      emit(state.copyWith(status: SocialLinksStatus.ready, links: links));
    } catch (_) {
      // An older server without the endpoint, or no connection: the section
      // stays out of the way rather than showing an error in Security.
      emit(state.copyWith(status: SocialLinksStatus.failure));
    }
  }

  /// What a link has to be confirmed with: the password while the account has
  /// one, otherwise a code from the authenticator when [twoFactorOn]. Null
  /// when neither can confirm it.
  SocialConfirmMethod? confirmationMethod({required bool twoFactorOn}) {
    if (state.confirmWith case final wanted?) return wanted;
    if (state.links.passwordSet) return SocialConfirmMethod.password;
    return twoFactorOn ? SocialConfirmMethod.totp : null;
  }

  /// Links [provider] through the platform's own sheet, confirmed with
  /// [confirmation].
  Future<void> linkNative(
    String provider,
    SocialConfirmation confirmation,
  ) async {
    if (state.busy != null) return;
    emit(state.copyWith(busy: () => provider, outcome: () => null));
    try {
      final nonce = await _repository.nonce(provider);
      final bound = boundSocialNonce(nonce, _serverUrl());
      final sheet = provider == 'apple'
          ? await _client.apple(bound)
          : await _client.google(bound);
      final links = await _repository.linkNative(
        provider,
        NativeCredential(
          idToken: sheet.idToken,
          nonce: nonce,
          authorizationCode: sheet.authorizationCode,
          name: sheet.name,
        ),
        confirmation,
      );
      _linked(provider, links);
    } on SocialCancelled {
      emit(state.copyWith(busy: () => null));
    } on SocialSheetFailed {
      _failed(const SocialLinkFailed('auth.social.errors.sheetFailed'));
    } on ApiFailure catch (failure) {
      _refused(failure);
    } on FormatException {
      _failed(const SocialLinkFailed('auth.social.errors.socialUnavailable'));
    } catch (_) {
      _failed(const SocialLinkFailed('auth.social.errors.socialFailed'));
    }
  }

  /// Starts a link with [provider] in the browser; its way back arrives as a
  /// [SocialLinkReturn] for [completeLink].
  Future<void> startBrowserLink(String provider) async {
    if (state.busy != null) return;
    emit(state.copyWith(busy: () => provider, outcome: () => null));
    var opened = false;
    try {
      opened = await _launchBrowser(provider);
    } catch (_) {
      opened = false;
    }
    if (opened) {
      emit(state.copyWith(busy: () => null));
    } else {
      _failed(const SocialLinkFailed('auth.social.errors.browserFailed'));
    }
  }

  /// Completes a link the browser came back with, confirmed with
  /// [confirmation].
  Future<void> completeLink(
    SocialLinkReturn back,
    SocialConfirmation confirmation,
  ) async {
    final code = back.code;
    final verifier = back.verifier;
    if (code == null || verifier == null) return;
    if (state.busy != null) {
      // Confirmed while something else ran: say so rather than drop it.
      emit(
        state.copyWith(
          outcome: () =>
              const SocialLinkFailed('auth.social.errors.socialFailed'),
        ),
      );
      return;
    }
    emit(state.copyWith(busy: () => 'browser', outcome: () => null));
    try {
      final links = await _repository.completeLink(
        code,
        verifier,
        confirmation,
      );
      final added = links.links
          .map((l) => l.provider)
          .where((p) => !state.links.isLinked(p));
      _linked(added.isEmpty ? '' : added.first, links);
    } on ApiFailure catch (failure) {
      _refused(failure);
    } catch (_) {
      _failed(const SocialLinkFailed('auth.social.errors.socialFailed'));
    }
  }

  /// Lets go of [provider].
  Future<void> unlink(String provider) async {
    if (state.busy != null) return;
    emit(state.copyWith(busy: () => provider, outcome: () => null));
    try {
      final links = await _repository.unlink(provider);
      emit(
        state.copyWith(
          links: links,
          busy: () => null,
          outcome: () => SocialUnlinked(provider),
        ),
      );
    } on ApiFailure catch (failure) {
      _failed(SocialLinkFailed(failure.message));
    } catch (_) {
      _failed(const SocialLinkFailed('auth.social.errors.socialFailed'));
    }
  }

  /// The section reported the outcome.
  void consumed() {
    if (state.outcome != null) emit(state.copyWith(outcome: () => null));
  }

  void _linked(String provider, SocialLinks links) => emit(
    state.copyWith(
      status: SocialLinksStatus.ready,
      links: links,
      busy: () => null,
      outcome: () => SocialLinked(provider),
      confirmWith: () => null,
    ),
  );

  void _refused(ApiFailure failure) {
    final refusal = SocialRefusal.of(failure);
    if (refusal.needsConfirmation && refusal.methods.isNotEmpty) {
      emit(state.copyWith(confirmWith: () => refusal.methods.first));
    }
    _failed(
      SocialLinkFailed(
        failure.message,
        offerPasswordReset: refusal.confirmationUnavailable,
      ),
    );
  }

  void _failed(SocialLinkFailed outcome) =>
      emit(state.copyWith(busy: () => null, outcome: () => outcome));
}
