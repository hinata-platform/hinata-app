import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/models/account_models.dart';
import 'package:hinata/core/models/admin_user_models.dart';

/// An account that Apple or Google made reads as that provider, not as local
/// (HP-73), and stays editable: neither counts as SSO.
void main() {
  Map<String, dynamic> admin(Map<String, dynamic> extra) => {
    'id': 'u1',
    'name': 'Ada',
    'origin': 'LOCAL',
    'status': 'ACTIVE',
    ...extra,
  };

  test('an account Apple made reads as Apple', () {
    final user = AdminUser.fromJson(
      admin({
        'createdWith': 'apple',
        'createdAt': '2026-12-17T03:00:00Z',
        'socialLinks': [
          {'provider': 'apple', 'linkedAt': '2026-12-17T03:00:00Z'},
          {'provider': 'google', 'linkedAt': '2026-12-18T09:00:00Z'},
        ],
      }),
    );

    expect(user.origin, UserOrigin.apple);
    expect(user.origin.isSso, isFalse);
    expect(user.socialLinks.map((l) => l.provider), ['apple', 'google']);
    expect(user.createdAt, isNotNull);
  });

  test('a local account linked later stays local', () {
    final user = AdminUser.fromJson(
      admin({
        'socialLinks': [
          {'provider': 'google', 'linkedAt': '2026-12-18T09:00:00Z'},
        ],
      }),
    );

    expect(user.origin, UserOrigin.local);
    expect(user.socialLinks.single.provider, 'google');
  });

  test('an older server without the fields reads as before', () {
    final user = AdminUser.fromJson(admin({'origin': 'OIDC'}));

    expect(user.origin, UserOrigin.oidc);
    expect(user.socialLinks, isEmpty);
  });

  test('the filter sends Apple and Google by name', () {
    expect(UserOrigin.apple.wire, 'APPLE');
    expect(UserOrigin.fromWire('GOOGLE'), UserOrigin.google);
  });

  test('the own account says which provider made it', () {
    Me me(Object? createdWith) => Me.fromJson({
      'id': 'u1',
      'displayName': 'Ada',
      'username': 'ada',
      'email': 'ada@example.org',
      'origin': 'LOCAL',
      'createdWith': createdWith,
    });

    expect(me('google').createdWith, 'google');
    expect(me(null).createdWith, isNull);
    expect(me('').createdWith, isNull);
    expect(AuthOrigin.local.protocol, isNull);
    expect(AuthOrigin.saml.protocol, 'SAML');
  });
}
