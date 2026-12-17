/// HP-69: a reset link proves the mailbox, not the second factor. When the
/// server asks for the authenticator's code, the screen asks for it (or a
/// recovery code) and sends it with the same new password; a wrong one starts
/// the code entry empty and focused.
///
/// Nothing here asserts on translated copy: widget tests render raw i18n keys.
library;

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
import 'package:hinata/core/repositories/meta_repository.dart';
import 'package:hinata/core/storage/app_storage.dart';
import 'package:hinata/features/account/twofa_modals.dart' show OtpInput;
import 'package:hinata/features/auth/reset_password_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  });

  Future<_Resets> pumpReset(WidgetTester tester, _Resets repository) async {
    tester.view
      ..physicalSize = const Size(900, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final auth = AuthBloc(repository: repository, storage: storage);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/reset',
          builder: (_, _) => const ResetPasswordScreen(token: 'u1.secret'),
        ),
        GoRoute(path: '/dashboard', builder: (_, _) => const Text('dashboard')),
      ],
      initialLocation: '/reset',
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<AuthRepository>.value(value: repository),
          RepositoryProvider<AppStorage>.value(value: storage),
        ],
        child: MultiBlocProvider(
          providers: [
            BlocProvider.value(value: auth),
            BlocProvider<AppConfigBloc>.value(value: _FixedConfig(storage)),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(0.5)),
              child: child!,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    return repository;
  }

  Future<void> submit(WidgetTester tester) async {
    await tester.tap(find.text('reset.updatePassword'));
    await tester.pump();
    await tester.pump();
  }

  Future<void> typePassword(WidgetTester tester) async {
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'a brand new long password');
    await tester.enterText(fields.at(1), 'a brand new long password');
  }

  Future<void> typeCode(WidgetTester tester, String code) async {
    final digits = find.descendant(
      of: find.byType(OtpInput),
      matching: find.byType(TextField),
    );
    for (var i = 0; i < code.length; i++) {
      await tester.enterText(digits.at(i), code[i]);
    }
    await tester.pump();
  }

  testWidgets('the code is asked for and sent with the same password', (
    tester,
  ) async {
    final resets = await pumpReset(tester, _Resets(wrongFirst: false));
    await typePassword(tester);
    await submit(tester);

    expect(find.text('reset.codePrompt'), findsOneWidget);
    expect(find.byType(OtpInput), findsOneWidget);
    expect(resets.codes, [null]);

    await typeCode(tester, '123456');
    await submit(tester);

    expect(resets.codes, [null, '123456']);
    expect(resets.passwords.toSet(), {'a brand new long password'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('a wrong code is said and the entry starts empty', (
    tester,
  ) async {
    final resets = await pumpReset(tester, _Resets(wrongFirst: true));
    await typePassword(tester);
    await submit(tester);
    await typeCode(tester, '000000');
    await submit(tester);

    expect(find.text('error.me.passwordResetCodeInvalid'), findsOneWidget);
    final empty = tester
        .widgetList<TextField>(
          find.descendant(
            of: find.byType(OtpInput),
            matching: find.byType(TextField),
          ),
        )
        .every((f) => (f.controller?.text ?? '').isEmpty);
    expect(empty, isTrue);
    expect(resets.codes, [null, '000000']);
  });

  final recoveryField = find.byKey(const ValueKey('recovery-code-field'));

  bool focused(WidgetTester tester, Finder field) =>
      tester.widget<TextField>(field).focusNode?.hasFocus ?? false;

  Finder firstDigit() => find
      .descendant(of: find.byType(OtpInput), matching: find.byType(TextField))
      .first;

  bool updateEnabled(WidgetTester tester) =>
      tester
          .widget<FilledButton>(
            find.ancestor(
              of: find.text('reset.updatePassword'),
              matching: find.byType(FilledButton),
            ),
          )
          .onPressed !=
      null;

  testWidgets('the code entry takes the focus, also after a wrong code', (
    tester,
  ) async {
    await pumpReset(tester, _Resets(wrongFirst: true));
    await typePassword(tester);
    await submit(tester);
    await tester.pump();
    expect(focused(tester, firstDigit()), isTrue);

    await typeCode(tester, '000000');
    await submit(tester);
    await tester.pump();
    expect(focused(tester, firstDigit()), isTrue);
  });

  testWidgets(
    'a recovery code is sent in capitals with its dash, once complete',
    (tester) async {
      final resets = await pumpReset(tester, _Resets(wrongFirst: false));
      await typePassword(tester);
      await submit(tester);
      expect(updateEnabled(tester), isFalse);

      await tester.tap(find.text('twofa.useRecoveryCode'));
      await tester.pump();
      await tester.pump();
      expect(focused(tester, recoveryField), isTrue);

      await tester.enterText(recoveryField, 'abcde-fghi');
      await tester.pump();
      expect(updateEnabled(tester), isFalse);

      await tester.enterText(recoveryField, ' abcde-fghij ');
      await tester.pump();
      expect(updateEnabled(tester), isTrue);
      await submit(tester);

      expect(resets.codes, [null, 'ABCDE-FGHIJ']);
    },
  );

  testWidgets('after a wrong recovery code it stays empty and focused', (
    tester,
  ) async {
    final resets = await pumpReset(tester, _Resets(wrongFirst: true));
    await typePassword(tester);
    await submit(tester);
    await tester.tap(find.text('twofa.useRecoveryCode'));
    await tester.pump();
    await tester.enterText(recoveryField, 'ABCDE-FGHIJ');
    await tester.pump();
    await submit(tester);
    await tester.pump();

    expect(resets.codes, [null, 'ABCDE-FGHIJ']);
    expect(find.text('error.me.passwordResetCodeInvalid'), findsOneWidget);
    expect(tester.widget<TextField>(recoveryField).controller?.text, '');
    expect(focused(tester, recoveryField), isTrue);
    expect(updateEnabled(tester), isFalse);
  });

  testWidgets('a reply the app cannot read does not keep it spinning', (
    tester,
  ) async {
    await pumpReset(tester, _Resets(wrongFirst: false, garbled: true));
    await typePassword(tester);
    await submit(tester);

    expect(find.text('errors.unexpected'), findsOneWidget);
    expect(find.text('reset.updatePassword'), findsOneWidget);
  });
}

class _Resets extends AuthRepository {
  _Resets({required this.wrongFirst, this.garbled = false})
    : super(ApiClient(_UnusedStorage()));

  final bool wrongFirst;
  final bool garbled;
  final codes = <String?>[];
  final passwords = <String>[];

  @override
  Future<({String access, String refresh})> acceptPasswordReset(
    String token,
    String password, {
    String? code,
  }) async {
    codes.add(code);
    passwords.add(password);
    if (garbled) throw TypeError();
    if (code == null) {
      throw ApiFailure(
        'error.me.passwordResetCodeRequired',
        statusCode: 400,
        details: const {'code': 'error.me.passwordResetCodeRequired'},
      );
    }
    if (wrongFirst) {
      throw ApiFailure(
        'error.me.passwordResetCodeInvalid',
        statusCode: 403,
        details: const {'code': 'error.me.passwordResetCodeInvalid'},
      );
    }
    // Never reaches the bloc in these tests: the dashboard route is enough.
    throw ApiFailure('done', statusCode: 418);
  }
}

class _FixedConfig extends AppConfigBloc {
  _FixedConfig(AppStorage storage)
    : _fixed = const AppConfigState(
        meta: ServerMeta(
          serverVersion: '1.0.0',
          minAppVersion: '1.0.0',
          setupCompleted: true,
          localAuthEnabled: true,
        ),
      ),
      super(repository: _UnusedMeta(), storage: storage);

  final AppConfigState _fixed;

  @override
  AppConfigState get state => _fixed;

  @override
  void add(AppConfigEvent event) {}
}

class _UnusedMeta implements MetaRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _UnusedStorage implements AppStorage {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
