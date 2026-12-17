import '../../core/models/social_models.dart';
import '../../core/platform/native_social_client.dart';
import '../../core/repositories/social_repository.dart';
import '../../core/storage/app_storage.dart';
import '../auth/social/social_models.dart';
import '../auth/social/social_nonce.dart';
import '../auth/sso_launch.dart';

/// Signing in again with Apple or Google to confirm an address change, for an
/// account with neither a password nor an earlier authenticator (HP-77).
///
/// Through the platform's own sheet the proof comes straight back. In the
/// browser the app may be left; the way back arrives on
/// `emailConfirmReturns` with the address to send.
class SocialReconfirm {
  SocialReconfirm({
    required SocialRepository repository,
    required NativeSocialClient client,
    required AppStorage storage,
    required SocialRoute Function(String provider) routeOf,
    required String accountId,
  }) : _repository = repository,
       _client = client,
       _storage = storage,
       _routeOf = routeOf,
       _accountId = accountId;

  final SocialRepository _repository;
  final NativeSocialClient _client;
  final AppStorage _storage;
  final SocialRoute Function(String provider) _routeOf;
  final String _accountId;

  /// How this build reaches [provider].
  SocialRoute routeOf(String provider) => _routeOf(provider);

  /// A sign-in through the platform's own sheet.
  ///
  /// Throws [SocialCancelled] when the person closes the sheet and
  /// [SocialSheetFailed] when it fails; the server's refusals as `ApiFailure`.
  Future<SocialConfirmation> sheet(String provider) async {
    final nonce = await _repository.nonce(provider);
    final bound = boundSocialNonce(nonce, _storage.serverUrl ?? '');
    final result = provider == 'apple'
        ? await _client.apple(bound)
        : await _client.google(bound);
    return SocialConfirmation.signIn(
      provider,
      NativeCredential(
        idToken: result.idToken,
        nonce: nonce,
        authorizationCode: result.authorizationCode,
      ),
    );
  }

  /// Opens the sign-in with [provider] in the browser, to send [newEmail] once
  /// it is back. False when no browser opened.
  Future<bool> browser(String provider, String newEmail) => launchSocial(
    _storage,
    provider,
    account: _accountId,
    confirmEmail: newEmail,
  );
}
