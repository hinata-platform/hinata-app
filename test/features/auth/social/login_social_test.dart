/// The sign-in screen with and without Apple and Google (HP-25): the buttons
/// sit under the "or" divider when the server offers them, and a server that
/// offers neither shows the screen exactly as before.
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
import 'package:hinata/features/auth/login_screen.dart';
import 'package:hinata/features/auth/social/social_buttons.dart';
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

  Future<void> pumpLogin(
    WidgetTester tester, {
    required List<String> social,
  }) async {
    tester.view
      ..physicalSize = const Size(900, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repository = _NoSsoRepository();
    final auth = AuthBloc(repository: repository, storage: storage);
    final config = _SeededConfig(storage, social);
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
          RepositoryProvider<SocialRepository>.value(value: _NoSocial()),
          RepositoryProvider<NativeSocialClient>.value(value: _NoSheets()),
        ],
        child: MultiBlocProvider(
          providers: [
            BlocProvider.value(value: auth),
            BlocProvider<AppConfigBloc>.value(value: config),
          ],
          // Raw i18n keys in the square test font are far wider than any
          // translation; half size keeps the fixed-width card from overflowing
          // for test reasons alone.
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
  }

  testWidgets('offered: Apple and Google sit under the "or" divider', (
    tester,
  ) async {
    await pumpLogin(tester, social: const ['apple', 'google']);

    final providers = tester
        .widgetList<SocialSignInButton>(find.byType(SocialSignInButton))
        .map((b) => b.provider)
        .toList();
    expect(providers, isNotEmpty);
    expect(providers.first, 'apple');
    expect(find.text('auth.or'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('auth.or')).dy,
      lessThan(tester.getTopLeft(find.byType(SocialSignInButton).first).dy),
    );
  });

  testWidgets('not offered: no buttons and no divider, as before', (
    tester,
  ) async {
    await pumpLogin(tester, social: const []);

    expect(find.byType(SocialSignInButton), findsNothing);
    expect(find.text('auth.or'), findsNothing);
  });
}

/// A config bloc that already knows the server, with [social] offered.
class _SeededConfig extends AppConfigBloc {
  _SeededConfig(AppStorage storage, List<String> social)
    : super(repository: _UnusedMeta(), storage: storage) {
    // ignore: invalid_use_of_visible_for_testing_member
    emit(
      AppConfigState(
        status: AppConfigStatus.ready,
        officialBuild: true,
        meta: ServerMeta(
          serverVersion: '1.0.0',
          minAppVersion: '0.0.0',
          setupCompleted: true,
          socialProviders: social,
        ),
      ),
    );
  }
}

class _NoSsoRepository extends AuthRepository {
  _NoSsoRepository() : super(ApiClient(_UnusedStorage()));

  @override
  Future<List<SsoProvider>> ssoProviders() async => const [];
}

class _NoSocial implements SocialRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not faked');
}

class _NoSheets implements NativeSocialClient {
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
