import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/api/api_client.dart';
import 'package:hinata/core/models/social_models.dart';
import 'package:hinata/core/platform/native_social_client.dart';
import 'package:hinata/core/repositories/social_repository.dart';
import 'package:hinata/features/account/social_links_cubit.dart';
import 'package:hinata/features/auth/social/social_link_return.dart';
import 'package:hinata/features/auth/social/social_models.dart';
import 'package:hinata/features/auth/social/social_nonce.dart';

/// Linking Apple and Google from Account → Security, and letting go of them
/// (HP-25, SPEC 6.6).
void main() {
  const server = 'https://server.test';
  late _FakeRepository repo;
  late _FakeClient client;
  late List<String> launched;

  final linkedAt = DateTime.utc(2026, 12, 1);
  final withApple = SocialLinks(
    links: [SocialLink(provider: 'apple', linkedAt: linkedAt)],
    offered: const ['apple', 'google'],
  );
  const none = SocialLinks(offered: ['apple', 'google']);

  setUp(() {
    repo = _FakeRepository();
    client = _FakeClient();
    launched = [];
  });

  SocialLinksCubit build({
    SocialRoute route = SocialRoute.native,
    bool opens = true,
  }) => SocialLinksCubit(
    repository: repo,
    client: client,
    serverUrl: () => server,
    routeOf: (_) => route,
    launchBrowser: (provider) async {
      launched.add(provider);
      return opens;
    },
  );

  ApiFailure refusal(String code, int status, [Map<String, String>? more]) =>
      ApiFailure(
        'sentence:$code',
        statusCode: status,
        details: {'code': code, ...?more},
      );

  blocTest<SocialLinksCubit, SocialLinksState>(
    'loads the links and what can be linked',
    build: () {
      repo.status = withApple;
      return build();
    },
    act: (cubit) => cubit.load(),
    expect: () => [
      SocialLinksState(status: SocialLinksStatus.ready, links: withApple),
    ],
  );

  blocTest<SocialLinksCubit, SocialLinksState>(
    'a server without the endpoint keeps the section out of the way',
    build: () {
      repo.failure = ApiFailure('nope', statusCode: 404);
      return build();
    },
    act: (cubit) => cubit.load(),
    expect: () => [const SocialLinksState(status: SocialLinksStatus.failure)],
  );

  test('the password confirms while there is one, otherwise the '
      'authenticator, otherwise nothing', () async {
    final cubit = build();
    repo.status = none;
    await cubit.load();
    expect(
      cubit.confirmationMethod(twoFactorOn: true),
      SocialConfirmMethod.password,
    );

    repo.status = const SocialLinks(passwordSet: false);
    await cubit.load();
    expect(
      cubit.confirmationMethod(twoFactorOn: true),
      SocialConfirmMethod.totp,
    );
    expect(cubit.confirmationMethod(twoFactorOn: false), isNull);
    await cubit.close();
  });

  test('only Google offered shows nothing to link', () async {
    final cubit = build();
    repo.status = const SocialLinks(offered: ['google']);
    await cubit.load();
    expect(cubit.visibleProviders, isEmpty);
    await cubit.close();
  });

  blocTest<SocialLinksCubit, SocialLinksState>(
    'a native link sends the proof and the confirmation together',
    build: () {
      repo.answer = withApple;
      return build();
    },
    act: (cubit) =>
        cubit.linkNative('apple', const SocialConfirmation.password('secret')),
    expect: () => [
      const SocialLinksState(busy: 'apple'),
      SocialLinksState(
        status: SocialLinksStatus.ready,
        links: withApple,
        outcome: const SocialLinked('apple'),
      ),
    ],
    verify: (_) {
      expect(client.appleNonces, [boundSocialNonce('raw-1', server)]);
      final (provider, credential, confirmation) = repo.linked.single;
      expect(provider, 'apple');
      expect(credential.nonce, 'raw-1');
      expect(credential.authorizationCode, 'code-1');
      expect(confirmation, const SocialConfirmation.password('secret'));
    },
  );

  blocTest<SocialLinksCubit, SocialLinksState>(
    'a cancel at the sheet is no error and sends nothing',
    build: () {
      client.cancel = true;
      return build();
    },
    act: (cubit) =>
        cubit.linkNative('google', const SocialConfirmation.password('x')),
    expect: () => [
      const SocialLinksState(busy: 'google'),
      const SocialLinksState(),
    ],
    verify: (_) => expect(repo.linked, isEmpty),
  );

  blocTest<SocialLinksCubit, SocialLinksState>(
    'a wrong password says so',
    build: () {
      repo.failure = refusal('error.social.confirmationFailed', 403);
      return build();
    },
    act: (cubit) =>
        cubit.linkNative('apple', const SocialConfirmation.password('x')),
    expect: () => [
      const SocialLinksState(busy: 'apple'),
      const SocialLinksState(
        outcome: SocialLinkFailed('sentence:error.social.confirmationFailed'),
      ),
    ],
  );

  blocTest<SocialLinksCubit, SocialLinksState>(
    'too many attempts says so',
    build: () {
      repo.failure = ApiFailure('sentence:tooMany', statusCode: 429);
      return build();
    },
    act: (cubit) =>
        cubit.linkNative('apple', const SocialConfirmation.password('x')),
    skip: 1,
    expect: () => [
      const SocialLinksState(outcome: SocialLinkFailed('sentence:tooMany')),
    ],
  );

  blocTest<SocialLinksCubit, SocialLinksState>(
    'nothing that could confirm offers to set a password',
    build: () {
      repo.failure = refusal('error.social.confirmationUnavailable', 409);
      return build();
    },
    act: (cubit) =>
        cubit.linkNative('apple', const SocialConfirmation.totp('123456')),
    skip: 1,
    expect: () => [
      const SocialLinksState(
        outcome: SocialLinkFailed(
          'sentence:error.social.confirmationUnavailable',
          offerPasswordReset: true,
        ),
      ),
    ],
  );

  blocTest<SocialLinksCubit, SocialLinksState>(
    'the method the server asks for wins next time',
    build: () {
      repo.failure = refusal('error.social.confirmationRequired', 400, {
        'methods': 'totp',
      });
      return build();
    },
    act: (cubit) =>
        cubit.linkNative('apple', const SocialConfirmation.password('x')),
    verify: (cubit) {
      expect(cubit.state.confirmWith, SocialConfirmMethod.totp);
      expect(
        cubit.confirmationMethod(twoFactorOn: false),
        SocialConfirmMethod.totp,
      );
    },
  );

  for (final code in [
    'error.social.alreadyLinked',
    'error.social.linkedElsewhere',
    'error.social.linkNotAllowed',
  ]) {
    blocTest<SocialLinksCubit, SocialLinksState>(
      '$code is reported as the server words it',
      build: () {
        repo.failure = refusal(code, code.endsWith('NotAllowed') ? 403 : 409);
        return build();
      },
      act: (cubit) =>
          cubit.linkNative('google', const SocialConfirmation.password('x')),
      skip: 1,
      expect: () => [
        SocialLinksState(outcome: SocialLinkFailed('sentence:$code')),
      ],
    );
  }

  blocTest<SocialLinksCubit, SocialLinksState>(
    'the browser path only starts; nothing is linked yet',
    build: () => build(route: SocialRoute.browser),
    act: (cubit) => cubit.startBrowserLink('google'),
    expect: () => [
      const SocialLinksState(busy: 'google'),
      const SocialLinksState(),
    ],
    verify: (_) => expect(launched, ['google']),
  );

  blocTest<SocialLinksCubit, SocialLinksState>(
    'a browser that does not open says so',
    build: () => build(route: SocialRoute.browser, opens: false),
    act: (cubit) => cubit.startBrowserLink('google'),
    skip: 1,
    expect: () => [
      const SocialLinksState(
        outcome: SocialLinkFailed('auth.social.errors.browserFailed'),
      ),
    ],
  );

  blocTest<SocialLinksCubit, SocialLinksState>(
    'the way back completes with code, verifier and confirmation',
    build: () {
      repo.answer = withApple;
      return build(route: SocialRoute.browser);
    },
    seed: () =>
        const SocialLinksState(status: SocialLinksStatus.ready, links: none),
    act: (cubit) => cubit.completeLink(
      const SocialLinkReturn(code: 'c-1', verifier: 'v-1'),
      const SocialConfirmation.totp('123456'),
    ),
    expect: () => [
      const SocialLinksState(
        status: SocialLinksStatus.ready,
        links: none,
        busy: 'browser',
      ),
      SocialLinksState(
        status: SocialLinksStatus.ready,
        links: withApple,
        outcome: const SocialLinked('apple'),
      ),
    ],
    verify: (_) => expect(repo.completed.single, (
      'c-1',
      'v-1',
      const SocialConfirmation.totp('123456'),
    )),
  );

  blocTest<SocialLinksCubit, SocialLinksState>(
    'unlinking needs no confirmation',
    build: () {
      repo.answer = none;
      return build();
    },
    seed: () =>
        SocialLinksState(status: SocialLinksStatus.ready, links: withApple),
    act: (cubit) => cubit.unlink('apple'),
    expect: () => [
      SocialLinksState(
        status: SocialLinksStatus.ready,
        links: withApple,
        busy: 'apple',
      ),
      const SocialLinksState(
        status: SocialLinksStatus.ready,
        links: none,
        outcome: SocialUnlinked('apple'),
      ),
    ],
  );

  blocTest<SocialLinksCubit, SocialLinksState>(
    'the last way in stays, and the server says why',
    build: () {
      repo.failure = refusal('error.social.lastWayIn', 409);
      return build();
    },
    seed: () =>
        SocialLinksState(status: SocialLinksStatus.ready, links: withApple),
    act: (cubit) => cubit.unlink('apple'),
    skip: 1,
    expect: () => [
      SocialLinksState(
        status: SocialLinksStatus.ready,
        links: withApple,
        outcome: const SocialLinkFailed('sentence:error.social.lastWayIn'),
      ),
    ],
  );

  blocTest<SocialLinksCubit, SocialLinksState>(
    'an answer that does not parse frees the buttons again',
    build: () {
      repo.crash = const FormatException('not a status');
      return build();
    },
    seed: () =>
        SocialLinksState(status: SocialLinksStatus.ready, links: withApple),
    act: (cubit) => cubit.unlink('apple'),
    skip: 1,
    expect: () => [
      SocialLinksState(
        status: SocialLinksStatus.ready,
        links: withApple,
        outcome: const SocialLinkFailed('auth.social.errors.socialFailed'),
      ),
    ],
  );
}

class _FakeRepository implements SocialRepository {
  SocialLinks status = const SocialLinks();
  SocialLinks answer = const SocialLinks();
  ApiFailure? failure;
  Object? crash;
  final linked = <(String, NativeCredential, SocialConfirmation?)>[];
  final completed = <(String, String, SocialConfirmation?)>[];

  @override
  Future<String> nonce(String provider) async => 'raw-1';

  @override
  Future<SocialLinks> links() async {
    if (failure != null) throw failure!;
    return status;
  }

  @override
  Future<SocialLinks> linkNative(
    String provider,
    NativeCredential credential,
    SocialConfirmation? confirmation,
  ) async {
    linked.add((provider, credential, confirmation));
    if (failure != null) throw failure!;
    return answer;
  }

  @override
  Future<SocialLinks> completeLink(
    String code,
    String verifier,
    SocialConfirmation? confirmation,
  ) async {
    completed.add((code, verifier, confirmation));
    if (failure != null) throw failure!;
    return answer;
  }

  @override
  Future<SocialLinks> unlink(String provider) async {
    if (crash != null) throw crash!;
    if (failure != null) throw failure!;
    return answer;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not faked');
}

class _FakeClient implements NativeSocialClient {
  final appleNonces = <String>[];
  bool cancel = false;

  @override
  Future<NativeSheetResult> apple(String boundNonce) async {
    appleNonces.add(boundNonce);
    if (cancel) throw const SocialCancelled();
    return const NativeSheetResult(
      idToken: 'apple.id.token',
      authorizationCode: 'code-1',
    );
  }

  @override
  Future<NativeSheetResult> google(String boundNonce) async {
    if (cancel) throw const SocialCancelled();
    return const NativeSheetResult(idToken: 'google.id.token');
  }
}
