import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/router/deep_link_gate.dart';

/// Since app_links 7.2.2 the link stream replays every link that arrived
/// before the app listened, so one link can reach the app several times while
/// it starts. Following it twice redeems an SSO code twice, and the second
/// redemption shows an error although the sign-in worked.
void main() {
  var now = DateTime.utc(2026, 12, 3, 12);
  DeepLinkGate gate() => DeepLinkGate(clock: () => now);

  setUp(() => now = DateTime.utc(2026, 12, 3, 12));

  final launch = Uri.parse('https://hinata.example/invite?token=abc');
  final sso = Uri.parse('hinata://auth-callback?code=one-time');
  final other = Uri.parse('https://hinata.example/issues/MOB-9');

  test('the launch link replayed by the stream is followed once', () {
    final g = gate();
    expect(g.admit(launch), isTrue);
    expect(g.admit(launch), isFalse);
  });

  test('a replay anywhere in the buffered links is dropped', () {
    // The stream hands out launch, SSO, launch; the latest link is the SSO
    // callback again. Each is followed exactly once.
    final g = gate();
    final followed = [
      for (final uri in [launch, launch, sso, launch, sso])
        if (g.admit(uri)) uri,
    ];
    expect(followed, [launch, sso]);
  });

  test('a replay just after startup, behind a slow first link, is dropped', () {
    final g = gate()..admit(launch);
    // Following the launch link took a while.
    now = now.add(const Duration(seconds: 30));
    g.started();
    now = now.add(const Duration(seconds: 1));
    expect(g.admit(launch), isFalse);
  });

  test('the same link tapped again later is followed again', () {
    final g = gate()..admit(other);
    g.started();
    now = now.add(const Duration(seconds: 6));
    expect(g.admit(other), isTrue);
  });

  test('an SSO code is never redeemed twice', () {
    final g = gate()..admit(sso);
    g.started();
    now = now.add(const Duration(minutes: 5));
    expect(g.admit(sso), isFalse);
  });

  test('different links are all followed', () {
    final g = gate();
    expect(g.admit(launch), isTrue);
    expect(g.admit(sso), isTrue);
    expect(g.admit(other), isTrue);
  });
}
