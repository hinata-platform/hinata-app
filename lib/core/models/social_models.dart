import 'package:equatable/equatable.dart';

import '../api/api_client.dart';

/// What Apple's or Google's own sheet gave the app, for the server to check
/// through Hinata Connect. [nonce] is the server's raw nonce; the sheet was
/// handed its bound form (see `boundSocialNonce`).
class NativeCredential extends Equatable {
  const NativeCredential({
    required this.idToken,
    required this.nonce,
    this.authorizationCode,
    this.name,
  });

  final String idToken;
  final String nonce;

  /// Apple only, and required there: the server keeps the grant it gets for
  /// it, to revoke it when the account goes.
  final String? authorizationCode;

  /// Apple sends the name only the first time, and unchecked.
  final String? name;

  Map<String, dynamic> toJson() => {
    'idToken': idToken,
    if (authorizationCode != null) 'authorizationCode': authorizationCode,
    'nonce': nonce,
    if (name != null && name!.trim().isNotEmpty) 'name': name!.trim(),
  };

  @override
  List<Object?> get props => [idToken, nonce, authorizationCode, name];
}

/// How a link to Apple or Google is confirmed: the password, or for an account
/// without one a second factor: a code from the authenticator or one of the
/// recovery codes, both sent as [SocialConfirmation.totp].
enum SocialConfirmMethod { password, totp }

/// A fresh confirmation for linking, or for changing the sign-in address.
class SocialConfirmation extends Equatable {
  const SocialConfirmation.password(String this.password) : totpCode = null;

  /// Six digits from the authenticator, or a recovery code as typed: the
  /// server takes either in `totpCode`.
  const SocialConfirmation.totp(String this.totpCode) : password = null;

  final String? password;
  final String? totpCode;

  Map<String, dynamic> toJson() => {
    if (password != null) 'password': password,
    if (totpCode != null) 'totpCode': totpCode,
  };

  @override
  List<Object?> get props => [password, totpCode];
}

/// One provider an account is linked to.
class SocialLink extends Equatable {
  const SocialLink({required this.provider, this.linkedAt});

  factory SocialLink.fromJson(Map<String, dynamic> json) => SocialLink(
    provider: json['provider'] as String? ?? '',
    linkedAt: DateTime.tryParse(json['linkedAt'] as String? ?? '')?.toUtc(),
  );

  final String provider;
  final DateTime? linkedAt;

  @override
  List<Object?> get props => [provider, linkedAt];
}

/// `GET /api/v1/me/social`: the account's links, whether it has a password
/// (without one, the last link cannot be removed) and what it could link now.
class SocialLinks extends Equatable {
  const SocialLinks({
    this.links = const [],
    this.passwordSet = true,
    this.offered = const [],
  });

  factory SocialLinks.fromJson(Map<String, dynamic> json) => SocialLinks(
    links: [
      for (final link in json['links'] as List<dynamic>? ?? const [])
        if (link is Map<String, dynamic>) SocialLink.fromJson(link),
    ],
    passwordSet: json['passwordSet'] as bool? ?? true,
    offered: [
      for (final p in json['offered'] as List<dynamic>? ?? const [])
        if (p is String) p,
    ],
  );

  final List<SocialLink> links;
  final bool passwordSet;
  final List<String> offered;

  bool isLinked(String provider) => links.any((l) => l.provider == provider);

  SocialLink? linkOf(String provider) {
    for (final link in links) {
      if (link.provider == provider) return link;
    }
    return null;
  }

  @override
  List<Object?> get props => [links, passwordSet, offered];
}

/// A refusal from the social endpoints, read from the server's `details.code`
/// (and `details.methods` for a missing confirmation). The localized sentence
/// stays in [ApiFailure.message]; this is only for what the app must act on.
class SocialRefusal {
  const SocialRefusal._(this.failure, this.code, this.methods);

  factory SocialRefusal.of(ApiFailure failure) {
    final methods = [
      for (final m in (failure.details['methods'] ?? '').split(','))
        if (m.trim() == 'password')
          SocialConfirmMethod.password
        else if (m.trim() == 'totp')
          SocialConfirmMethod.totp,
    ];
    return SocialRefusal._(failure, failure.details['code'], methods);
  }

  final ApiFailure failure;
  final String? code;
  final List<SocialConfirmMethod> methods;

  // Linking answers with `error.social.*`, an address change with
  // `error.me.*`: the same confirmation, asked the same way.
  bool get needsConfirmation =>
      code == 'error.social.confirmationRequired' ||
      code == 'error.me.confirmationRequired';
  bool get confirmationUnavailable =>
      code == 'error.social.confirmationUnavailable' ||
      code == 'error.me.confirmationUnavailable';
}
