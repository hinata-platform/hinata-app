import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/api/api_client.dart';
import 'package:hinata/core/models/social_models.dart';
import 'package:hinata/core/repositories/social_repository.dart';

/// The calls the app makes for sign-in with Apple and Google (HP-25), as the
/// server's contract in HANDOFF-stufe-3.md names them.
void main() {
  late _RecordingApiClient api;
  late SocialRepository repo;

  const credential = NativeCredential(
    idToken: 'id.token.sig',
    authorizationCode: 'apple-code',
    nonce: 'raw-nonce',
    name: 'Ada Lovelace',
  );

  setUp(() {
    api = _RecordingApiClient();
    repo = SocialRepository(api);
  });

  test('a nonce is asked for per provider', () async {
    api.response = {'nonce': 'n-1'};
    expect(await repo.nonce('apple'), 'n-1');
    expect(api.calls.single, ('POST', '/api/v1/auth/social/apple/nonce', null));
  });

  test('the native sign-in sends the raw nonce and the invitation', () async {
    api.response = {
      'mfaRequired': false,
      'accessToken': 'a',
      'refreshToken': 'r',
      'user': _user,
    };
    final result = await repo.signInNative(
      'apple',
      credential,
      invite: 'inv-1',
    );
    expect(result.mfaRequired, isFalse);
    expect(result.access, 'a');
    expect(api.calls.single.$2, '/api/v1/auth/social/apple/native');
    expect(api.calls.single.$3, {
      'idToken': 'id.token.sig',
      'authorizationCode': 'apple-code',
      'nonce': 'raw-nonce',
      'name': 'Ada Lovelace',
      'invite': 'inv-1',
    });
  });

  test('an account with two-factor answers with an mfa token', () async {
    api.response = {'mfaRequired': true, 'mfaToken': 'mfa-1'};
    final result = await repo.signInNative(
      'google',
      const NativeCredential(idToken: 't', nonce: 'n'),
    );
    expect(result.mfaRequired, isTrue);
    expect(result.mfaToken, 'mfa-1');
    expect(api.calls.single.$3, {'idToken': 't', 'nonce': 'n'});
  });

  test('the links of the account are read', () async {
    api.response = _status;
    final links = await repo.links();
    expect(api.calls.single, ('GET', '/api/v1/me/social', null));
    expect(links.passwordSet, isFalse);
    expect(links.offered, ['apple', 'google']);
    expect(links.links.single.provider, 'apple');
    expect(links.links.single.linkedAt, DateTime.utc(2026, 12, 16, 9, 30));
    expect(links.isLinked('apple'), isTrue);
    expect(links.isLinked('google'), isFalse);
  });

  test('a native link carries the password or the code', () async {
    api.response = _status;
    await repo.linkNative(
      'google',
      const NativeCredential(idToken: 't', nonce: 'n'),
      const SocialConfirmation.password('secret'),
    );
    expect(api.calls.single.$2, '/api/v1/me/social/google');
    expect(api.calls.single.$3, {
      'idToken': 't',
      'nonce': 'n',
      'password': 'secret',
    });

    await repo.linkNative(
      'google',
      const NativeCredential(idToken: 't', nonce: 'n'),
      const SocialConfirmation.totp('123456'),
    );
    expect(api.calls.last.$3, {
      'idToken': 't',
      'nonce': 'n',
      'totpCode': '123456',
    });
  });

  test('a first try may go without a confirmation', () async {
    api.response = _status;
    await repo.linkNative(
      'apple',
      const NativeCredential(idToken: 't', nonce: 'n'),
      null,
    );
    expect(api.calls.single.$3, {'idToken': 't', 'nonce': 'n'});
  });

  test('a link from the browser is completed with code and verifier', () async {
    api.response = _status;
    await repo.completeLink(
      'link-code',
      'verifier',
      const SocialConfirmation.password('pw'),
    );
    expect(api.calls.single.$2, '/api/v1/me/social/link/complete');
    expect(api.calls.single.$3, {
      'code': 'link-code',
      'verifier': 'verifier',
      'password': 'pw',
    });
  });

  test('a link is removed', () async {
    api.response = _status;
    final after = await repo.unlink('apple');
    expect(api.calls.single, ('DELETE', '/api/v1/me/social/apple', null));
    expect(after.links, hasLength(1));
  });

  group('SocialRefusal', () {
    test('reads the code and the methods a confirmation may use', () {
      final refusal = SocialRefusal.of(
        ApiFailure(
          'Bitte bestätigen',
          statusCode: 400,
          details: const {
            'code': 'error.social.confirmationRequired',
            'methods': 'password',
          },
        ),
      );
      expect(refusal.code, 'error.social.confirmationRequired');
      expect(refusal.methods, [SocialConfirmMethod.password]);
      expect(refusal.needsConfirmation, isTrue);
    });

    test('a lockout asks for nothing new', () {
      final refusal = SocialRefusal.of(
        ApiFailure('Zu viele Versuche', statusCode: 429),
      );
      expect(refusal.code, isNull);
      expect(refusal.needsConfirmation, isFalse);
    });

    test('totp is understood as a method', () {
      final refusal = SocialRefusal.of(
        ApiFailure(
          'x',
          statusCode: 400,
          details: const {
            'code': 'error.social.confirmationRequired',
            'methods': 'totp',
          },
        ),
      );
      expect(refusal.methods, [SocialConfirmMethod.totp]);
    });
  });
}

const _user = {
  'id': 'u1',
  'email': 'ada@example.org',
  'username': 'ada',
  'displayName': 'Ada',
  'roles': ['MEMBER'],
};

const _status = {
  'links': [
    {'provider': 'apple', 'linkedAt': '2026-12-16T09:30:00Z'},
  ],
  'passwordSet': false,
  'offered': ['apple', 'google'],
};

class _RecordingApiClient implements ApiClient {
  final calls = <(String, String, Object?)>[];
  Object? response;

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    calls.add(('GET', path, query));
    return response;
  }

  @override
  Future<dynamic> post(String path, {Object? body}) async {
    calls.add(('POST', path, body));
    return response;
  }

  @override
  Future<dynamic> delete(String path, {Object? body}) async {
    calls.add(('DELETE', path, body));
    return response;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not faked');
}
