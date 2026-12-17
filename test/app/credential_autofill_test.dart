/// Saved credentials reach the sign-in form even though the system takes the
/// foreground to hand them over.
///
/// Picking a keychain entry on iOS asks for Face ID first, and a password
/// manager on Android shows its own biometric prompt. Both make the app
/// inactive, and the credentials arrive afterwards as one
/// `TextInputClient.updateEditingStateWithTag` message on the focused field's
/// text input connection. Flutter drops that message when no connection is
/// open. The app used to unfocus every field on `inactive` (to silence a UIKit
/// layout warning), which closed the connection just before the credentials
/// came: both fields stayed empty however often Face ID succeeded.
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hinata/core/api/api_client.dart';
import 'package:hinata/core/blocs/app_config_bloc.dart';
import 'package:hinata/core/blocs/auth_bloc.dart';
import 'package:hinata/core/models/core_models.dart';
import 'package:hinata/core/repositories/auth_repository.dart';
import 'package:hinata/core/repositories/meta_repository.dart';
import 'package:hinata/core/storage/app_storage.dart';
import 'package:hinata/features/auth/login_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppStorage storage;
  late AuthBloc lastAuth;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'server_url': 'https://server.test',
    });
    FlutterSecureStorage.setMockInitialValues({});
    storage = AppStorage(
      await SharedPreferences.getInstance(),
      const FlutterSecureStorage(),
    );
  });

  Future<void> pumpLogin(
    WidgetTester tester, {
    bool dropFocusWhenInactive = false,
  }) async {
    tester.view
      ..physicalSize = const Size(900, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = _FakeAuthRepository();
    final auth = AuthBloc(repository: repository, storage: storage);
    lastAuth = auth;
    final config = AppConfigBloc(repository: _UnusedMeta(), storage: storage);
    final router = GoRouter(
      routes: [GoRoute(path: '/login', builder: (_, _) => const LoginScreen())],
      initialLocation: '/login',
    );
    addTearDown(router.dispose);
    Widget app = MultiRepositoryProvider(
      providers: [
        RepositoryProvider<AuthRepository>.value(value: repository),
        RepositoryProvider<AppStorage>.value(value: storage),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider.value(value: auth),
          BlocProvider.value(value: config),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          // i18n keys in the square test font are far wider than real copy.
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(0.5)),
            child: child!,
          ),
        ),
      ),
    );
    if (dropFocusWhenInactive) app = _DropsFocusWhenInactive(child: app);
    await tester.pumpWidget(app);
    await tester.pump();
  }

  /// Focuses the identifier, lets the system take the foreground, and hands
  /// over a saved credential the way iOS and Android do once Face ID or the
  /// password manager's prompt is through.
  Future<void> autofillThroughSystemPrompt(WidgetTester tester) async {
    await tester.tap(find.byType(TextFormField).first);
    await tester.pump();

    final setClient = tester.testTextInput.log.lastWhere(
      (call) => call.method == 'TextInput.setClient',
    );
    final clientId = (setClient.arguments as List)[0] as int;
    final fields =
        ((setClient.arguments as List)[1] as Map)['fields'] as List<Object?>;
    String tagFor(String hint) =>
        fields
                .cast<Map<Object?, Object?>>()
                .map((f) => f['autofill']! as Map<Object?, Object?>)
                .firstWhere(
                  (a) => (a['hints']! as List).contains(hint),
                )['uniqueIdentifier']!
            as String;

    // Face ID / the password manager's prompt.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();

    Map<String, Object> value(String text) => {
      'text': text,
      'selectionBase': text.length,
      'selectionExtent': text.length,
      'composingBase': -1,
      'composingExtent': -1,
    };
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.textInput.name,
      SystemChannels.textInput.codec.encodeMethodCall(
        MethodCall('TextInputClient.updateEditingStateWithTag', [
          clientId,
          {
            tagFor(AutofillHints.username): value('hinata'),
            tagFor(AutofillHints.password): value('s3cret-passphrase'),
          },
        ]),
      ),
      (_) {},
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
  }

  List<String> fieldTexts(WidgetTester tester) => tester
      .widgetList<EditableText>(find.byType(EditableText))
      .map((e) => e.controller.text)
      .toList();

  // Pins the sign-in screen itself: nothing in it may drop focus or remount
  // the fields while the app is inactive. The app root's handler is not part
  // of this tree; the guard below and
  // integration_test/credential_autofill_test.dart (the whole app) cover it.
  testWidgets(
    'a saved credential fills both fields after the system prompt',
    (tester) async {
      await pumpLogin(tester);
      await autofillThroughSystemPrompt(tester);

      expect(fieldTexts(tester), ['hinata', 's3cret-passphrase']);
      await tester.pump(const Duration(seconds: 1));
      // A filled field never shows its label over its own text.
      expect(
        tester
            .widgetList<InputDecorator>(find.byType(InputDecorator))
            .map((d) => d.isEmpty)
            .toList(),
        [false, false],
      );
    },
    // The two platforms where Flutter itself keeps focus while inactive.
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  testWidgets('dropping focus while inactive loses the credential', (
    tester,
  ) async {
    // The old behaviour, kept as a control: proves the test above would catch
    // it coming back.
    await pumpLogin(tester, dropFocusWhenInactive: true);
    await autofillThroughSystemPrompt(tester);

    expect(fieldTexts(tester), ['', '']);
  });

  group('saving the credential', () {
    List<bool> saves(WidgetTester tester) => tester.testTextInput.log
        .where((call) => call.method == 'TextInput.finishAutofillContext')
        .map((call) => call.arguments as bool)
        .toList();

    Future<void> signIn(WidgetTester tester, String password) async {
      await tester.enterText(find.byType(TextFormField).first, 'hinata');
      await tester.enterText(find.byType(TextFormField).at(1), password);
      await tester.tap(find.byType(FilledButton).first);
      await tester.pump();
      await tester.pump();
    }

    testWidgets('is offered once the server accepted the password', (
      tester,
    ) async {
      await pumpLogin(tester);
      await signIn(tester, 'correct-passphrase');

      expect(saves(tester), contains(true));
    });

    testWidgets('is offered on a sign-in without a second factor', (
      tester,
    ) async {
      await pumpLogin(tester);
      await signIn(tester, 'direct-passphrase');

      expect(saves(tester), contains(true));
    });

    testWidgets('is never offered for a single sign-on', (tester) async {
      await pumpLogin(tester);
      // Typed but never sent; the sign-in then comes through the browser.
      await tester.enterText(find.byType(TextFormField).first, 'hinata');
      await tester.enterText(find.byType(TextFormField).at(1), 'half-typed');
      lastAuth.add(const SsoTokensReceived('access', 'refresh'));
      await tester.pump();
      await tester.pump();

      expect(lastAuth.state.status, AuthStatus.authenticated);
      expect(saves(tester), isNot(contains(true)));
    });

    testWidgets('is never offered for a refused password', (tester) async {
      await pumpLogin(tester);
      await signIn(tester, 'mistyped');

      expect(saves(tester), isNot(contains(true)));
      // Leaving the screen afterwards discards it instead of saving it.
      await tester.pumpWidget(const SizedBox());
      expect(saves(tester), isNot(contains(true)));
    });
  });

  testWidgets('the password can be shown and hidden again', (tester) async {
    await pumpLogin(tester);
    EditableText password() =>
        tester.widget<EditableText>(find.byType(EditableText).at(1));
    await tester.enterText(find.byType(TextFormField).at(1), 'pasted-secret');
    expect(password().obscureText, isTrue);

    await tester.tap(find.byTooltip('auth.showPassword'));
    await tester.pump();
    expect(password().obscureText, isFalse);
    // Revealing keeps what was typed and the hint the keychain fills by.
    expect(password().controller.text, 'pasted-secret');
    expect(password().autofillHints, [AutofillHints.password]);

    await tester.tap(find.byTooltip('auth.hidePassword'));
    await tester.pump();
    expect(password().obscureText, isTrue);
  });

  test('no lifecycle handler in the app drops focus', () {
    // A heuristic: it reads the bodies of every didChangeAppLifecycleState and
    // AppLifecycleListener(...) in lib/ and rejects what would end the focused
    // field's text input connection. A handler calling into a helper elsewhere
    // is not followed; the integration test covers the real app root.
    final forbidden = RegExp(
      r'\.unfocus\(|requestFocus\(FocusNode\(\)\)|TextInput\.hide|clearClient',
    );
    final offenders = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final source = file.readAsStringSync();
      for (final body in _lifecycleBodies(source)) {
        if (forbidden.hasMatch(body)) offenders.add(file.path);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'A lifecycle handler ends the focused field\'s input connection: '
          'saved credentials could no longer be filled (see this test file).',
    );
  });
}

/// The bodies of the lifecycle handlers in [source]: each
/// `didChangeAppLifecycleState` method body and each `AppLifecycleListener(`
/// argument list, found by matching brackets.
Iterable<String> _lifecycleBodies(String source) sync* {
  String balanced(int from, String open, String close) {
    var depth = 0;
    for (var i = from; i < source.length; i++) {
      if (source[i] == open) depth++;
      if (source[i] == close && --depth == 0) {
        return source.substring(from, i + 1);
      }
    }
    return source.substring(from);
  }

  for (final m in RegExp(
    r'void\s+didChangeAppLifecycleState\(',
  ).allMatches(source)) {
    final brace = source.indexOf('{', m.end);
    if (brace >= 0) yield balanced(brace, '{', '}');
  }
  for (final m in RegExp(r'AppLifecycleListener\(').allMatches(source)) {
    yield balanced(m.end - 1, '(', ')');
  }
}

/// What lib/app.dart did until the fix.
class _DropsFocusWhenInactive extends StatefulWidget {
  const _DropsFocusWhenInactive({required this.child});

  final Widget child;

  @override
  State<_DropsFocusWhenInactive> createState() =>
      _DropsFocusWhenInactiveState();
}

class _DropsFocusWhenInactiveState extends State<_DropsFocusWhenInactive>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _FakeAuthRepository extends AuthRepository {
  _FakeAuthRepository() : super(ApiClient(_UnusedStorage()));

  @override
  Future<List<SsoProvider>> ssoProviders() async => const [];

  @override
  Future<AuthUser> me() async => _user;

  /// Accepts two passwords, one asking for a second factor and one signing in
  /// straight away; refuses every other.
  @override
  Future<LoginResult> login(
    String identifier,
    String password, {
    String? linkPledge,
    String? linkVerifier,
  }) async {
    if (password == 'correct-passphrase') return LoginResult.twoFactor('mfa');
    if (password == 'direct-passphrase') {
      return LoginResult.tokens(
        access: 'access',
        refresh: 'refresh',
        user: _user,
      );
    }
    throw ApiFailure('errors.invalidCredentials', statusCode: 401);
  }
}

const _user = AuthUser(
  id: 'u1',
  email: 'hinata@example.test',
  username: 'hinata',
  displayName: 'Hinata',
  roles: {},
);

class _UnusedMeta implements MetaRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _UnusedStorage implements AppStorage {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
