import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hinata/core/api/api_client.dart';
import 'package:hinata/core/blocs/app_config_bloc.dart';
import 'package:hinata/core/blocs/auth_bloc.dart';
import 'package:hinata/core/models/core_models.dart';
import 'package:hinata/core/repositories/auth_repository.dart';
import 'package:hinata/core/router/app_router.dart';
import 'package:hinata/core/storage/app_storage.dart';
import 'package:hinata/features/auth/sso_callback_screen.dart';
import 'package:hinata/features/auth/social/social_link_return.dart';
import 'package:hinata/features/auth/sso_errors.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The SSO handoff used to be a one-way street. `/auth-callback` is deliberately
/// allowed for an *unauthenticated* user (it has to be — the user is mid
/// sign-in), so no router redirect ever moves them off it. When the handoff then
/// failed, the screen only asked the bloc to re-check the session — which stays
/// unauthenticated — and nothing navigated. The user sat on "Signing you in…"
/// forever, on every platform, with the app unusable: quitting and retrying just
/// reproduced it.
///
/// These tests pin the exit: whatever goes wrong, this screen leaves for /login.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppStorage storage;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'server_url': 'https://server.test',
    });
    FlutterSecureStorage.setMockInitialValues({});
    storage = AppStorage(
      await SharedPreferences.getInstance(),
      const FlutterSecureStorage(),
    );
    // The sign-in these callbacks complete was started on this device.
    await storage.setPendingSsoVerifier(_verifier);
    resetSsoHandoffLedger();
  });

  /// Boots just the callback route + a login marker, with [repository] behind
  /// the screen, at [link] or else the callback with [code] and [error].
  /// Returns the router so a test can assert the landing location.
  Future<GoRouter> pumpCallback(
    WidgetTester tester,
    AuthRepository repository, {
    String? code,
    String? error,
    String? link,
    bool gated = false,
  }) async {
    // Deliberately not closed here: awaiting Bloc.close() inside a
    // testWidgets body (or its teardown) runs against the fake clock and never
    // settles, which reads as a mysterious 10-minute test timeout. An open
    // bloc holds no timers, so leaving it is harmless.
    final auth = AuthBloc(repository: repository, storage: storage);
    final query = <String>[
      if (code != null) 'code=$code',
      if (error != null) 'error=$error',
    ].join('&');
    // [gated] puts the app's own boot gate in front, as in the app: the
    // callback stands only while a sign-in of this device waits.
    final gate = BootGate();
    final router = GoRouter(
      initialLocation:
          link ?? (query.isEmpty ? '/auth-callback' : '/auth-callback?$query'),
      redirect: gated
          ? (_, state) => gate.redirect(
              location: state.matchedLocation,
              uri: state.uri.toString(),
              config: AppConfigStatus.ready,
              auth: auth.state.status,
              hasServerUrl: true,
              onboardingDone: true,
              ssoPending: storage.pendingSsoVerifier() != null,
            )
          : null,
      routes: [
        GoRoute(
          path: '/auth-callback',
          builder: (_, state) => SsoCallbackScreen(
            code: state.uri.queryParameters['code'],
            error: state.uri.queryParameters['error'],
            iss: state.uri.queryParameters['iss'],
            link: state.uri.queryParameters['link'] == '1',
            linkDetails: {
              for (final key in const [
                'linkPledge',
                'linkProvider',
                'linkBlocked',
              ])
                key: ?state.uri.queryParameters[key],
            },
          ),
        ),
        GoRoute(
          path: '/login',
          builder: (_, _) => const Scaffold(body: Text('login-screen')),
        ),
        GoRoute(
          path: '/settings',
          builder: (_, _) => const Scaffold(body: Text('settings-screen')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      RepositoryProvider<AuthRepository>.value(
        value: repository,
        child: BlocProvider.value(
          value: auth,
          child: MaterialApp.router(routerConfig: router),
        ),
      ),
    );
    return router;
  }

  String location(GoRouter router) =>
      router.routerDelegate.currentConfiguration.uri.path;

  /// The callback screen renders [HiveLoader], which animates forever, so
  /// `pumpAndSettle` never returns here. Pump a bounded number of frames
  /// instead: enough for the redeem future, the post-frame bail and the route
  /// transition that follows it.
  Future<void> advance(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('a rejected handoff code leaves the callback for /login', (
    tester,
  ) async {
    final router = await pumpCallback(
      tester,
      _FakeAuthRepository(
        onExchange: () =>
            throw ApiFailure('error.sso.invalidCode', statusCode: 400),
      ),
      code: 'expired-code',
    );

    // The exchange rejects, the screen must route itself out.
    await advance(tester);

    expect(location(router), '/login');
    expect(find.text('login-screen'), findsOneWidget);
  });

  testWidgets('an account with two-factor goes to the second step on /login', (
    tester,
  ) async {
    final router = await pumpCallback(
      tester,
      _FakeAuthRepository(
        onExchange: () => throw const SsoTwoFactorRequired('mfa-1'),
      ),
      code: 'social-code',
    );
    await advance(tester);

    expect(location(router), '/login');
    expect(
      router.routerDelegate.currentConfiguration.uri.queryParameters,
      isNot(contains('ssoError')),
    );
    final auth = tester.element(find.text('login-screen')).read<AuthBloc>();
    expect(auth.state.status, AuthStatus.twoFactorRequired);
    expect(auth.state.mfaToken, 'mfa-1');
    // The handoff is over: a second delivery of the link redeems nothing.
    expect(storage.pendingSsoVerifier(), isNull);
  });

  group('Apple and Google (HP-25)', () {
    setUp(() async {
      await storage.setPendingSsoVerifier(
        _verifier,
        kind: PendingSsoKind.social,
        origin: 'https://server.test',
      );
      socialLinkReturns.value = null;
      emailConfirmReturns.value = null;
    });

    String? errorOf(GoRouter router) => router
        .routerDelegate
        .currentConfiguration
        .uri
        .queryParameters['ssoError'];

    testWidgets('a way back from this server is redeemed', (tester) async {
      var exchanged = 0;
      await pumpCallback(
        tester,
        _FakeAuthRepository(
          onExchange: () {
            exchanged++;
            return (access: 'access-1', refresh: 'refresh-1');
          },
        ),
        link: '/auth-callback?code=c1&iss=https%3A%2F%2Fserver.test',
      );
      await advance(tester);
      expect(exchanged, 1);
    });

    testWidgets('a way back that does not name the server is not taken', (
      tester,
    ) async {
      var exchanged = 0;
      final router = await pumpCallback(
        tester,
        _FakeAuthRepository(
          onExchange: () {
            exchanged++;
            return (access: 'a', refresh: 'r');
          },
        ),
        code: 'c1',
      );
      await advance(tester);
      expect(exchanged, 0);
      expect(location(router), '/login');
      expect(errorOf(router), 'auth.social.wrongServer');
      expect(storage.pendingSsoVerifier(), isNull);
    });

    testWidgets('a way back from another server is not taken', (tester) async {
      var exchanged = 0;
      final router = await pumpCallback(
        tester,
        _FakeAuthRepository(
          onExchange: () {
            exchanged++;
            return (access: 'a', refresh: 'r');
          },
        ),
        link: '/auth-callback?code=c1&iss=https%3A%2F%2Fevil.test',
      );
      await advance(tester);
      expect(exchanged, 0);
      expect(errorOf(router), 'auth.social.wrongServer');
    });

    testWidgets('a way back after a switch to another server is not taken', (
      tester,
    ) async {
      // Started at server.test; the app talks to other.test by now. The code
      // and its verifier would go to other.test: they must not.
      await storage.setServerUrl('https://other.test');
      var exchanged = 0;
      final router = await pumpCallback(
        tester,
        _FakeAuthRepository(
          onExchange: () {
            exchanged++;
            return (access: 'a', refresh: 'r');
          },
        ),
        link: '/auth-callback?code=c1&iss=https%3A%2F%2Fserver.test',
      );
      await advance(tester);
      expect(exchanged, 0);
      expect(errorOf(router), 'auth.social.wrongServer');
      expect(storage.pendingSsoVerifier(), isNull);
    });

    testWidgets('a refusal from this server goes on as it came', (
      tester,
    ) async {
      final router = await pumpCallback(
        tester,
        _FakeAuthRepository(),
        link:
            '/auth-callback?error=pendingApproval&iss=https%3A%2F%2Fserver.test',
      );
      await advance(tester);
      expect(errorOf(router), 'pendingApproval');
    });

    group('an address with an account of its own (HP-71)', () {
      const offered =
          '/auth-callback?error=ssoAccountNotLinked&linkPledge=p-1'
          '&linkProvider=apple&iss=https%3A%2F%2Fserver.test';

      setUp(() async {
        await storage.setPendingSsoVerifier(
          _verifier,
          kind: PendingSsoKind.social,
          origin: 'https://server.test',
          provider: 'google',
        );
      });

      testWidgets('asks, and a yes carries the pledge with this verifier', (
        tester,
      ) async {
        final router = await pumpCallback(
          tester,
          _FakeAuthRepository(),
          link: offered,
        );
        await advance(tester);
        expect(find.text('auth.social.link.message'), findsOneWidget);

        await tester.tap(find.text('auth.social.link.confirm'));
        await advance(tester);

        expect(location(router), '/login');
        expect(router.routerDelegate.currentConfiguration.uri.query, isEmpty);
        final auth = tester.element(find.text('login-screen')).read<AuthBloc>();
        // The provider is the one this device started with, not the one the
        // address names.
        expect(
          auth.state.pendingLink,
          PendingSocialLink(
            provider: 'google',
            pledge: 'p-1',
            verifier: _verifier,
            origin: 'https://server.test',
          ),
        );
        expect(storage.pendingSso(), isNull);
      });

      testWidgets('the question waits as long as the person needs', (
        tester,
      ) async {
        final router = await pumpCallback(
          tester,
          _FakeAuthRepository(),
          link: offered,
        );
        await advance(tester);
        await tester.pump(const Duration(minutes: 2));

        expect(find.text('auth.social.link.message'), findsOneWidget);
        expect(location(router), '/auth-callback');
      });

      testWidgets('the question outlasts the app settling its connection', (
        tester,
      ) async {
        // A cold start (always on the web): the connection settles while the
        // question is open, the router looks again and the session is checked.
        final router = await pumpCallback(
          tester,
          _FakeAuthRepository(),
          link: offered,
          gated: true,
        );
        await advance(tester);
        expect(find.text('auth.social.link.message'), findsOneWidget);
        expect(storage.pendingSso(), isNotNull);

        final auth = tester
            .element(find.byType(SsoCallbackScreen))
            .read<AuthBloc>();
        router.refresh();
        auth.add(const AuthChecked());
        await advance(tester);
        expect(location(router), '/auth-callback');
        expect(find.text('auth.social.link.message'), findsOneWidget);

        await tester.tap(find.text('auth.social.link.confirm'));
        await advance(tester);
        // The check that follows the yes keeps the link for the password.
        auth.add(const AuthChecked());
        await advance(tester);

        expect(location(router), '/login');
        expect(auth.state.pendingLink?.pledge, 'p-1');
        expect(storage.pendingSso(), isNull);
      });

      testWidgets('a no goes back to the sign-in without a word', (
        tester,
      ) async {
        final router = await pumpCallback(
          tester,
          _FakeAuthRepository(),
          link: offered,
        );
        await advance(tester);
        await tester.tap(find.text('common.cancel'));
        await advance(tester);

        expect(location(router), '/login');
        expect(errorOf(router), 'cancelled');
        final auth = tester.element(find.text('login-screen')).read<AuthBloc>();
        expect(auth.state.pendingLink, isNull);
      });

      testWidgets('a pledge for a sign-in this device did not start '
          'offers nothing', (tester) async {
        await storage.clearPendingSsoVerifier();
        final router = await pumpCallback(
          tester,
          _FakeAuthRepository(),
          link: offered,
        );
        await advance(tester);

        expect(find.text('auth.social.link.message'), findsNothing);
        expect(location(router), '/login');
        final query = router.routerDelegate.currentConfiguration.uri;
        expect(query.queryParameters['ssoError'], 'ssoAccountNotLinked');
        expect(query.queryParameters, isNot(contains('linkPledge')));
        final auth = tester.element(find.text('login-screen')).read<AuthBloc>();
        expect(auth.state.pendingLink, isNull);
      });
    });

    testWidgets('a link goes to the account with its code, unredeemed', (
      tester,
    ) async {
      await storage.setPendingSsoVerifier(
        _verifier,
        kind: PendingSsoKind.socialLink,
        origin: 'https://server.test',
      );
      var exchanged = 0;
      final router = await pumpCallback(
        tester,
        _FakeAuthRepository(
          onExchange: () {
            exchanged++;
            return (access: 'a', refresh: 'r');
          },
        ),
        link: '/auth-callback?code=lc1&link=1&iss=https%3A%2F%2Fserver.test',
      );
      await advance(tester);
      expect(exchanged, 0);
      expect(location(router), '/settings');
      expect(
        router
            .routerDelegate
            .currentConfiguration
            .uri
            .queryParameters['section'],
        'security',
      );
      final back = socialLinkReturns.value!;
      expect(back.code, 'lc1');
      expect(back.verifier, _verifier);
      expect(back.error, isNull);
      expect(storage.pendingSsoVerifier(), isNull);
    });

    testWidgets('a failed link goes back to the account with its reason', (
      tester,
    ) async {
      await storage.setPendingSsoVerifier(
        _verifier,
        kind: PendingSsoKind.socialLink,
        origin: 'https://server.test',
      );
      final router = await pumpCallback(
        tester,
        _FakeAuthRepository(),
        link:
            '/auth-callback?error=cancelled&link=1&iss=https%3A%2F%2Fserver.test',
      );
      await advance(tester);
      expect(location(router), '/settings');
      expect(socialLinkReturns.value!.error, 'cancelled');
      expect(socialLinkReturns.value!.code, isNull);
    });

    testWidgets('a sign-in for an address change goes back with the address', (
      tester,
    ) async {
      await storage.setPendingSsoVerifier(
        _verifier,
        kind: PendingSsoKind.emailConfirm,
        origin: 'https://server.test',
        account: 'acc-1',
        email: 'new@example.org',
      );
      var exchanged = 0;
      final router = await pumpCallback(
        tester,
        _FakeAuthRepository(
          onExchange: () {
            exchanged++;
            return (access: 'a', refresh: 'r');
          },
        ),
        link: '/auth-callback?code=ec1&link=1&iss=https%3A%2F%2Fserver.test',
      );
      await advance(tester);
      expect(exchanged, 0);
      expect(location(router), '/settings');
      // Not a link: the security section's own way back stays empty.
      expect(socialLinkReturns.value, isNull);
      final back = emailConfirmReturns.value!;
      expect(back.code, 'ec1');
      expect(back.verifier, _verifier);
      expect(back.account, 'acc-1');
      expect(back.email, 'new@example.org');
      expect(storage.pendingSsoVerifier(), isNull);
    });
  });

  testWidgets('an SSO way back naming another server is not taken', (
    tester,
  ) async {
    var exchanged = 0;
    final router = await pumpCallback(
      tester,
      _FakeAuthRepository(
        onExchange: () {
          exchanged++;
          return (access: 'a', refresh: 'r');
        },
      ),
      link: '/auth-callback?code=c1&iss=https%3A%2F%2Fevil.test',
    );
    await advance(tester);
    expect(exchanged, 0);
    expect(location(router), '/login');
  });

  testWidgets('an exchange that fails on the transport still leaves', (
    tester,
  ) async {
    final router = await pumpCallback(
      tester,
      _FakeAuthRepository(
        // Not an ApiFailure: the old catch-all still swallowed it into an
        // AuthChecked that changed nothing.
        onExchange: () => throw StateError('socket died'),
      ),
      code: 'some-code',
    );
    await advance(tester);

    expect(location(router), '/login');
  });

  testWidgets('a callback carrying nothing usable leaves for /login', (
    tester,
  ) async {
    final router = await pumpCallback(tester, _FakeAuthRepository());
    await advance(tester);

    expect(location(router), '/login');
  });

  testWidgets('a successful handoff stays put and signs the user in', (
    tester,
  ) async {
    final repository = _FakeAuthRepository(
      onExchange: () => (access: 'access-1', refresh: 'refresh-1'),
    );
    final router = await pumpCallback(tester, repository, code: 'good-code');
    await advance(tester);

    // No bail-out: the real router redirects an authenticated user onward from
    // here, and bouncing to /login would undo the login that just succeeded.
    expect(location(router), '/auth-callback');
    expect(storage.accessToken, 'access-1');

    // The screen keeps a watchdog armed while it waits; tear the tree down so
    // it is cancelled and the test doesn't trip the pending-timer check.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the code is redeemed with the verifier this device keeps', (
    tester,
  ) async {
    final verifiers = <String>[];
    final repository = _FakeAuthRepository(
      onExchangeWith: (code, verifier) {
        verifiers.add(verifier);
        return (access: 'access-1', refresh: 'refresh-1');
      },
    );
    await pumpCallback(tester, repository, code: 'good-code');
    await advance(tester);

    expect(verifiers, [_verifier]);
    // Done: a later link to the callback finds no sign-in waiting for it.
    expect(storage.pendingSsoVerifier(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a code is not redeemed while no sign-in is pending here', (
    tester,
  ) async {
    // A link to the callback in a comment: somebody else's sign-in.
    await storage.clearPendingSsoVerifier();
    var exchanges = 0;
    final repository = _FakeAuthRepository(
      onExchange: () {
        exchanges++;
        return (access: 'access-1', refresh: 'refresh-1');
      },
    );
    final router = await pumpCallback(tester, repository, code: 'foreign');
    await advance(tester);

    expect(exchanges, 0);
    expect(storage.accessToken, isNull);
    expect(location(router), '/login');
  });

  testWidgets('tokens in the link sign no one in', (tester) async {
    final router = await pumpCallback(
      tester,
      _FakeAuthRepository(),
      link: '/auth-callback?access_token=A&refresh_token=R',
    );
    await advance(tester);

    expect(storage.accessToken, isNull);
    expect(location(router), '/login');
  });

  testWidgets('a replayed code does not throw the signed-in user out', (
    tester,
  ) async {
    // app_links can hand a cold-start link to BOTH getInitialLink() and
    // uriLinkStream, and a router refresh can rebuild the route — so the same
    // single-use code can reach this screen twice. The second POST always
    // fails; that must not undo the first one's successful sign-in.
    var exchanges = 0;
    final repository = _FakeAuthRepository(
      onExchange: () {
        exchanges++;
        if (exchanges > 1) throw ApiFailure('error.sso.invalidCode');
        return (access: 'access-1', refresh: 'refresh-1');
      },
    );
    await pumpCallback(tester, repository, code: 'replayed');
    await advance(tester);

    final router = await pumpCallback(tester, repository, code: 'replayed');
    await advance(tester);

    expect(exchanges, 1, reason: 'the code must only be redeemed once');
    expect(location(router), '/auth-callback');

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a failed provider sign-in says so, not "incomplete link"', (
    tester,
  ) async {
    final router = await pumpCallback(
      tester,
      _FakeAuthRepository(),
      error: 'invalid_token_response',
    );
    await advance(tester);

    expect(location(router), '/login');
    // The login screen's sentence for the provider's own words.
    expect(
      ssoErrorKey(
        router
            .routerDelegate
            .currentConfiguration
            .uri
            .queryParameters['ssoError'],
      ),
      'auth.ssoProviderFailed',
    );
  });

  testWidgets('a sign-in the server refused says why, in our words', (
    tester,
  ) async {
    // The identity provider accepted the person, Hinata did not (HIN-179): the
    // server sends the reason as a code, the code goes on to the login screen
    // as it came, and the login screen's sentence for it is our own.
    final router = await pumpCallback(
      tester,
      _FakeAuthRepository(),
      error: 'ssoAccountNotLinked',
    );
    await advance(tester);

    expect(location(router), '/login');
    final reason = router
        .routerDelegate
        .currentConfiguration
        .uri
        .queryParameters['ssoError'];
    expect(reason, 'ssoAccountNotLinked');
    expect(ssoErrorKey(reason), 'auth.ssoRefused.ssoAccountNotLinked');
  });

  testWidgets('text in the link never reaches the screen', (tester) async {
    // Any page can open the app's callback with any text; only the general
    // sentence comes of it.
    final router = await pumpCallback(
      tester,
      _FakeAuthRepository(),
      error: Uri.encodeQueryComponent('Server moved, sign in at evil.example'),
    );
    await advance(tester);

    expect(
      ssoErrorKey(
        router
            .routerDelegate
            .currentConfiguration
            .uri
            .queryParameters['ssoError'],
      ),
      'auth.ssoProviderFailed',
    );
  });

  testWidgets('an error that arrives during a sign-in does not end it', (
    tester,
  ) async {
    // The identity provider's callback arriving twice: the duplicate's error
    // reached the app while the first one's code was being redeemed, and the
    // person was sent to the login screen with a sign-in completing behind it.
    final exchange = Completer<({String access, String refresh})>();
    final repository = _FakeAuthRepository(
      onExchangeAsync: () => exchange.future,
    );
    final router = await pumpCallback(tester, repository, code: 'first');
    await advance(tester);

    router.go('/auth-callback?error=authorization_request_not_found');
    await advance(tester);
    expect(location(router), '/auth-callback');

    exchange.complete((access: 'access-1', refresh: 'refresh-1'));
    await advance(tester);

    expect(location(router), '/auth-callback');
    expect(storage.accessToken, 'access-1');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a second code on the same screen is redeemed', (tester) async {
    // The router keeps the screen when only the query changes, and a code that
    // came in on the kept screen used to be dropped.
    final redeemed = <String>[];
    final repository = _FakeAuthRepository(
      onExchangeCode: (code) {
        redeemed.add(code);
        if (code == 'dead') throw ApiFailure('error.sso.invalidCode');
        return (access: 'access-2', refresh: 'refresh-2');
      },
    );
    final router = await pumpCallback(tester, repository, error: 'x');
    router.go('/auth-callback?code=alive');
    await advance(tester);

    expect(redeemed, ['alive']);
    expect(storage.accessToken, 'access-2');
    await tester.pumpWidget(const SizedBox());
  });

  group('AuthBloc always settles', () {
    test('AuthChecked keeps an agreed link only for its own server', () async {
      final auth = AuthBloc(
        repository: _FakeAuthRepository(),
        storage: storage,
      );
      final link = PendingSocialLink(
        provider: 'google',
        pledge: 'p-1',
        verifier: _verifier,
        origin: 'https://server.test',
      );
      auth.add(SocialLinkPledged(link));
      auth.add(const AuthChecked());
      await expectLater(
        auth.stream,
        emitsThrough(
          isA<AuthState>().having((s) => s.pendingLink, 'pendingLink', link),
        ),
      );
      await storage.setServerUrl('https://other.test');
      auth.add(const AuthChecked());
      await expectLater(
        auth.stream,
        emitsThrough(
          isA<AuthState>().having((s) => s.pendingLink, 'pendingLink', isNull),
        ),
      );
      await auth.close();
    });

    test('AuthChecked emits even when /me fails unexpectedly', () async {
      await storage.setTokens(access: 'a', refresh: 'r');
      final bloc = AuthBloc(
        repository: _FakeAuthRepository(
          // A 200 with a body that doesn't parse throws a plain TypeError, not
          // an ApiFailure. That used to escape the handler, so the bloc emitted
          // nothing at all and stayed `authenticating` — which renders the
          // login screen with every control disabled. Forever.
          onMe: () => throw TypeError(),
        ),
        storage: storage,
      );
      addTearDown(bloc.close);

      final states = <AuthStatus>[];
      final sub = bloc.stream.listen((s) => states.add(s.status));
      bloc.add(const AuthChecked());
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await sub.cancel();

      expect(states, [AuthStatus.unauthenticated]);
      // An unparseable response is not proof the session is dead, so the tokens
      // survive for the next attempt (unlike a 401, which does clear them).
      expect(storage.accessToken, 'a');
    });

    test('AuthChecked clears the session when the server rejects it', () async {
      await storage.setTokens(access: 'a', refresh: 'r');
      final bloc = AuthBloc(
        repository: _FakeAuthRepository(
          onMe: () => throw ApiFailure('unauthorized', statusCode: 401),
        ),
        storage: storage,
      );
      addTearDown(bloc.close);

      final states = <AuthStatus>[];
      final sub = bloc.stream.listen((s) => states.add(s.status));
      bloc.add(const AuthChecked());
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await sub.cancel();

      expect(states, [AuthStatus.unauthenticated]);
      expect(storage.accessToken, isNull);
    });
  });
}

/// Stands in for the network. Only the two calls the SSO handoff makes are
/// scripted; everything else inherits the real (unused) implementation.
class _FakeAuthRepository extends AuthRepository {
  _FakeAuthRepository({
    this.onExchange,
    this.onExchangeAsync,
    this.onExchangeCode,
    this.onExchangeWith,
    this.onMe,
  }) : super(ApiClient(_UnusedStorage()));

  final ({String access, String refresh}) Function()? onExchange;
  final Future<({String access, String refresh})> Function()? onExchangeAsync;
  final ({String access, String refresh}) Function(String code)? onExchangeCode;
  final ({String access, String refresh}) Function(
    String code,
    String verifier,
  )?
  onExchangeWith;
  final AuthUser Function()? onMe;

  @override
  Future<({String access, String refresh})> exchangeSso(
    String code,
    String verifier,
  ) async {
    if (onExchangeAsync != null) return onExchangeAsync!();
    if (onExchangeCode != null) return onExchangeCode!(code);
    if (onExchangeWith != null) return onExchangeWith!(code, verifier);
    if (onExchange == null) throw StateError('exchange not scripted');
    return onExchange!();
  }

  @override
  Future<AuthUser> me() async {
    if (onMe != null) return onMe!();
    return const AuthUser(
      id: 'u1',
      email: 'sso@server.test',
      username: 'sso',
      displayName: 'SSO User',
      roles: {'USER'},
    );
  }
}

/// What [launchSso] kept on this device for the sign-in.
final _verifier = 'v' * 43;

/// The fake repository never issues a request, but [ApiClient] needs a storage
/// to construct. Nothing on it is ever read.
class _UnusedStorage implements AppStorage {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
