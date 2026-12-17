/// HP-69: the sign-in's second step takes the authenticator's six digits or
/// a recovery code, and Verify waits until either is complete.
///
/// Nothing here asserts on translated copy: widget tests render raw i18n keys.
library;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hinata/core/api/api_client.dart';
import 'package:hinata/core/blocs/app_config_bloc.dart';
import 'package:hinata/core/blocs/auth_bloc.dart';
import 'package:hinata/core/models/core_models.dart';
import 'package:hinata/core/platform/native_social_client.dart';
import 'package:hinata/core/repositories/auth_repository.dart';
import 'package:hinata/core/repositories/meta_repository.dart';
import 'package:hinata/core/repositories/social_repository.dart';
import 'package:hinata/core/storage/app_storage.dart';
import 'package:hinata/features/account/twofa_modals.dart' show OtpInput;
import 'package:hinata/features/auth/login_screen.dart';
import 'package:material_ui/material_ui.dart';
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

  final recoveryField = find.byKey(const ValueKey('recovery-code-field'));

  Future<_Codes> pumpChallenge(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(900, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repository = _Codes();
    final auth = AuthBloc(repository: repository, storage: storage);
    final router = GoRouter(
      routes: [GoRoute(path: '/login', builder: (_, _) => const LoginScreen())],
      initialLocation: '/login',
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<AuthRepository>.value(value: repository),
          RepositoryProvider<AppStorage>.value(value: storage),
          RepositoryProvider<SocialRepository>.value(value: _Unused()),
          RepositoryProvider<NativeSocialClient>.value(value: _UnusedSheets()),
        ],
        child: MultiBlocProvider(
          providers: [
            BlocProvider.value(value: auth),
            BlocProvider<AppConfigBloc>.value(value: _SeededConfig(storage)),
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
    auth.add(const TwoFactorChallenged('mfa-1'));
    await tester.pump();
    await tester.pump();
    return repository;
  }

  bool verifyEnabled(WidgetTester tester) =>
      tester
          .widget<FilledButton>(
            find.ancestor(
              of: find.text('auth.verify'),
              matching: find.byType(FilledButton),
            ),
          )
          .onPressed !=
      null;

  testWidgets('six digits are sent once complete', (tester) async {
    final codes = await pumpChallenge(tester);
    final digits = find.descendant(
      of: find.byType(OtpInput),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(digits.first).focusNode?.hasFocus, isTrue);
    expect(verifyEnabled(tester), isFalse);

    for (var i = 0; i < 6; i++) {
      await tester.enterText(digits.at(i), '${i + 1}');
    }
    await tester.pump();
    expect(verifyEnabled(tester), isTrue);
    await tester.tap(find.text('auth.verify'));
    await tester.pump();

    expect(codes.sent, ['123456']);
  });

  testWidgets('a recovery code is sent in capitals with its dash', (
    tester,
  ) async {
    final codes = await pumpChallenge(tester);

    await tester.tap(find.text('twofa.useRecoveryCode'));
    await tester.pump();
    await tester.pump();
    expect(tester.widget<TextField>(recoveryField).focusNode?.hasFocus, isTrue);

    await tester.enterText(recoveryField, 'abcde-fghi');
    await tester.pump();
    expect(verifyEnabled(tester), isFalse);

    await tester.enterText(recoveryField, ' abcde-fghij ');
    await tester.pump();
    expect(verifyEnabled(tester), isTrue);
    // Enter submits as well.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    expect(codes.sent, ['ABCDE-FGHIJ']);
  });
}

class _Codes extends AuthRepository {
  _Codes() : super(ApiClient(_UnusedStorage()));

  final sent = <String>[];

  @override
  Future<List<SsoProvider>> ssoProviders() async => const [];

  @override
  Future<
    ({String access, String refresh, AuthUser user, SocialLinkResult? link})
  >
  verifyTwoFactor(
    String mfaToken,
    String code, {
    String? linkPledge,
    String? linkVerifier,
  }) async {
    sent.add(code);
    throw ApiFailure('auth.invalidTwoFactorCode', statusCode: 401);
  }
}

class _SeededConfig extends AppConfigBloc {
  _SeededConfig(AppStorage storage)
    : super(repository: _UnusedMeta(), storage: storage) {
    // ignore: invalid_use_of_visible_for_testing_member
    emit(
      const AppConfigState(
        status: AppConfigStatus.ready,
        officialBuild: true,
        meta: ServerMeta(
          serverVersion: '1.0.0',
          minAppVersion: '0.0.0',
          setupCompleted: true,
        ),
      ),
    );
  }
}

class _Unused implements SocialRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not faked');
}

class _UnusedSheets implements NativeSocialClient {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not faked');
}

class _UnusedMeta implements MetaRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _UnusedStorage implements AppStorage {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
