import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/api/api_client.dart';
import 'package:hinata/core/models/social_models.dart';
import 'package:hinata/core/platform/native_social_client.dart';
import 'package:hinata/core/repositories/social_repository.dart';
import 'package:hinata/features/account/social_links_cubit.dart';
import 'package:hinata/features/account/social_links_section.dart';
import 'package:hinata/features/auth/social/social_link_return.dart';
import 'package:hinata/features/auth/social/social_models.dart';
import 'package:material_ui/material_ui.dart';

/// Account → Security: Apple and Google linked to the account (HP-25, SPEC
/// 6.6), with the confirmation asked before the provider's sheet.
///
/// Nothing here asserts on translated copy: widget tests render raw i18n keys.
void main() {
  late _FakeRepository repo;
  late List<String> launched;
  late int resets;

  setUp(() {
    repo = _FakeRepository();
    launched = [];
    resets = 0;
    socialLinkReturns.value = null;
  });

  Future<SocialLinksCubit> pump(
    WidgetTester tester, {
    SocialRoute route = SocialRoute.native,
    String email = 'ada@example.org',
    bool twoFactorOn = false,
  }) async {
    final cubit = SocialLinksCubit(
      repository: repo,
      client: _FakeClient(),
      serverUrl: () => 'https://server.test',
      routeOf: (_) => route,
      launchBrowser: (provider) async {
        launched.add(provider);
        return true;
      },
    );
    addTearDown(cubit.close);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [DefaultMaterialLocalizations.delegate],
        home: Scaffold(
          body: BlocProvider.value(
            value: cubit..load(),
            child: SocialLinksView(
              accountId: 'acc-1',
              email: email,
              twoFactorOn: twoFactorOn,
              onPasswordReset: () => resets++,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  Future<void> letToastsGo(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  }

  testWidgets('a linked provider says since when and offers to let go; the '
      'other offers a link', (tester) async {
    // Room for the raw key under the title; a long hint folds behind an "i".
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    repo.status = SocialLinks(
      links: [SocialLink(provider: 'apple', linkedAt: DateTime.utc(2026, 12))],
      offered: const ['apple', 'google'],
    );
    await pump(tester);

    expect(
      find.textContaining('account.security.social.apple'),
      findsOneWidget,
    );
    expect(
      find.textContaining('account.security.social.linkedSince'),
      findsOneWidget,
    );
    expect(find.text('account.security.social.unlink'), findsOneWidget);
    expect(
      find.textContaining('account.security.social.google'),
      findsOneWidget,
    );
    expect(find.text('account.security.social.link'), findsOneWidget);
    expect(find.text('account.security.social.relayEmail'), findsNothing);
  });

  testWidgets('an Apple relay address is explained', (tester) async {
    repo.status = SocialLinks(
      links: [SocialLink(provider: 'apple', linkedAt: DateTime.utc(2026, 12))],
      offered: const ['apple'],
    );
    await pump(tester, email: 'x1y2@PrivateRelay.AppleID.com');

    expect(find.text('account.security.social.relayEmail'), findsOneWidget);
  });

  testWidgets('a server offering only Google shows nothing', (tester) async {
    repo.status = const SocialLinks(offered: ['google']);
    await pump(tester);

    expect(find.textContaining('account.security.social.google'), findsNothing);
    expect(find.byType(Divider), findsNothing);
  });

  testWidgets('a link no longer offered can still be let go of', (
    tester,
  ) async {
    repo.status = SocialLinks(
      links: [SocialLink(provider: 'google', linkedAt: DateTime.utc(2026, 12))],
    );
    await pump(tester);

    expect(
      find.textContaining('account.security.social.google'),
      findsOneWidget,
    );
    expect(find.text('account.security.social.unlink'), findsOneWidget);
    expect(find.text('account.security.social.link'), findsNothing);
  });

  testWidgets('a native link asks for the password first and sends it with '
      'the proof', (tester) async {
    repo.status = const SocialLinks(offered: ['apple']);
    repo.answer = SocialLinks(
      links: [SocialLink(provider: 'apple', linkedAt: DateTime.utc(2026, 12))],
      offered: const ['apple'],
    );
    await pump(tester);

    await tester.tap(find.text('account.security.social.link'));
    await tester.pumpAndSettle();
    expect(
      find.text('account.security.social.confirmPassword'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), 'secret');
    await tester.pump();
    await tester.tap(find.text('account.security.social.continue'));
    await tester.pumpAndSettle();

    expect(repo.linked.single.$1, 'apple');
    expect(repo.linked.single.$3, const SocialConfirmation.password('secret'));
    expect(find.text('account.security.social.linkedToast'), findsOneWidget);
    await letToastsGo(tester);
  });

  testWidgets('cancelling the confirmation opens no sheet', (tester) async {
    repo.status = const SocialLinks(offered: ['apple']);
    await pump(tester);

    await tester.tap(find.text('account.security.social.link'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('common.cancel'));
    await tester.pumpAndSettle();

    expect(repo.nonces, 0);
    expect(repo.linked, isEmpty);
  });

  testWidgets('without a password, the authenticator confirms', (tester) async {
    repo.status = const SocialLinks(passwordSet: false, offered: ['apple']);
    await pump(tester, twoFactorOn: true);

    await tester.tap(find.text('account.security.social.link'));
    await tester.pumpAndSettle();

    expect(find.text('account.security.social.confirmCode'), findsOneWidget);
    await tester.tap(find.text('common.cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('with nothing to confirm with, it offers to set a password '
      'instead of opening anything', (tester) async {
    repo.status = const SocialLinks(passwordSet: false, offered: ['apple']);
    await pump(tester);

    // Said in the card, where it stays, with the way out beside it.
    expect(find.text('account.security.social.noConfirmation'), findsOneWidget);
    await tester.tap(find.text('account.security.social.setPassword'));
    expect(resets, 1);

    await tester.tap(find.text('account.security.social.link'));
    await tester.pumpAndSettle();

    expect(find.text('account.security.social.confirmTitle'), findsNothing);
    expect(
      find.text('account.security.social.noConfirmation'),
      findsNWidgets(2),
    );
    await letToastsGo(tester);
  });

  testWidgets('the browser path starts without asking; the way back asks and '
      'completes', (tester) async {
    repo.status = const SocialLinks(offered: ['apple', 'google']);
    repo.answer = SocialLinks(
      links: [SocialLink(provider: 'google', linkedAt: DateTime.utc(2026, 12))],
      offered: const ['apple', 'google'],
    );
    await pump(tester, route: SocialRoute.browser);

    await tester.tap(find.text('account.security.social.link').last);
    await tester.pumpAndSettle();
    expect(launched, ['google']);
    expect(find.text('account.security.social.confirmPassword'), findsNothing);

    socialLinkReturns.value = const SocialLinkReturn(
      code: 'c-1',
      verifier: 'v-1',
      account: 'acc-1',
    );
    await tester.pumpAndSettle();
    expect(
      find.text('account.security.social.confirmPassword'),
      findsOneWidget,
    );

    await tester.enterText(find.byType(TextField), 'secret');
    await tester.pump();
    await tester.tap(find.text('account.security.social.continue'));
    await tester.pumpAndSettle();

    expect(repo.completed.single, (
      'c-1',
      'v-1',
      const SocialConfirmation.password('secret'),
    ));
    expect(socialLinkReturns.value, isNull);
    await letToastsGo(tester);
  });

  testWidgets('a way back started by another account is dropped', (
    tester,
  ) async {
    repo.status = const SocialLinks(offered: ['apple'], passwordSet: true);
    socialLinkReturns.value = const SocialLinkReturn(
      code: 'c-1',
      verifier: 'v-1',
      account: 'someone-else',
    );
    await pump(tester);
    await tester.pumpAndSettle();

    expect(socialLinkReturns.value, isNull);
    expect(find.text('account.security.social.confirmPassword'), findsNothing);
    expect(repo.completed, isEmpty);
  });

  testWidgets('a failed way back of another account is not shown', (
    tester,
  ) async {
    repo.status = const SocialLinks(offered: ['apple'], passwordSet: true);
    socialLinkReturns.value = const SocialLinkReturn(
      error: 'socialFailed',
      account: 'someone-else',
    );
    await pump(tester);
    await tester.pumpAndSettle();

    expect(socialLinkReturns.value, isNull);
    expect(find.text('auth.social.errors.socialFailed'), findsNothing);
  });

  testWidgets('a way back that names no account says it did not go through', (
    tester,
  ) async {
    repo.status = const SocialLinks(offered: ['apple'], passwordSet: true);
    socialLinkReturns.value = const SocialLinkReturn(
      code: 'c-1',
      verifier: 'v-1',
    );
    await pump(tester);
    await tester.pumpAndSettle();

    expect(find.text('auth.ssoExchangeFailed'), findsOneWidget);
    expect(find.text('account.security.social.confirmPassword'), findsNothing);
    expect(repo.completed, isEmpty);
    await letToastsGo(tester);
  });

  testWidgets('a cancelled way back says nothing', (tester) async {
    repo.status = const SocialLinks(offered: ['apple']);
    socialLinkReturns.value = const SocialLinkReturn(error: 'cancelled');
    await pump(tester);

    expect(socialLinkReturns.value, isNull);
    expect(find.byType(SnackBar), findsNothing);
    expect(repo.completed, isEmpty);
  });

  testWidgets('letting go is confirmed in a dialog, without a password', (
    tester,
  ) async {
    repo.status = SocialLinks(
      links: [SocialLink(provider: 'apple', linkedAt: DateTime.utc(2026, 12))],
      offered: const ['apple'],
    );
    repo.answer = const SocialLinks(offered: ['apple']);
    await pump(tester);

    await tester.tap(find.text('account.security.social.unlink'));
    await tester.pumpAndSettle();
    expect(find.text('account.security.social.unlinkBody'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.text('account.security.social.unlink').last);
    await tester.pumpAndSettle();

    expect(repo.unlinked, ['apple']);
    expect(find.text('account.security.social.unlinkedToast'), findsOneWidget);
    await letToastsGo(tester);
  });

  testWidgets('the last way in is explained in the server\'s words', (
    tester,
  ) async {
    repo.status = SocialLinks(
      links: [SocialLink(provider: 'apple', linkedAt: DateTime.utc(2026, 12))],
      passwordSet: false,
      offered: const ['apple'],
    );
    repo.unlinkFailure = ApiFailure(
      'error.social.lastWayIn',
      statusCode: 409,
      details: const {'code': 'error.social.lastWayIn'},
    );
    await pump(tester);

    await tester.tap(find.text('account.security.social.unlink'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('account.security.social.unlink').last);
    await tester.pumpAndSettle();

    expect(find.text('error.social.lastWayIn'), findsOneWidget);
    await letToastsGo(tester);
  });
}

class _FakeRepository implements SocialRepository {
  SocialLinks status = const SocialLinks();
  SocialLinks answer = const SocialLinks();
  ApiFailure? unlinkFailure;
  int nonces = 0;
  final linked = <(String, NativeCredential, SocialConfirmation?)>[];
  final completed = <(String, String, SocialConfirmation?)>[];
  final unlinked = <String>[];

  @override
  Future<String> nonce(String provider) async {
    nonces++;
    return 'raw-1';
  }

  @override
  Future<SocialLinks> links() async => status;

  @override
  Future<SocialLinks> linkNative(
    String provider,
    NativeCredential credential,
    SocialConfirmation? confirmation,
  ) async {
    linked.add((provider, credential, confirmation));
    return answer;
  }

  @override
  Future<SocialLinks> completeLink(
    String code,
    String verifier,
    SocialConfirmation? confirmation,
  ) async {
    completed.add((code, verifier, confirmation));
    return answer;
  }

  @override
  Future<SocialLinks> unlink(String provider) async {
    if (unlinkFailure != null) throw unlinkFailure!;
    unlinked.add(provider);
    return answer;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not faked');
}

class _FakeClient implements NativeSocialClient {
  @override
  Future<NativeSheetResult> apple(String boundNonce) async =>
      const NativeSheetResult(idToken: 'apple.id', authorizationCode: 'c');

  @override
  Future<NativeSheetResult> google(String boundNonce) async =>
      const NativeSheetResult(idToken: 'google.id');
}
