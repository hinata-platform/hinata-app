/// Sign-in with Apple and Google (HP-25): how this app reaches each provider
/// a server offers.
library;

import 'package:flutter/foundation.dart';

import '../../../core/models/core_models.dart' show socialProviderOrder;

export '../../../core/models/core_models.dart'
    show coupledSocialProviders, socialProviderOrder;

/// How the app reaches a provider on this platform.
enum SocialRoute {
  /// The platform's own sheet (AuthenticationServices, Credential Manager,
  /// Google Sign-In for iOS and macOS).
  native,

  /// Through the server and Connect in the browser, back over `auth-callback`.
  browser,

  /// Not offered on this build.
  hidden,
}

/// SPEC 6.1: Apple natively on iOS and macOS, Google natively on Android, iOS
/// and macOS, the browser everywhere else and always on the web. On Apple
/// platforms nothing goes through the external browser, so a build without the
/// official identity (a fork, which has neither the entitlement nor the Google
/// client) shows neither button there; elsewhere a fork uses the browser.
SocialRoute socialRouteFor(
  String provider,
  TargetPlatform platform, {
  required bool isWeb,
  required bool officialBuild,
}) {
  if (!socialProviderOrder.contains(provider)) return SocialRoute.hidden;
  if (isWeb) return SocialRoute.browser;
  final applePlatform =
      platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
  if (applePlatform) {
    return officialBuild ? SocialRoute.native : SocialRoute.hidden;
  }
  // Google's Android client is bound to the official package and signature;
  // a fork reaches Google through the browser instead.
  if (provider == 'google' && platform == TargetPlatform.android) {
    return officialBuild ? SocialRoute.native : SocialRoute.browser;
  }
  return SocialRoute.browser;
}

/// The providers to show: those [offered] whose route is not hidden, with the
/// coupling applied again, so Google never shows where Apple cannot.
List<String> visibleSocialProviders(
  List<String> offered,
  SocialRoute Function(String provider) routeOf,
) {
  final visible = [
    for (final p in offered)
      if (routeOf(p) != SocialRoute.hidden) p,
  ];
  return visible.contains('apple') ? List.unmodifiable(visible) : const [];
}

/// [socialRouteFor] on the platform this app runs on.
SocialRoute Function(String provider) socialRouter({
  required bool officialBuild,
}) =>
    (provider) => socialRouteFor(
      provider,
      defaultTargetPlatform,
      isWeb: kIsWeb,
      officialBuild: officialBuild,
    );
