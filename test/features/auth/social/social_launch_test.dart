import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/storage/app_storage.dart';
import 'package:hinata/features/auth/sso_launch.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The browser path of a sign-in with Apple or Google (HP-25) starts at the
/// server and is remembered with the server's origin, which the way back must
/// name.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppStorage storage;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'server_url': 'https://Hinata.Example.org:443',
    });
    storage = AppStorage(
      await SharedPreferences.getInstance(),
      const FlutterSecureStorage(),
    );
  });

  test('the start goes to the server with the challenge', () async {
    final uri = await prepareSocial(storage, 'apple', invite: 'inv-1');

    expect(uri.path, '/api/v1/auth/social/apple/start');
    final pending = storage.pendingSso()!;
    expect(uri.queryParameters['challenge'], ssoChallengeOf(pending.verifier));
    expect(uri.queryParameters['invite'], 'inv-1');
    expect(uri.queryParameters.containsKey('link'), isFalse);
    expect(pending.kind, PendingSsoKind.social);
    expect(pending.origin, 'https://hinata.example.org');
  });

  test('a link from inside an account says so', () async {
    final uri = await prepareSocial(
      storage,
      'google',
      link: true,
      account: 'acc-1',
    );

    expect(uri.path, '/api/v1/auth/social/google/start');
    expect(uri.queryParameters['link'], '1');
    expect(uri.queryParameters.containsKey('account'), isFalse);
    final pending = storage.pendingSso()!;
    expect(pending.kind, PendingSsoKind.socialLink);
    expect(pending.account, 'acc-1');
  });

  test(
    'confirming an address change runs as a link, with the address',
    () async {
      final uri = await prepareSocial(
        storage,
        'apple',
        account: 'acc-1',
        confirmEmail: 'new@example.org',
      );

      expect(uri.queryParameters['link'], '1');
      expect(uri.queryParameters.containsKey('email'), isFalse);
      final pending = storage.pendingSso()!;
      expect(pending.kind, PendingSsoKind.emailConfirm);
      expect(pending.account, 'acc-1');
      expect(pending.email, 'new@example.org');
    },
  );

  test('a sign-in that is over keeps nothing, not even the address', () async {
    await prepareSocial(
      storage,
      'apple',
      account: 'acc-1',
      confirmEmail: 'new@example.org',
    );

    final later = DateTime.now().add(AppStorage.ssoPendingFor);
    expect(storage.pendingSso(now: later), isNull);
    await Future<void>.delayed(Duration.zero);
    expect(storage.pendingSso(), isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getKeys().any(
        (k) => (prefs.get(k)?.toString() ?? '').contains('new@example.org'),
      ),
      isFalse,
    );
  });

  test('a sign-in remembers no account', () async {
    await prepareSocial(storage, 'apple', account: 'acc-1');

    expect(storage.pendingSso()!.account, isNull);
  });

  test('an SSO sign-in is remembered as one, with no origin', () async {
    await storage.setPendingSsoVerifier('v');
    final pending = storage.pendingSso()!;
    expect(pending.kind, PendingSsoKind.sso);
    expect(pending.origin, isNull);
  });
}
