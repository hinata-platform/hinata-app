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
/// for it and sends it with the address, which stays editable.
///
/// Nothing here asserts on translated copy: widget tests render raw i18n keys.
void main() {
  Future<List<EmailChangeOutcome?>> open(
    WidgetTester tester,
    AccountCubit cubit, {
    String address = 'new@example.org',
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
    await tester.enterText(find.byType(TextField).first, address);
    await tester.tap(find.text('account.emailModal.send'));
    await tester.pumpAndSettle();
    return outcomes;
  }

  Finder passwordField() => find.byType(TextField).at(1);

  Future<void> send(WidgetTester tester) async {
    await tester.tap(find.text('account.emailModal.send'));
    await tester.pumpAndSettle();
  }

  testWidgets('the password is asked for, focused and sent with the address', (
    tester,
  ) async {
    final account = _Account(methods: 'password');
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    final outcomes = await open(tester, cubit);

    expect(find.text('account.emailModal.confirmPassword'), findsWidgets);
    expect(account.sent.single, (
      address: 'new@example.org',
      confirmation: null,
    ));
    final field = tester.widget<TextField>(passwordField());
    expect(field.focusNode?.hasFocus, isTrue);

    await tester.enterText(passwordField(), 'secret');
    await tester.pump();
    await send(tester);

    expect(account.sent.last, (
      address: 'new@example.org',
      confirmation: const SocialConfirmation.password('secret'),
    ));
    expect(outcomes, [EmailChangeOutcome.sent]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a wrong password is said and the field starts empty', (
    tester,
  ) async {
    final account = _Account(methods: 'password', wrong: true);
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    await open(tester, cubit);

    await tester.enterText(passwordField(), 'wrong');
    await tester.pump();
    await send(tester);

    expect(find.text('error.me.confirmationFailed'), findsOneWidget);
    expect(tester.widget<TextField>(passwordField()).controller?.text, '');
    // Nothing to send until a new answer is typed.
    await send(tester);
    expect(account.sent, hasLength(2));
  });

  testWidgets('a taken address can be corrected without starting over', (
    tester,
  ) async {
    final account = _Account(methods: 'password', taken: {'taken@example.org'});
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    final outcomes = await open(tester, cubit, address: 'taken@example.org');

    await tester.enterText(passwordField(), 'secret');
    await tester.pump();
    await send(tester);
    expect(find.text('error.user.emailInUse'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'free@example.org');
    await tester.enterText(passwordField(), 'secret');
    await tester.pump();
    await send(tester);

    expect(account.sent.last.address, 'free@example.org');
    expect(outcomes, [EmailChangeOutcome.sent]);
  });

  testWidgets('the current address is refused without asking the server', (
    tester,
  ) async {
    final account = _Account(methods: 'password');
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    final me = FakeTintAccountRepository.me(TintPreferences.standard);
    await open(tester, cubit, address: me.email.toUpperCase());

    expect(find.text('account.emailModal.unchanged'), findsOneWidget);
    expect(account.sent, isEmpty);
  });

  testWidgets('an account without a password sends a code', (tester) async {
    final account = _Account(methods: 'totp');
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    final outcomes = await open(tester, cubit);

    expect(find.text('account.emailModal.confirmCode'), findsWidgets);
    final digits = find.descendant(
      of: find.byType(OtpInput),
      matching: find.byType(TextField),
    );
    for (var i = 0; i < 6; i++) {
      await tester.enterText(digits.at(i), '${i + 1}');
    }
    await tester.pump();
    await send(tester);

    expect(
      account.sent.last.confirmation,
      const SocialConfirmation.totp('123456'),
    );
    expect(outcomes, [EmailChangeOutcome.sent]);
  });

  final recoveryField = find.byKey(const ValueKey('recovery-code-field'));

  Finder digits() => find.descendant(
    of: find.byType(OtpInput),
    matching: find.byType(TextField),
  );

  bool focused(WidgetTester tester, Finder field) =>
      tester.widget<TextField>(field).focusNode?.hasFocus ?? false;

  testWidgets('the code entry takes the focus, also after a wrong code', (
    tester,
  ) async {
    final account = _Account(methods: 'totp', wrong: true);
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    await open(tester, cubit);
    expect(focused(tester, digits().first), isTrue);

    for (var i = 0; i < 6; i++) {
      await tester.enterText(digits().at(i), '9');
    }
    await tester.pump();
    await send(tester);

    expect(find.text('error.me.confirmationFailed'), findsOneWidget);
    expect(
      tester
          .widgetList<TextField>(digits())
          .every((f) => (f.controller?.text ?? '').isEmpty),
      isTrue,
    );
    expect(focused(tester, digits().first), isTrue);
  });

  testWidgets(
    'a recovery code is sent in capitals with its dash, once complete',
    (tester) async {
      final account = _Account(methods: 'totp');
      final cubit = AccountCubit(account);
      addTearDown(cubit.close);
      final outcomes = await open(tester, cubit);

      await tester.ensureVisible(find.text('twofa.useRecoveryCode'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('twofa.useRecoveryCode'));
      await tester.pumpAndSettle();
      expect(focused(tester, recoveryField), isTrue);

      await tester.enterText(recoveryField, 'abcde-fgh');
      await tester.pump();
      await send(tester);
      expect(account.sent, hasLength(1), reason: 'incomplete: nothing sent');

      await tester.enterText(recoveryField, ' abcde-fghij ');
      await tester.pump();
      await send(tester);

      expect(
        account.sent.last.confirmation,
        const SocialConfirmation.totp('ABCDE-FGHIJ'),
      );
      expect(outcomes, [EmailChangeOutcome.sent]);
    },
  );

  testWidgets('asked again: the field starts empty and takes the focus', (
    tester,
  ) async {
    final account = _Account(methods: 'password', askAgain: 1);
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    await open(tester, cubit);

    await tester.enterText(passwordField(), 'secret');
    await tester.pump();
    await send(tester);

    expect(find.text('error.me.confirmationRequired'), findsOneWidget);
    expect(tester.widget<TextField>(passwordField()).controller?.text, '');
    expect(focused(tester, passwordField()), isTrue);
  });

  testWidgets('asked again for another method: the new field is focused', (
    tester,
  ) async {
    final account = _Account(
      methods: 'password',
      askAgain: 1,
      methodsAgain: 'totp',
    );
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    await open(tester, cubit);

    await tester.enterText(passwordField(), 'secret');
    await tester.pump();
    await send(tester);

    expect(find.byType(OtpInput), findsOneWidget);
    expect(focused(tester, digits().first), isTrue);
  });

  testWidgets('without a way to confirm, setting a password is offered', (
    tester,
  ) async {
    final account = _Account(unavailable: true);
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    final outcomes = await open(tester, cubit);

    expect(find.text('error.me.confirmationUnavailable'), findsOneWidget);
    await tester.ensureVisible(
      find.text('account.security.social.setPassword'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('account.security.social.setPassword'));
    await tester.pumpAndSettle();

    expect(outcomes, [EmailChangeOutcome.setPassword]);
  });
}

class _Account implements AccountRepository {
  _Account({
    this.methods,
    this.unavailable = false,
    this.wrong = false,
    this.taken = const {},
    this.askAgain = 0,
    this.methodsAgain,
  });

  /// How many answers are met by asking again, as if they did not arrive.
  int askAgain;

  /// The method asked for then; [methods] when null.
  final String? methodsAgain;

  final String? methods;
  final bool unavailable;
  final bool wrong;
  final Set<String> taken;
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
    if (confirmation == null || askAgain-- > 0) {
      throw ApiFailure(
        'error.me.confirmationRequired',
        statusCode: 400,
        details: {
          'code': 'error.me.confirmationRequired',
          'methods': confirmation == null ? methods! : methodsAgain ?? methods!,
        },
      );
    }
    if (wrong) {
      throw ApiFailure(
        'error.me.confirmationFailed',
        statusCode: 403,
        details: const {'code': 'error.me.confirmationFailed'},
      );
    }
    if (taken.contains(newEmail)) {
      throw ApiFailure('error.user.emailInUse', statusCode: 409);
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not faked');
}
