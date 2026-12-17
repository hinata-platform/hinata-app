/// HP-69: linking Apple or Google, turning 2FA off and making new recovery
/// codes take a recovery code as well as the authenticator's six digits,
/// sent as typed (trimmed), and wait until either is complete.
///
/// Nothing here asserts on translated copy: widget tests render raw i18n keys.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/models/social_models.dart';
import 'package:hinata/core/repositories/account_repository.dart';
import 'package:hinata/features/account/account_cubit.dart';
import 'package:hinata/features/account/social_confirm_modal.dart';
import 'package:hinata/features/account/twofa_modals.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final recoveryField = find.byKey(const ValueKey('recovery-code-field'));

  Future<void> open(
    WidgetTester tester,
    Future<void> Function(BuildContext) show,
  ) async {
    tester.view
      ..physicalSize = const Size(900, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        // Raw keys in the square test font are far wider than any
        // translation; half size keeps the management footer, whose buttons
        // stay in a row, from overflowing for test reasons alone.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(0.5)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => show(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> useRecoveryCode(WidgetTester tester, String code) async {
    await tester.tap(find.text('twofa.useRecoveryCode'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(recoveryField).focusNode?.hasFocus, isTrue);
    await tester.enterText(recoveryField, code);
    await tester.pump();
  }

  VoidCallback? action(WidgetTester tester, String label) => tester
      .widget<ButtonStyleButton>(
        find.ancestor(
          of: find.text(label),
          matching: find.bySubtype<ButtonStyleButton>(),
        ),
      )
      .onPressed;

  testWidgets('linking sends a recovery code as the second factor', (
    tester,
  ) async {
    final results = <SocialConfirmation?>[];
    await open(
      tester,
      (context) async => results.add(
        await showSocialConfirm(
          context,
          method: SocialConfirmMethod.totp,
          provider: 'apple',
        ),
      ),
    );
    const go = 'account.security.social.continue';

    await useRecoveryCode(tester, 'abcde-fghi');
    expect(action(tester, go), isNull);

    await tester.enterText(recoveryField, ' abcde-fghij ');
    await tester.pump();
    expect(action(tester, go), isNotNull);
    await tester.tap(find.text(go));
    await tester.pumpAndSettle();

    expect(results, [const SocialConfirmation.totp('abcde-fghij')]);
  });

  testWidgets('turning 2FA off takes a recovery code', (tester) async {
    final account = _TwoFactor();
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    await open(tester, (context) => show2faDisable(context, cubit));
    const off = 'twofa.disableButton';

    expect(action(tester, off), isNull);
    await useRecoveryCode(tester, 'ABCDE-FGHI');
    expect(action(tester, off), isNull);
    await tester.enterText(recoveryField, 'ABCDE-FGHIJ ');
    await tester.pump();
    await tester.tap(find.text(off));
    await tester.pumpAndSettle();

    expect(account.disabledWith, ['ABCDE-FGHIJ']);
  });

  testWidgets('new recovery codes can be made with a recovery code', (
    tester,
  ) async {
    final account = _TwoFactor();
    final cubit = AccountCubit(account);
    addTearDown(cubit.close);
    await open(tester, (context) => show2faManage(context, cubit));

    await useRecoveryCode(tester, 'abcde-fghij');
    // Enter submits as well.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(account.regeneratedWith, ['abcde-fghij']);
  });
}

class _TwoFactor implements AccountRepository {
  final disabledWith = <String>[];
  final regeneratedWith = <String>[];

  @override
  Future<void> disableTotp(String code) async => disabledWith.add(code);

  @override
  Future<List<String>> regenerateRecoveryCodes(String code) async {
    regeneratedWith.add(code);
    return const ['KLMNP-QRSTU'];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not faked');
}
