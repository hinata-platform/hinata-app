import '../api/api_client.dart';
import '../models/core_models.dart';
import '../models/social_models.dart';

/// Sign-in with Apple and Google (HP-25): the native sign-in, and linking and
/// unlinking from inside an account. The browser path starts at
/// `/api/v1/auth/social/{provider}/start` and comes back through the SSO
/// handoff, see `prepareSocial` and [AuthRepository.exchangeSso].
class SocialRepository {
  SocialRepository(this._api);

  final ApiClient _api;

  /// A nonce for one native sign-in or link with [provider]: five minutes,
  /// once. The sheet gets its bound form, the server this raw value.
  Future<String> nonce(String provider) async {
    final data =
        await _api.post('/api/v1/auth/social/$provider/nonce')
            as Map<String, dynamic>;
    return data['nonce'] as String;
  }

  /// Signs in with a token from the platform's own sheet. Answers like the
  /// password sign-in: a token pair, or an mfa token to complete at
  /// `/api/v1/auth/2fa`.
  ///
  /// [linkChallenge] is the S256 challenge of a verifier the app keeps: where
  /// the address belongs to another account, the link the server offers is
  /// bound to it (HP-71).
  Future<LoginResult> signInNative(
    String provider,
    NativeCredential credential, {
    String? invite,
    String? linkChallenge,
  }) async {
    final data =
        await _api.post(
              '/api/v1/auth/social/$provider/native',
              body: {
                ...credential.toJson(),
                'invite': ?invite,
                'linkChallenge': ?linkChallenge,
              },
            )
            as Map<String, dynamic>;
    if (data['mfaRequired'] == true) {
      return LoginResult.twoFactor(data['mfaToken'] as String);
    }
    return LoginResult.tokens(
      access: data['accessToken'] as String,
      refresh: data['refreshToken'] as String,
      user: AuthUser.fromJson(data['user'] as Map<String, dynamic>),
    );
  }

  /// The account's links to Apple and Google.
  Future<SocialLinks> links() async => SocialLinks.fromJson(
    await _api.get('/api/v1/me/social') as Map<String, dynamic>,
  );

  /// Links [provider] with a token from the platform's own sheet. Without
  /// [confirmation] the server says which one it wants (a [SocialRefusal]
  /// with [SocialRefusal.needsConfirmation]).
  Future<SocialLinks> linkNative(
    String provider,
    NativeCredential credential,
    SocialConfirmation? confirmation,
  ) async => SocialLinks.fromJson(
    await _api.post(
          '/api/v1/me/social/$provider',
          body: {...credential.toJson(), ...?confirmation?.toJson()},
        )
        as Map<String, dynamic>,
  );

  /// Completes a link started in the browser with `link=1`: the code the way
  /// back carried and the verifier of its challenge.
  Future<SocialLinks> completeLink(
    String code,
    String verifier,
    SocialConfirmation? confirmation,
  ) async => SocialLinks.fromJson(
    await _api.post(
          '/api/v1/me/social/link/complete',
          body: {
            'code': code,
            'verifier': verifier,
            ...?confirmation?.toJson(),
          },
        )
        as Map<String, dynamic>,
  );

  /// Removes the link to [provider]; Apple is asked to forget the grant.
  Future<SocialLinks> unlink(String provider) async => SocialLinks.fromJson(
    await _api.delete('/api/v1/me/social/$provider') as Map<String, dynamic>,
  );
}
