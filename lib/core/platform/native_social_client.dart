import 'package:flutter/services.dart' show PlatformException;
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

/// The person closed Apple's or Google's sheet. Not an error: nothing to say.
class SocialCancelled implements Exception {
  const SocialCancelled();
}

/// Apple's or Google's sheet failed for another reason.
class SocialSheetFailed implements Exception {
  const SocialSheetFailed(this.reason);

  final String reason;

  @override
  String toString() => 'SocialSheetFailed($reason)';
}

/// What a platform sheet returned, before the server's raw nonce is attached.
class NativeSheetResult {
  const NativeSheetResult({
    required this.idToken,
    this.authorizationCode,
    this.name,
  });

  final String idToken;
  final String? authorizationCode;
  final String? name;
}

/// The platforms' own sign-in sheets (HP-25), behind one seam so the flow can
/// be tested without them. [boundNonce] is what the ID token must carry
/// (`boundSocialNonce`).
abstract class NativeSocialClient {
  Future<NativeSheetResult> apple(String boundNonce);

  Future<NativeSheetResult> google(String boundNonce);
}

/// The public client IDs of the official app (`social-sign-in/IDS.md`).
abstract final class HinataSocialClients {
  /// The bundle and package ID the sheets are registered for.
  static const officialAppId = 'com.ahmadre.hinata';

  /// Google's web client: the audience Connect accepts for every native
  /// Google token. Handed to the SDK as `serverClientId`, which on iOS and
  /// macOS asks Google for a token with exactly this audience.
  static const googleWebClientId =
      '502636521814-s7j0b43r2nfev7i52tmno07od80a2g97.apps.googleusercontent.com';

  /// Google's iOS client, used on iOS and macOS.
  static const googleAppleClientId =
      '502636521814-32vf9g44drmbpt8c34novhmjjtorhbk9.apps.googleusercontent.com';
}

/// Whether this is the official build: only it has the Apple entitlement and
/// Google's clients. A fork shows no social buttons on Apple platforms and
/// uses the browser elsewhere (SPEC 6.7 point 9).
Future<bool> isOfficialHinataBuild() async {
  try {
    final info = await PackageInfo.fromPlatform();
    return info.packageName == HinataSocialClients.officialAppId;
  } catch (_) {
    return false;
  }
}

/// [NativeSocialClient] on `sign_in_with_apple` and Google's platform
/// interface.
class PluginNativeSocialClient implements NativeSocialClient {
  PluginNativeSocialClient({required this.isApplePlatform});

  /// iOS or macOS: there Google's SDK needs the iOS client ID.
  final bool isApplePlatform;

  @override
  Future<NativeSheetResult> apple(String boundNonce) async {
    final AuthorizationCredentialAppleID credential;
    try {
      credential = await SignInWithApple.getAppleIDCredential(
        scopes: const [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        nonce: boundNonce,
      );
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) {
        throw const SocialCancelled();
      }
      throw SocialSheetFailed('apple:${e.code.name}');
    } on SignInWithAppleException catch (e) {
      throw SocialSheetFailed('apple:${e.runtimeType}');
    } on PlatformException catch (e) {
      throw SocialSheetFailed('apple:${e.code}');
    }
    final idToken = credential.identityToken;
    if (idToken == null || idToken.isEmpty) {
      throw const SocialSheetFailed('apple:noIdToken');
    }
    final name = [
      credential.givenName,
      credential.familyName,
    ].whereType<String>().where((part) => part.trim().isNotEmpty).join(' ');
    return NativeSheetResult(
      idToken: idToken,
      authorizationCode: credential.authorizationCode,
      name: name.isEmpty ? null : name,
    );
  }

  @override
  Future<NativeSheetResult> google(String boundNonce) async {
    final platform = GoogleSignInPlatform.instance;
    // `GoogleSignIn.initialize` takes the nonce once per app run. Each try
    // needs its own, so this goes to the platform layer, whose init on
    // Android and iOS/macOS only stores the values and may run again.
    final AuthenticationResults result;
    try {
      await platform.init(
        InitParameters(
          clientId: isApplePlatform
              ? HinataSocialClients.googleAppleClientId
              : null,
          serverClientId: HinataSocialClients.googleWebClientId,
          nonce: boundNonce,
        ),
      );
      result = await platform.authenticate(const AuthenticateParameters());
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled ||
          e.code == GoogleSignInExceptionCode.interrupted) {
        throw const SocialCancelled();
      }
      throw SocialSheetFailed('google:${e.code.name}');
    } on PlatformException catch (e) {
      // A missing client configuration fails in init, before any sheet.
      throw SocialSheetFailed('google:${e.code}');
    }
    final idToken = result.authenticationTokens.idToken;
    // The app keeps no Google session: the ID token was all it needed.
    try {
      await platform.signOut(const SignOutParams());
    } catch (_) {}
    if (idToken == null || idToken.isEmpty) {
      throw const SocialSheetFailed('google:noIdToken');
    }
    return NativeSheetResult(idToken: idToken);
  }
}
