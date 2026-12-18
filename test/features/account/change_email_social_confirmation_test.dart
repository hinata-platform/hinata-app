import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/api/api_client.dart';
import 'package:hinata/core/models/account_models.dart';
import 'package:hinata/core/models/social_models.dart';
import 'package:hinata/core/platform/native_social_client.dart';
import 'package:hinata/core/repositories/account_repository.dart';
import 'package:hinata/features/account/account_cubit.dart';
import 'package:hinata/features/account/account_modals.dart';
import 'package:hinata/features/account/social_reconfirm.dart';
import 'package:hinata/features/auth/social/social_buttons.dart';
import 'package:hinata/features/auth/social/social_link_return.dart';
import 'package:hinata/features/auth/social/social_models.dart';

import '../../support/tint_fakes.dart';

/// HP-77: an account with neither a password nor an earlier authenticator
/// confirms a new address by signing in again with the provider it is linked
/// to. Through the platform's sheet the change goes straight out; in the
/// browser the dialog closes and the change is sent once the sign-in is back.
///
/// Nothing here asserts on translated copy: widget tests render raw i18n keys.
void main() {
  const credential = NativeCredential(
    idToken: 'id.token',
    nonce: 'nonce-1',
    authorizationCode: 'code-1',
  );

  Future<List<EmailChangeOutcome?>> open(
    WidgetTester tester,
    AccountCubit cubit,
    _Reconfirm reconfirm, {
    SocialLinkReturn? back,
  }) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final outcomes = <EmailChangeOutcome?>[];
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: app!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => outcomes.add(
                  await showChangeEmail(
                    context,
                    cubit,
                    FakeTintAccountRepository.me(TintPreferences.standard),
                    reconfirm: reconfirm,
                    back: back,
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    if (back == null) {
      await tester.enterText(find.byType(TextField).first, 'new@example.org');
      await tester.tap(find.text('account.emailModal.send'));
      await tester.pumpAndSettle();
    }
    return outcomes;
  }

  Finder appleButton() => find.byWidgetPredicate(
    (w) => w is SocialSignInButton && w.provider == 'apple',
  );

  testWidgets('the sign-in is offered in place of the send button', (
    tester,
  ) async {
    final account = _Account();
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    await open(tester, cubit, _Reconfirm(SocialRoute.native));

    expect(find.text('account.emailModal.confirmSocial'), findsWidgets);
    expect(appleButton(), findsOneWidget);
    expect(find.text('account.emailModal.send'), findsNothing);
    expect(account.sent.single.confirmation, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the sheet signs in and the change goes out with it', (
    tester,
  ) async {
    final account = _Account();
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    final reconfirm = _Reconfirm(SocialRoute.native);
    final outcomes = await open(tester, cubit, reconfirm);

    await tester.ensureVisible(appleButton());
    await tester.pumpAndSettle();
    await tester.tap(appleButton());
    await tester.pumpAndSettle();

    expect(reconfirm.sheets, ['apple']);
    expect(account.sent.last, (
      address: 'new@example.org',
      confirmation: SocialConfirmation.signIn('apple', credential),
    ));
    expect(outcomes, [EmailChangeOutcome.sent]);
  });

  testWidgets('a closed sheet sends nothing and says nothing', (tester) async {
    final account = _Account();
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    final outcomes = await open(
      tester,
      cubit,
      _Reconfirm(SocialRoute.native, cancel: true),
    );

    await tester.ensureVisible(appleButton());
    await tester.pumpAndSettle();
    await tester.tap(appleButton());
    await tester.pumpAndSettle();

    expect(account.sent, hasLength(1));
    expect(outcomes, isEmpty);
    expect(appleButton(), findsOneWidget);
  });

  testWidgets('another Apple ID is said and the sign-in offered again', (
    tester,
  ) async {
    final account = _Account(wrong: true);
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    final outcomes = await open(tester, cubit, _Reconfirm(SocialRoute.native));

    await tester.ensureVisible(appleButton());
    await tester.pumpAndSettle();
    await tester.tap(appleButton());
    await tester.pumpAndSettle();

    expect(find.text('error.me.socialConfirmationFailed'), findsOneWidget);
    expect(appleButton(), findsOneWidget);
    expect(outcomes, isEmpty);
  });

  testWidgets('in the browser the dialog closes with the address kept', (
    tester,
  ) async {
    final account = _Account();
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    final reconfirm = _Reconfirm(SocialRoute.browser);
    final outcomes = await open(tester, cubit, reconfirm);

    await tester.ensureVisible(appleButton());
    await tester.pumpAndSettle();
    await tester.tap(appleButton());
    await tester.pumpAndSettle();

    expect(reconfirm.browsers, [('apple', 'new@example.org')]);
    expect(account.sent, hasLength(1));
    expect(outcomes, [EmailChangeOutcome.signingIn]);
  });

  testWidgets('back from the browser, the change is sent with its code', (
    tester,
  ) async {
    final account = _Account();
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    final outcomes = await open(
      tester,
      cubit,
      _Reconfirm(SocialRoute.browser),
      back: const SocialLinkReturn(
        code: 'link-code',
        verifier: 'the-verifier',
        account: 'me',
        email: 'new@example.org',
      ),
    );

    expect(account.sent.single, (
      address: 'new@example.org',
      confirmation: SocialConfirmation.browser('link-code', 'the-verifier'),
    ));
    expect(outcomes, [EmailChangeOutcome.sent]);
  });

  testWidgets('a failed sign-in in the browser leaves Send to try again', (
    tester,
  ) async {
    final account = _Account();
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    await open(
      tester,
      cubit,
      _Reconfirm(SocialRoute.browser),
      back: const SocialLinkReturn(
        account: 'me',
        error: 'socialFailed',
        email: 'new@example.org',
      ),
    );

    expect(account.sent, isEmpty);
    expect(find.text('account.emailModal.send'), findsOneWidget);

    await tester.tap(find.text('account.emailModal.send'));
    await tester.pumpAndSettle();
    expect(appleButton(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a sign-in this build cannot offer is said, not shown', (
    tester,
  ) async {
    final account = _Account();
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    await open(tester, cubit, _Reconfirm(SocialRoute.hidden));

    expect(find.text('account.emailModal.noSignInHere'), findsOneWidget);
    expect(appleButton(), findsNothing);
  });

  test('the refusal names the sign-in and its providers', () {
    final refusal = SocialRefusal.of(
      ApiFailure(
        'error.me.confirmationRequired',
        statusCode: 400,
        details: const {
          'code': 'error.me.confirmationRequired',
          'methods': 'social',
          'providers': 'apple,google',
        },
      ),
    );

    expect(refusal.needsConfirmation, isTrue);
    expect(refusal.methods, [SocialConfirmMethod.social]);
    expect(refusal.providers, ['apple', 'google']);
  });

  test(
    'a sign-in is sent under social, as the sheet or the browser gave it',
    () {
      expect(SocialConfirmation.signIn('apple', credential).toJson(), {
        'social': {
          'provider': 'apple',
          'idToken': 'id.token',
          'authorizationCode': 'code-1',
          'nonce': 'nonce-1',
        },
      });
      expect(SocialConfirmation.browser('c', 'v').toJson(), {
        'social': {'code': 'c', 'verifier': 'v'},
      });
    },
  );
}

/// Signs in with a fixed result, as the sheet or the browser would.
class _Reconfirm implements SocialReconfirm {
  _Reconfirm(this.route, {this.cancel = false});

  final SocialRoute route;
  final bool cancel;
  final sheets = <String>[];
  final browsers = <(String, String)>[];

  @override
  SocialRoute routeOf(String provider) => route;

  @override
  Future<SocialConfirmation> sheet(String provider) async {
    sheets.add(provider);
    if (cancel) throw const SocialCancelled();
    return SocialConfirmation.signIn(
      provider,
      const NativeCredential(
        idToken: 'id.token',
        nonce: 'nonce-1',
        authorizationCode: 'code-1',
      ),
    );
  }

  @override
  Future<bool> browser(String provider, String newEmail) async {
    browsers.add((provider, newEmail));
    return true;
  }
}

/// An account Apple made: asks for a sign-in, and takes it unless [wrong].
class _Account implements AccountRepository {
  _Account({this.wrong = false});

  final bool wrong;
  final sent = <({String address, SocialConfirmation? confirmation})>[];

  @override
  Future<void> requestEmailChange(
    String newEmail, {
    SocialConfirmation? confirmation,
  }) async {
    sent.add((address: newEmail, confirmation: confirmation));
    if (confirmation == null) {
      throw ApiFailure(
        'error.me.confirmationRequired',
        statusCode: 400,
        details: const {
          'code': 'error.me.confirmationRequired',
          'methods': 'social',
          'providers': 'apple',
        },
      );
    }
    if (wrong) {
      throw ApiFailure(
        'error.me.socialConfirmationFailed',
        statusCode: 403,
        details: const {'code': 'error.me.socialConfirmationFailed'},
      );
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not faked');
}
