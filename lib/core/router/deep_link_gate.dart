/// Decides whether a deep link is new enough to follow.
///
/// A link reaches the app through three doors: the link it was launched with,
/// the stream of links that arrive while it runs, and the latest link the
/// plugin kept. At startup the same link can come through more than one of
/// them. Since app_links 7.2.2 the stream also replays *every* link that came
/// in before anything listened, not only the first, so a link can come back
/// at any position in that replay, and while the launch link is still being
/// followed.
///
/// Following one link twice is not harmless. An SSO callback carries a
/// one-time code: the second redemption fails and shows an error although
/// the sign-in worked. A server link re-submits the server and bounces the
/// app back out through /connecting.
///
/// So while the app starts, a link that was seen once is never followed again.
/// After that, the same link is followed again only once [window] has passed:
/// a late replay is dropped, a second deliberate tap later on is not. An SSO
/// callback is never followed twice, since its code can only be redeemed once.
class DeepLinkGate {
  DeepLinkGate({
    this.window = const Duration(seconds: 5),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// How long after it was seen a link counts as a replay.
  final Duration window;

  final DateTime Function() _clock;
  final Map<Uri, DateTime> _seen = {};
  bool _starting = true;

  /// Whether [uri] should be followed. Records it either way.
  bool admit(Uri uri) {
    final now = _clock();
    final last = _seen[uri];
    _seen[uri] = now;
    if (last == null) return true;
    if (_starting || _singleUse(uri)) return false;
    return now.difference(last) >= window;
  }

  /// Ends the startup phase. Every link seen so far counts as seen now, so a
  /// replay the plugin delivers late, after a slow first link, is still
  /// dropped.
  void started() {
    if (!_starting) return;
    _starting = false;
    final now = _clock();
    for (final uri in _seen.keys) {
      _seen[uri] = now;
    }
  }

  static bool _singleUse(Uri uri) =>
      uri.scheme == 'hinata' && uri.host == 'auth-callback';
}
