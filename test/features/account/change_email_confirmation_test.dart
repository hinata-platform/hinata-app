import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/api/api_client.dart';
import 'package:hinata/core/models/social_models.dart';
import 'package:hinata/core/models/account_models.dart';
import 'package:hinata/core/repositories/account_repository.dart';
import 'package:hinata/features/account/account_cubit.dart';
import 'package:hinata/features/account/account_modals.dart';
import 'package:hinata/features/account/twofa_modals.dart' show OtpInput;

import '../../support/tint_fakes.dart';

/// HP-69: a new sign-in address is confirmed with what the account already
/// has. The server names the method on the first try; the dialog then asks
/// for it and sends it with the same address.
///
/// Nothing here asserts on translated copy: widget tests render raw i18n keys.
void main() {
  Future<bool?> open(WidgetTester tester, AccountCubit cubit) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    bool? sent;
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
                onPressed: () async => sent = await showChangeEmail(
                  context,
                  cubit,
                  FakeTintAccountRepository.me(TintPreferences.standard),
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
    await tester.enterText(find.byType(TextField).first, 'new@example.org');
    await tester.tap(find.text('account.emailModal.send'));
    await tester.pumpAndSettle();
    return sent;
  }

  testWidgets('the password is asked for and sent with the address', (
    tester,
  ) async {
    final account = _Account(methods: 'password');
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    await open(tester, cubit);

    expect(find.text('account.emailModal.confirmPassword'), findsOneWidget);
    expect(account.sent.single, (
      address: 'new@example.org',
      confirmation: null,
    ));

    expect(find.byType(TextField), findsNWidgets(2));
    await tester.enterText(find.byType(TextField).last, 'secret');
    await tester.pump();
    expect(find.text('secret'), findsOneWidget);
    await tester.tap(find.text('account.emailModal.send'));
    await tester.pumpAndSettle();

    expect(account.sent.last, (
      address: 'new@example.org',
      confirmation: const SocialConfirmation.password('secret'),
    ));
    expect(find.text('account.emailModal.confirmPassword'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an account without a password is asked for a code', (
    tester,
  ) async {
    final account = _Account(methods: 'totp');
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    await open(tester, cubit);

    expect(find.text('account.emailModal.confirmCode'), findsOneWidget);
    expect(find.byType(OtpInput), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without a way to confirm, the reason stays in the dialog', (
    tester,
  ) async {
    final account = _Account(unavailable: true);
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    await open(tester, cubit);

    expect(find.text('error.me.confirmationUnavailable'), findsOneWidget);
    expect(find.text('account.emailModal.confirmPassword'), findsNothing);
  });
}

class _Account implements AccountRepository {
  _Account({this.methods, this.unavailable = false});

  final String? methods;
  final bool unavailable;
  final sent = <({String address, SocialConfirmation? confirmation})>[];

  @override
  Future<void> requestEmailChange(
    String newEmail, {
    SocialConfirmation? confirmation,
  }) async {
    sent.add((address: newEmail, confirmation: confirmation));
    if (unavailable) {
      throw ApiFailure(
        'error.me.confirmationUnavailable',
        statusCode: 409,
        details: const {'code': 'error.me.confirmationUnavailable'},
      );
    }
    if (confirmation == null) {
      throw ApiFailure(
        'error.me.confirmationRequired',
        statusCode: 400,
        details: {'code': 'error.me.confirmationRequired', 'methods': methods!},
      );
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not faked');
}
