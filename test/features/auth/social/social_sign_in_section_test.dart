import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hinata/core/api/api_client.dart';
import 'package:hinata/core/blocs/auth_bloc.dart';
import 'package:hinata/core/models/core_models.dart';
import 'package:hinata/core/models/social_models.dart';
import 'package:hinata/core/platform/native_social_client.dart';
import 'package:hinata/core/repositories/social_repository.dart';
import 'package:hinata/features/auth/social/social_buttons.dart';
import 'package:hinata/features/auth/social/social_models.dart';
import 'package:hinata/features/auth/social/social_sign_in_cubit.dart';
import 'package:hinata/features/auth/social/social_sign_in_section.dart';
import 'package:material_ui/material_ui.dart';

/// The Apple and Google buttons on the sign-in screens (HP-25): what a tap
/// starts, and where its outcome goes.
///
/// Nothing here asserts on translated copy: widget tests render raw i18n keys.
void main() {
  late _FakeRepository repo;
  late _RecordingAuth auth;
  late List<(String, String?)> launched;

  setUp(() {
    repo = _FakeRepository();
    auth = _RecordingAuth();
    launched = [];
  });

  Future<void> pump(
    WidgetTester tester, {
    SocialRoute route = SocialRoute.native,
    SocialButtonTitle title = SocialButtonTitle.signIn,
    String? invite,
    bool enabled = true,
    List<String> providers = const ['apple'],
  }) async {
    final cubit = SocialSignInCubit(
      repository: repo,
      client: _FakeClient(),
      serverUrl: () => 'https://server.test',
      routeOf: (_) => route,
      launchBrowser: (provider, {invite}) async {
        launched.add((provider, invite));
        return true;
      },
    );
    addTearDown(cubit.close);
    addTearDown(auth.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BlocProvider<AuthBloc>.value(
            value: auth,
            child: BlocProvider.value(
              value: cubit,
              child: SocialSignInButtons(
                providers: providers,
                title: title,
                invite: invite,
                enabled: enabled,
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('the button names its title as a button', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, title: SocialButtonTitle.signUp);

    expect(
      tester.getSemantics(find.byType(FilledButton)),
      matchesSemantics(
        label: 'auth.social.apple.signUp',
        isButton: true,
        isEnabled: true,
        hasEnabledState: true,
        isFocusable: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('a native sign-in hands the tokens to the auth bloc', (
    tester,
  ) async {
    await pump(tester, invite: 'inv-1');

    await tester.tap(find.byType(SocialSignInButton));
    await tester.pumpAndSettle();

    expect(repo.invites, ['inv-1']);
    expect(auth.events.single, isA<SsoTokensReceived>());
  });

  testWidgets('a second factor goes to the auth bloc as a challenge', (
    tester,
  ) async {
    repo.result = LoginResult.twoFactor('mfa-1');
    await pump(tester);

    await tester.tap(find.byType(SocialSignInButton));
    await tester.pumpAndSettle();

    final event = auth.events.single as TwoFactorChallenged;
    expect(event.mfaToken, 'mfa-1');
  });

  for (final twoFactor in [false, true]) {
    testWidgets('from registration a sign-in goes on to '
        '${twoFactor ? 'the second factor' : 'the app'}', (tester) async {
      if (twoFactor) repo.result = LoginResult.twoFactor('mfa-2');
      final cubit = SocialSignInCubit(
        repository: repo,
        client: _FakeClient(),
        serverUrl: () => 'https://server.test',
        routeOf: (_) => SocialRoute.native,
        launchBrowser: (provider, {invite}) async => true,
      );
      addTearDown(cubit.close);
      addTearDown(auth.close);
      final router = GoRouter(
        initialLocation: '/register',
        routes: [
          GoRoute(
            path: '/register',
            builder: (_, _) => Scaffold(
              body: BlocProvider<AuthBloc>.value(
                value: auth,
                child: BlocProvider.value(
                  value: cubit,
                  child: const SocialSignInButtons(
                    providers: ['apple'],
                    title: SocialButtonTitle.signUp,
                  ),
                ),
              ),
            ),
          ),
          GoRoute(path: '/dashboard', builder: (_, _) => const Text('home')),
          GoRoute(path: '/login', builder: (_, _) => const Text('login')),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));

      await tester.tap(find.byType(SocialSignInButton));
      await tester.pumpAndSettle();

      expect(
        router.routerDelegate.currentConfiguration.uri.path,
        twoFactor ? '/login' : '/dashboard',
      );
    });
  }

  testWidgets('a refusal is a toast, not a sign-in', (tester) async {
    repo.failure = ApiFailure('sentence:refused', statusCode: 400);
    await pump(tester);

    await tester.tap(find.byType(SocialSignInButton));
    await tester.pumpAndSettle();

    expect(auth.events, isEmpty);
    expect(find.text('sentence:refused'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('the browser path carries the invitation', (tester) async {
    await pump(tester, route: SocialRoute.browser, invite: 'inv-2');

    await tester.tap(find.byType(SocialSignInButton));
    await tester.pumpAndSettle();

    expect(launched, [('apple', 'inv-2')]);
    expect(auth.events, isEmpty);
  });

  testWidgets('while another sign-in runs, the button does nothing', (
    tester,
  ) async {
    await pump(tester, enabled: false);

    await tester.tap(find.byType(SocialSignInButton));
    await tester.pumpAndSettle();

    expect(repo.invites, isEmpty);
    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);
  });

  testWidgets('Apple comes first, Google second with its own "G"', (
    tester,
  ) async {
    await pump(tester, providers: const ['apple', 'google']);

    final buttons = tester
        .widgetList<SocialSignInButton>(find.byType(SocialSignInButton))
        .map((b) => b.provider);
    expect(buttons, ['apple', 'google']);
    final logo = tester.widget<Image>(find.byType(Image));
    expect((logo.image as AssetImage).assetName, googleLogoAsset);
    expect(logo.excludeFromSemantics, isTrue);
  });

  testWidgets('the Google button signs in through the Google sheet', (
    tester,
  ) async {
    await pump(tester, providers: const ['google']);

    await tester.tap(find.byType(SocialSignInButton));
    await tester.pumpAndSettle();

    expect(repo.providers, ['google']);
    expect(auth.events.single, isA<SsoTokensReceived>());
  });

  for (final dark in [false, true]) {
    testWidgets('the Google button wears Google\'s ${dark ? 'dark' : 'light'} '
        'colours', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            brightness: dark ? Brightness.dark : Brightness.light,
          ),
          home: Scaffold(
            body: SocialSignInButton(
              provider: 'google',
              title: SocialButtonTitle.signIn,
              onPressed: () {},
            ),
          ),
        ),
      );

      final style = tester
          .widget<FilledButton>(find.byType(FilledButton))
          .style!;
      expect(
        style.backgroundColor!.resolve({}),
        dark ? const Color(0xFF131314) : const Color(0xFFFFFFFF),
      );
      expect(
        style.side!.resolve({})!.color,
        dark ? const Color(0xFF8E918F) : const Color(0xFF747775),
      );
      expect(
        tester
            .widget<Text>(find.text('auth.social.google.signIn'))
            .style!
            .color,
        dark ? const Color(0xFFE3E3E3) : const Color(0xFF1F1F1F),
      );
    });
  }

  testWidgets('the button grows with the text instead of clipping it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(320, 640),
          textScaler: TextScaler.linear(2),
        ),
        child: MaterialApp(
          home: Scaffold(
            body: SocialSignInButton(
              provider: 'apple',
              title: SocialButtonTitle.continueWith,
              onPressed: () {},
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byType(FilledButton)).height,
      greaterThanOrEqualTo(52),
    );
  });
}

class _RecordingAuth extends Bloc<AuthEvent, AuthState> implements AuthBloc {
  _RecordingAuth() : super(const AuthState()) {
    on<AuthEvent>((event, _) => events.add(event));
  }

  final events = <AuthEvent>[];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not faked');
}

class _FakeRepository implements SocialRepository {
  LoginResult? result;
  ApiFailure? failure;
  final invites = <String?>[];
  final providers = <String>[];

  @override
  Future<String> nonce(String provider) async => 'raw-1';

  @override
  Future<LoginResult> signInNative(
    String provider,
    NativeCredential credential, {
    String? invite,
    String? linkChallenge,
  }) async {
    invites.add(invite);
    providers.add(provider);
    if (failure != null) throw failure!;
    return result ??
        LoginResult.tokens(
          access: 'a',
          refresh: 'r',
          user: const AuthUser(
            id: 'u1',
            email: 'ada@example.org',
            username: 'ada',
            displayName: 'Ada',
            roles: {'MEMBER'},
          ),
        );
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
