import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/api/api_client.dart';
import 'package:hinata/core/blocs/auth_bloc.dart';
import 'package:hinata/core/models/core_models.dart';
import 'package:hinata/core/repositories/auth_repository.dart';
import 'package:hinata/core/storage/app_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Linking Apple or Google from the sign-in (HP-71): the pledge rides along
/// with the password sign-in, into the second step where there is one, and
/// survives a wrong password.
void main() {
  late AppStorage storage;
  late _Repository repo;

  const link = PendingSocialLink(
    provider: 'google',
    pledge: 'p-1',
    verifier: 'v-1',
    origin: 'https://server.test',
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'server_url': 'https://server.test',
    });
    FlutterSecureStorage.setMockInitialValues({});
    storage = AppStorage(
      await SharedPreferences.getInstance(),
      const FlutterSecureStorage(),
    );
    repo = _Repository();
  });

  blocTest<AuthBloc, AuthState>(
    'the password sign-in carries the pledge and says what came of it',
    build: () => AuthBloc(repository: repo, storage: storage),
    act: (bloc) => bloc
      ..add(const SocialLinkPledged(link))
      ..add(const LoginSubmitted('ada', 'right')),
    expect: () => [
      const AuthState(status: AuthStatus.unauthenticated, pendingLink: link),
      const AuthState(status: AuthStatus.authenticating, pendingLink: link),
      const AuthState(
        status: AuthStatus.authenticated,
        user: _ada,
        linkResult: SocialLinkResult(provider: 'google'),
      ),
    ],
    verify: (_) {
      expect(repo.loginPledges, ['p-1']);
      expect(repo.loginVerifiers, ['v-1']);
    },
  );

  blocTest<AuthBloc, AuthState>(
    'a link offered by another server is not carried to this one',
    build: () => AuthBloc(repository: repo, storage: storage),
    act: (bloc) => bloc
      ..add(
        const SocialLinkPledged(
          PendingSocialLink(
            provider: 'google',
            pledge: 'p-1',
            verifier: 'v-1',
            origin: 'https://other.test',
          ),
        ),
      )
      ..add(const LoginSubmitted('ada', 'right')),
    skip: 1,
    expect: () => [
      const AuthState(status: AuthStatus.authenticating),
      const AuthState(status: AuthStatus.authenticated, user: _ada),
    ],
    verify: (_) => expect(repo.loginPledges, [null]),
  );

  blocTest<AuthBloc, AuthState>(
    'a wrong password keeps the pledge for the next try',
    build: () => AuthBloc(repository: repo, storage: storage),
    act: (bloc) => bloc
      ..add(const SocialLinkPledged(link))
      ..add(const LoginSubmitted('ada', 'wrong')),
    skip: 2,
    expect: () => [
      const AuthState(
        status: AuthStatus.unauthenticated,
        pendingLink: link,
        errorKey: 'auth.invalidCredentials',
      ),
    ],
  );

  blocTest<AuthBloc, AuthState>(
    'with two-factor the second step carries the pledge',
    build: () => AuthBloc(repository: repo, storage: storage),
    act: (bloc) async {
      bloc
        ..add(const SocialLinkPledged(link))
        ..add(const LoginSubmitted('ada', 'two-factor'));
      await Future<void>.delayed(Duration.zero);
      bloc.add(const TwoFactorSubmitted('123456'));
    },
    skip: 2,
    expect: () => [
      const AuthState(
        status: AuthStatus.twoFactorRequired,
        mfaToken: 'mfa-1',
        pendingLink: link,
      ),
      const AuthState(
        status: AuthStatus.authenticating,
        mfaToken: 'mfa-1',
        pendingLink: link,
      ),
      const AuthState(
        status: AuthStatus.authenticated,
        user: _ada,
        linkResult: SocialLinkResult(refused: 'expired', provider: 'google'),
      ),
    ],
    verify: (_) {
      expect(repo.loginPledges, ['p-1']);
      expect(repo.secondStepPledges, ['p-1']);
      expect(repo.secondStepVerifiers, ['v-1']);
    },
  );

  blocTest<AuthBloc, AuthState>(
    'a dismissed link is not carried',
    build: () => AuthBloc(repository: repo, storage: storage),
    act: (bloc) => bloc
      ..add(const SocialLinkPledged(link))
      ..add(const SocialLinkDismissed())
      ..add(const LoginSubmitted('ada', 'right')),
    skip: 2,
    expect: () => [
      const AuthState(status: AuthStatus.authenticating),
      const AuthState(status: AuthStatus.authenticated, user: _ada),
    ],
    verify: (_) => expect(repo.loginPledges, [null]),
  );
}

const _ada = AuthUser(
  id: 'u1',
  email: 'ada@example.org',
  username: 'ada',
  displayName: 'Ada',
  roles: {'MEMBER'},
);

class _Repository implements AuthRepository {
  final loginPledges = <String?>[];
  final secondStepPledges = <String?>[];
  final loginVerifiers = <String?>[];
  final secondStepVerifiers = <String?>[];

  @override
  Future<LoginResult> login(
    String identifier,
    String password, {
    String? linkPledge,
    String? linkVerifier,
  }) async {
    loginPledges.add(linkPledge);
    loginVerifiers.add(linkVerifier);
    if (password == 'two-factor') return LoginResult.twoFactor('mfa-1');
    if (password != 'right') {
      throw ApiFailure('errors.invalidCredentials', statusCode: 401);
    }
    return LoginResult.tokens(
      access: 'a',
      refresh: 'r',
      user: _ada,
      link: linkPledge == null
          ? null
          : const SocialLinkResult(provider: 'google'),
    );
  }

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
    secondStepPledges.add(linkPledge);
    secondStepVerifiers.add(linkVerifier);
    return (
      access: 'a',
      refresh: 'r',
      user: _ada,
      link: const SocialLinkResult(refused: 'expired'),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not faked');
}
