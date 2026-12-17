/// Linking Apple or Google from the sign-in (HP-71): the sign-in screen says
/// which provider the next password sign-in links, and the person can sign in
/// without it. A pledge in its own address offers nothing.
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

  Future<AuthBloc> pumpLogin(WidgetTester tester, String location) async {
    tester.view
      ..physicalSize = const Size(900, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final repository = _NoSsoRepository();
    final auth = AuthBloc(repository: repository, storage: storage);
    final config = _SeededConfig(storage, const ['apple', 'google']);
    final router = GoRouter(
      routes: [GoRoute(path: '/login', builder: (_, _) => const LoginScreen())],
      initialLocation: location,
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
    await tester.pump(const Duration(milliseconds: 400));
    return auth;
  }

  const link = PendingSocialLink(
    provider: 'google',
    pledge: 'p-1',
    verifier: 'v-1',
    origin: 'https://server.test',
  );

  testWidgets('a pledge in the sign-in address offers nothing', (tester) async {
    final auth = await pumpLogin(
      tester,
      '/login?ssoError=ssoAccountNotLinked&linkPledge=p-1&linkProvider=google',
    );

    expect(find.text('auth.social.link.message'), findsNothing);
    expect(auth.state.pendingLink, isNull);
  });

  testWidgets('the pending link names its provider', (tester) async {
    final auth = await pumpLogin(tester, '/login');
    auth.add(const SocialLinkPledged(link));
    await tester.pump();
    await tester.pump();

    expect(find.text('auth.social.link.pending'), findsOneWidget);
    expect(auth.state.pendingLink, link);
  });

  testWidgets('signing in without the link drops it', (tester) async {
    final auth = await pumpLogin(tester, '/login');
    auth.add(const SocialLinkPledged(link));
    await tester.pump();
    await tester.pump();

    await tester.tap(find.text('auth.social.link.skip'));
    await tester.pump();

    expect(auth.state.pendingLink, isNull);
    expect(find.text('auth.social.link.pending'), findsNothing);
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
