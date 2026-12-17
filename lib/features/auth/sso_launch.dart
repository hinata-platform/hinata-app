import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:url_launcher/url_launcher.dart';

import '../../core/models/core_models.dart';
import '../../core/storage/app_storage.dart';
import 'social/social_nonce.dart';

/// Hands a sign-in to [provider] of the server [storage] is connected to.
///
/// On the web the whole flow stays in this tab: the server is told where to
/// return, and the flow ends at this origin's `/auth-callback`. Natively the
/// system browser takes it, and the server comes back through the app's own
/// link. [invite] is the token of an invitation the sign-in completes
/// (HIN-179).
///
/// Returns whether the browser took the sign-in.
Future<bool> launchSso(
  AppStorage storage,
  SsoProvider provider, {
  String? invite,
}) async {
  final uri = await prepareSso(storage, provider, invite: invite);
  return kIsWeb
      ? launchUrl(uri, webOnlyWindowName: '_self')
      : launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Where a sign-in with [provider] starts, with a fresh verifier kept in
/// [storage] for its callback.
///
/// The start carries only the verifier's challenge, and the server hands the
/// code of the sign-in to nobody without the verifier: a link carrying the
/// code, opened anywhere but here, signs no one in.
Future<Uri> prepareSso(
  AppStorage storage,
  SsoProvider provider, {
  String? invite,
}) async {
  final verifier = newSsoVerifier();
  await storage.setPendingSsoVerifier(verifier);
  return ssoStartUri(
    storage.serverUrl ?? '',
    provider,
    returnTo: kIsWeb ? Uri.base.origin : null,
    invite: invite,
    challenge: ssoChallengeOf(verifier),
  );
}

/// Hands a sign-in with Apple or Google ([provider]) to the browser (HP-25):
/// the platforms that have no native sheet for it, and the web. [link] starts
/// linking from inside an account instead of signing in.
///
/// Android opens a Custom Tab, Windows and Linux the system browser, the web
/// this tab. Never an embedded web view: Google refuses those.
Future<bool> launchSocial(
  AppStorage storage,
  String provider, {
  String? invite,
  bool link = false,
  String? account,
  String? confirmEmail,
}) async {
  final uri = await prepareSocial(
    storage,
    provider,
    invite: invite,
    link: link,
    account: account,
    confirmEmail: confirmEmail,
  );
  if (kIsWeb) return launchUrl(uri, webOnlyWindowName: '_self');
  // Without a browser that offers Custom Tabs, Android would fall back to a
  // web view inside the app, which Google refuses: the browser it is, then.
  final tab =
      defaultTargetPlatform == TargetPlatform.android &&
      await supportsLaunchMode(LaunchMode.inAppBrowserView);
  return launchUrl(
    uri,
    mode: tab ? LaunchMode.inAppBrowserView : LaunchMode.externalApplication,
  );
}

/// Where a sign-in with Apple or Google starts, with a fresh verifier kept in
/// [storage] together with the origin of the server: every way back from it
/// names that origin in `iss`, and a callback naming another is not taken.
Future<Uri> prepareSocial(
  AppStorage storage,
  String provider, {
  String? invite,
  bool link = false,
  String? account,
  String? confirmEmail,
}) async {
  // Confirming an address change runs as a link does: the server hands back a
  // code only this account redeems, with the verifier kept here (HP-77).
  final confirming = confirmEmail != null;
  link = link || confirming;
  final serverUrl = storage.serverUrl ?? '';
  final verifier = newSsoVerifier();
  await storage.setPendingSsoVerifier(
    verifier,
    kind: confirming
        ? PendingSsoKind.emailConfirm
        : link
        ? PendingSsoKind.socialLink
        : PendingSsoKind.social,
    origin: serverOrigin(serverUrl),
    account: link ? account : null,
    provider: provider,
    email: confirmEmail,
  );
  final start = Uri.parse(
    '${serverUrl.replaceAll(RegExp(r'/+$'), '')}'
    '/api/v1/auth/social/${Uri.encodeComponent(provider)}/start',
  );
  return start.replace(
    queryParameters: {
      'challenge': ssoChallengeOf(verifier),
      if (kIsWeb) 'return': Uri.base.origin,
      'invite': ?invite,
      if (link) 'link': '1',
    },
  );
}

/// Where a sign-in with [provider] starts: [returnTo] is the web app's origin
/// for the server to come back to, [invite] an invitation the sign-in
/// completes, [challenge] what binds its code to this device.
Uri ssoStartUri(
  String serverUrl,
  SsoProvider provider, {
  String? returnTo,
  String? invite,
  String? challenge,
}) {
  final uri = Uri.parse('$serverUrl${provider.loginUrl}');
  final extra = {
    'return': ?returnTo,
    'invite': ?invite,
    'challenge': ?challenge,
  };
  return extra.isEmpty
      ? uri
      : uri.replace(queryParameters: {...uri.queryParameters, ...extra});
}

/// A fresh verifier (RFC 7636): 32 random bytes, base64url without padding.
String newSsoVerifier() {
  final random = Random.secure();
  return _base64Url(List<int>.generate(32, (_) => random.nextInt(256)));
}

/// The S256 challenge of [verifier], as the server computes it.
String ssoChallengeOf(String verifier) =>
    _base64Url(sha256.convert(ascii.encode(verifier)).bytes);

String _base64Url(List<int> bytes) =>
    base64Url.encode(bytes).replaceAll('=', '');
