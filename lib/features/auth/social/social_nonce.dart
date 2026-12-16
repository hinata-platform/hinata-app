import 'dart:convert';

import 'package:crypto/crypto.dart';

/// `scheme://host[:port]` of [serverUrl]: lower case, without a default port
/// or a path. The same rule as the server's `SocialVerification.origin`, which
/// takes it from `HINATA_BASE_URL`; both sides must agree byte for byte.
/// Throws a [FormatException] for an address without a scheme or host.
String serverOrigin(String serverUrl) {
  final uri = Uri.tryParse(serverUrl.trim());
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
    throw const FormatException('not an absolute URL with a host');
  }
  final scheme = uri.scheme.toLowerCase();
  final host = uri.host.toLowerCase();
  // Dart drops an IPv6 literal's brackets; java.net.URI keeps them.
  final hostPart = host.contains(':') ? '[$host]' : host;
  final defaultPort =
      !uri.hasPort ||
      (scheme == 'https' && uri.port == 443) ||
      (scheme == 'http' && uri.port == 80);
  return '$scheme://$hostPart${defaultPort ? '' : ':${uri.port}'}';
}

/// What Apple's or Google's sheet is handed for the server's [nonce]:
/// `base64url(SHA-256(nonce + "|" + origin))` without padding, where origin is
/// [serverOrigin] of the server this app talks to. Worked out here from the
/// address the person entered, never from anything a server sends, so a token
/// made for one server's nonce never fits another server.
String boundSocialNonce(String nonce, String serverUrl) {
  final digest = sha256.convert(
    utf8.encode('$nonce|${serverOrigin(serverUrl)}'),
  );
  return base64Url.encode(digest.bytes).replaceAll('=', '');
}
