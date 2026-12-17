import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/api/api_client.dart';
import 'package:hinata/core/models/social_models.dart';
import 'package:hinata/core/repositories/account_repository.dart';
import 'package:hinata/core/repositories/auth_repository.dart';

/// HP-69: a new sign-in address is confirmed with what the account already
/// has, and a password reset of an account with an authenticator carries its
/// code.
void main() {
  late _RecordingApiClient api;

  setUp(() => api = _RecordingApiClient());

  test('the address change carries the password', () async {
    await AccountRepository(api).requestEmailChange(
      'ada.new@example.org',
      confirmation: const SocialConfirmation.password('secret'),
    );
    expect(api.calls.single.$1, 'POST');
    expect(api.calls.single.$2, '/api/v1/me/email-change');
    expect(api.calls.single.$3, {
      'newEmail': 'ada.new@example.org',
      'password': 'secret',
    });
  });

  test('the address change carries the code', () async {
    await AccountRepository(api).requestEmailChange(
      'ada.new@example.org',
      confirmation: const SocialConfirmation.totp('123456'),
    );
    expect(api.calls.single.$3, {
      'newEmail': 'ada.new@example.org',
      'totpCode': '123456',
    });
  });

  test('without a confirmation only the address goes', () async {
    await AccountRepository(api).requestEmailChange('ada.new@example.org');
    expect(api.calls.single.$3, {'newEmail': 'ada.new@example.org'});
  });

  test('a reset sends the code when there is one', () async {
    api.response = {'accessToken': 'a', 'refreshToken': 'r'};
    final tokens = await AuthRepository(
      api,
    ).acceptPasswordReset('t-1', 'new password', code: '123456');
    expect(tokens, (access: 'a', refresh: 'r'));
    expect(api.calls.single.$2, '/api/v1/auth/reset/accept');
    expect(api.calls.single.$3, {
      'token': 't-1',
      'password': 'new password',
      'code': '123456',
    });
  });

  test('a reset without a code sends none', () async {
    api.response = {'accessToken': 'a', 'refreshToken': 'r'};
    await AuthRepository(api).acceptPasswordReset('t-1', 'new password');
    expect(api.calls.single.$3, {'token': 't-1', 'password': 'new password'});
  });
}

class _RecordingApiClient implements ApiClient {
  final calls = <(String, String, Object?)>[];
  Object? response;

  @override
  Future<dynamic> post(String path, {Object? body}) async {
    calls.add(('POST', path, body));
    return response;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not faked');
}
