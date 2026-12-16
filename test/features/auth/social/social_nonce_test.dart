import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/features/auth/social/social_nonce.dart';

void main() {
  group('serverOrigin', () {
    test('is scheme, host and any port that is not the default', () {
      // Same cases as the server's SocialNonceOriginTest: both sides must agree.
      expect(
        serverOrigin('https://Hinata.Example.org/api/'),
        'https://hinata.example.org',
      );
      expect(
        serverOrigin('https://hinata.example.org:443'),
        'https://hinata.example.org',
      );
      expect(serverOrigin('http://localhost:80'), 'http://localhost');
      expect(serverOrigin(' http://localhost:8080 '), 'http://localhost:8080');
      expect(
        serverOrigin('https://hinata.example.org:8443/x'),
        'https://hinata.example.org:8443',
      );
      expect(serverOrigin('http://[::1]:8080/'), 'http://[::1]:8080');
    });

    test('an address without scheme or host has none', () {
      expect(() => serverOrigin('hinata.example.org'), throwsFormatException);
      expect(() => serverOrigin(''), throwsFormatException);
    });
  });

  group('boundSocialNonce', () {
    test('is base64url(SHA-256(nonce | origin)) without padding', () {
      // Worked out independently: python3 hashlib + base64.urlsafe_b64encode.
      expect(
        boundSocialNonce('abc', 'https://hinata.example.org/'),
        '24KJ4Yhcz8XM-7ouKOeYfJlkbI-jPf5Cw0QdOwBin-o',
      );
      expect(
        boundSocialNonce('n0nce-XYZ_123', 'http://[::1]:8080'),
        '7K9Y7rTR1wVXt0ZAbvz1QoedE1uwWMfYpHIoCrfGNqA',
      );
    });

    test('another server gives another value for the same nonce', () {
      expect(
        boundSocialNonce('abc', 'https://a.example.org'),
        isNot(boundSocialNonce('abc', 'https://b.example.org')),
      );
    });
  });
}
