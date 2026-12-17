import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/api/api_client.dart';
import 'package:hinata/core/blocs/auth_bloc.dart' show PendingSocialLink;
import 'package:hinata/core/models/core_models.dart';
import 'package:hinata/core/models/social_models.dart';
import 'package:hinata/core/platform/native_social_client.dart';
import 'package:hinata/core/repositories/social_repository.dart';
import 'package:hinata/features/auth/social/social_models.dart';
import 'package:hinata/features/auth/social/social_nonce.dart';
import 'package:hinata/features/auth/social/social_sign_in_cubit.dart';
import 'package:hinata/features/auth/sso_launch.dart' show ssoChallengeOf;

/// One sign-in with Apple or Google (HP-25), natively or in the browser, as
/// the sign-in, registration and invitation screens start it.
void main() {
  const server = 'https://server.test';
  late _FakeRepository repo;
  late _FakeClient client;
  late List<(String, String?)> launched;

  setUp(() {
    repo = _FakeRepository();
    client = _FakeClient();
    launched = [];
  });

  SocialSignInCubit build(SocialRoute route) => SocialSignInCubit(
    repository: repo,
    client: client,
    serverUrl: () => server,
    routeOf: (_) => route,
    launchBrowser: (provider, {invite}) async {
      launched.add((provider, invite));
      return true;
    },
  );

  blocTest<SocialSignInCubit, SocialSignInState>(
    'the native sheet gets the bound nonce and the server the raw one',
    build: () => build(SocialRoute.native),
    act: (cubit) => cubit.start('apple', invite: 'inv-1'),
    expect: () => [
      const SocialSignInState(busy: 'apple'),
      const SocialSignInState(
        outcome: SocialSignedIn(access: 'a', refresh: 'r'),
      ),
    ],
    verify: (_) {
      expect(client.appleNonces, [boundSocialNonce('raw-1', server)]);
      expect(repo.signedIn.single.$1, 'apple');
      expect(repo.signedIn.single.$2.nonce, 'raw-1');
      expect(repo.signedIn.single.$2.authorizationCode, 'code-1');
      expect(repo.signedIn.single.$2.name, 'Ada');
      expect(repo.signedIn.single.$3, 'inv-1');
    },
  );

  blocTest<SocialSignInCubit, SocialSignInState>(
    'an account with two-factor asks for the code',
    build: () {
      repo.result = LoginResult.twoFactor('mfa-1');
      return build(SocialRoute.native);
    },
    act: (cubit) => cubit.start('google'),
    expect: () => [
      const SocialSignInState(busy: 'google'),
      const SocialSignInState(outcome: SocialTwoFactor('mfa-1')),
    ],
  );

  blocTest<SocialSignInCubit, SocialSignInState>(
    'a cancel at the sheet is no error',
    build: () {
      client.cancel = true;
      return build(SocialRoute.native);
    },
    act: (cubit) => cubit.start('apple'),
    expect: () => [
      const SocialSignInState(busy: 'apple'),
      const SocialSignInState(),
    ],
    verify: (_) => expect(repo.signedIn, isEmpty),
  );

  blocTest<SocialSignInCubit, SocialSignInState>(
    'an address with an account of its own offers the link (HP-71)',
    build: () {
      repo.failure = ApiFailure(
        'Für diese E-Mail-Adresse gibt es schon ein Konto.',
        statusCode: 403,
        details: const {'code': 'ssoAccountNotLinked', 'linkPledge': 'p-1'},
      );
      return build(SocialRoute.native);
    },
    act: (cubit) => cubit.start('google'),
    expect: () => [
      const SocialSignInState(busy: 'google'),
      isA<SocialSignInState>().having(
        (state) => (state.outcome as SocialLinkOffer?)?.link,
        'the offered link',
        isA<PendingSocialLink>()
            .having((link) => link.provider, 'provider', 'google')
            .having((link) => link.pledge, 'pledge', 'p-1')
            .having((link) => link.origin, 'origin', 'https://server.test'),
      ),
    ],
    verify: (cubit) {
      // The pledge is bound to the challenge this sign-in sent, and only the
      // verifier kept with the offer matches it.
      final link = (cubit.state.outcome! as SocialLinkOffer).link;
      expect(repo.linkChallenges.single, ssoChallengeOf(link.verifier));
    },
  );

  blocTest<SocialSignInCubit, SocialSignInState>(
    'a refusal says what the server said',
    build: () {
      repo.failure = ApiFailure(
        'Die Anmeldung mit Apple hat nicht geklappt.',
        statusCode: 400,
        details: const {'code': 'error.social.failed'},
      );
      return build(SocialRoute.native);
    },
    act: (cubit) => cubit.start('apple'),
    expect: () => [
      const SocialSignInState(busy: 'apple'),
      const SocialSignInState(
        outcome: SocialFailed('Die Anmeldung mit Apple hat nicht geklappt.'),
      ),
    ],
  );

  blocTest<SocialSignInCubit, SocialSignInState>(
    'a sheet that breaks gives the app its own sentence',
    build: () {
      client.fail = true;
      return build(SocialRoute.native);
    },
    act: (cubit) => cubit.start('google'),
    expect: () => [
      const SocialSignInState(busy: 'google'),
      const SocialSignInState(
        outcome: SocialFailed('auth.social.errors.sheetFailed'),
      ),
    ],
  );

  blocTest<SocialSignInCubit, SocialSignInState>(
    'the browser path hands over to the browser',
    build: () => build(SocialRoute.browser),
    act: (cubit) => cubit.start('google', invite: 'inv-2'),
    expect: () => [
      const SocialSignInState(busy: 'google'),
      const SocialSignInState(),
    ],
    verify: (_) {
      expect(launched, [('google', 'inv-2')]);
      expect(repo.nonces, isEmpty);
    },
  );

  blocTest<SocialSignInCubit, SocialSignInState>(
    'a second start while one runs is ignored',
    build: () => build(SocialRoute.native),
    act: (cubit) {
      cubit.start('apple');
      cubit.start('google');
    },
    expect: () => [
      const SocialSignInState(busy: 'apple'),
      const SocialSignInState(
        outcome: SocialSignedIn(access: 'a', refresh: 'r'),
      ),
    ],
  );

  blocTest<SocialSignInCubit, SocialSignInState>(
    'a provider hidden on this build starts nothing',
    build: () => build(SocialRoute.hidden),
    act: (cubit) => cubit.start('apple'),
    expect: () => <SocialSignInState>[],
  );
}

class _FakeRepository implements SocialRepository {
  final nonces = <String>[];
  final signedIn = <(String, NativeCredential, String?)>[];
  final linkChallenges = <String?>[];
  LoginResult? result;
  ApiFailure? failure;

  @override
  Future<String> nonce(String provider) async {
    nonces.add(provider);
    return 'raw-1';
  }

  @override
  Future<LoginResult> signInNative(
    String provider,
    NativeCredential credential, {
    String? invite,
    String? linkChallenge,
  }) async {
    signedIn.add((provider, credential, invite));
    linkChallenges.add(linkChallenge);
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
  final appleNonces = <String>[];
  bool cancel = false;
  bool fail = false;

  @override
  Future<NativeSheetResult> apple(String boundNonce) async {
    appleNonces.add(boundNonce);
    if (cancel) throw const SocialCancelled();
    if (fail) throw const SocialSheetFailed('apple:failed');
    return const NativeSheetResult(
      idToken: 'apple.id.token',
      authorizationCode: 'code-1',
      name: 'Ada',
    );
  }

  @override
  Future<NativeSheetResult> google(String boundNonce) async {
    if (cancel) throw const SocialCancelled();
    if (fail) throw const SocialSheetFailed('google:failed');
    return const NativeSheetResult(idToken: 'google.id.token');
  }
}
