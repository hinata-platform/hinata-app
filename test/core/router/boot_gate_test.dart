/// A deep link survives the boot, whatever order the boot happens to take.
///
/// The report this comes from: tapping a link in a notification e-mail launched
/// the app and then nothing happened — it sat on the dashboard. With the app
/// already running the very same link worked, which is the tell: the link is
/// fine, the *boot* is where it gets lost. So these walk the orderings a cold
/// start can take (server still connecting, session still being re-checked, a
/// server switch the link itself triggers) and insist the destination comes back
/// out the other end.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/blocs/app_config_bloc.dart';
import 'package:hinata/core/blocs/auth_bloc.dart';
import 'package:hinata/core/router/app_router.dart';

void main() {
  late BootGate gate;

  setUp(() => gate = BootGate());

  /// One redirect evaluation, with the defaults of a returning user: a saved
  /// server, onboarding behind them, a session on disk.
  String? at(
    String location, {
    String? uri,
    AppConfigStatus config = AppConfigStatus.ready,
    AuthStatus auth = AuthStatus.authenticated,
    bool hasServerUrl = true,
    bool onboardingDone = true,
    bool appTermsAccepted = true,
    bool rulesPending = false,
    bool ssoPending = false,
  }) => gate.redirect(
    location: location,
    uri: uri ?? location,
    config: config,
    auth: auth,
    hasServerUrl: hasServerUrl,
    onboardingDone: onboardingDone,
    appTermsAccepted: appTermsAccepted,
    rulesPending: rulesPending,
    ssoPending: ssoPending,
  );

  const issue = '/issues/HIN-4?comment=c1';

  group('cold start', () {
    test('holds the link while the server is still being verified', () {
      // Boot: the router starts at /dashboard and is sent to the splash.
      expect(at('/dashboard', config: AppConfigStatus.initial), '/connecting');
      // The launch link arrives before the app is in any state to show it.
      expect(
        at('/issues/HIN-4', uri: issue, config: AppConfigStatus.connecting),
        '/connecting',
      );
      // Server verified, session restored — and there it is.
      expect(at('/connecting'), issue);
    });

    test('holds the link while the session is still being re-checked', () {
      expect(
        at('/issues/HIN-4', uri: issue, auth: AuthStatus.unknown),
        '/login',
      );
      expect(at('/login'), issue);
    });

    test('hands the link back to a screen that saw itself home', () {
      // Some gate screens don't wait to be redirected off themselves — they
      // navigate the moment their job is done: onboarding calls go('/dashboard')
      // from onDone, and the invite / reset-password / verify-email screens do
      // the same once they have signed the user in. By the time the app is
      // finally ready + authenticated the location is /dashboard, which is not a
      // gate — and a rule that only handed the link back *at a gate* left it
      // parked for the rest of the session. From the outside: the app opened,
      // and did nothing.
      expect(
        at('/issues/HIN-4', uri: issue, auth: AuthStatus.unknown),
        '/login',
      );
      expect(at('/dashboard'), issue);
    });

    test('holds the link across the update and setup gates', () {
      expect(
        at('/issues/HIN-4', uri: issue, config: AppConfigStatus.updateRequired),
        '/update',
      );
      expect(at('/update'), issue);

      expect(
        at('/issues/HIN-4', uri: issue, config: AppConfigStatus.needsSetup),
        '/setup',
      );
      expect(at('/setup'), issue);
    });

    test('holds the link across the connect + onboarding gates', () {
      expect(
        at(
          '/issues/HIN-4',
          uri: issue,
          config: AppConfigStatus.needsServerUrl,
          hasServerUrl: false,
        ),
        '/connect',
      );
      expect(at('/connect', onboardingDone: false), '/onboarding');
      expect(at('/onboarding'), issue);
    });

    test('survives the whole gauntlet in one go', () {
      // connecting → login → ready + authenticated, link arriving at the worst
      // possible moment in the middle of it.
      expect(
        at('/dashboard', config: AppConfigStatus.connecting),
        '/connecting',
      );
      expect(
        at('/issues/HIN-4', uri: issue, config: AppConfigStatus.connecting),
        '/connecting',
      );
      expect(at('/connecting', auth: AuthStatus.unknown), '/login');
      expect(at('/login', auth: AuthStatus.authenticating), null);
      expect(at('/login'), issue);
    });
  });

  group('once the app is up', () {
    test('lets a deep link render straight away', () {
      expect(at('/issues/HIN-4', uri: issue), null);
    });

    test('sends an idle gate visit home', () {
      expect(at('/connecting'), '/dashboard');
    });

    test('never bounces the dashboard through the parking slot', () {
      // /dashboard is where the router starts, not somewhere the user asked to
      // go — parking it would overwrite a real destination with the default.
      expect(
        at('/dashboard', config: AppConfigStatus.connecting),
        '/connecting',
      );
      expect(gate.pendingDeepLink, isNull);
      expect(at('/connecting'), '/dashboard');
    });

    test('does not redirect a parked link onto itself', () {
      expect(
        at('/issues/HIN-4', uri: issue, config: AppConfigStatus.connecting),
        '/connecting',
      );
      // Evaluated at the parked destination itself: returning it again would be
      // a redirect loop, so it is consumed and the page just renders.
      expect(at('/issues/HIN-4', uri: issue), null);
      expect(gate.pendingDeepLink, isNull);
    });

    test('follows a second deep link rather than the first one again', () {
      expect(
        at('/issues/HIN-4', uri: issue, config: AppConfigStatus.connecting),
        '/connecting',
      );
      expect(
        at('/knowledge/a1', config: AppConfigStatus.connecting),
        '/connecting',
      );
      expect(at('/connecting'), '/knowledge/a1');
    });
  });

  group('public flows are never gated', () {
    for (final route in ['/invite', '/reset-password', '/verify-email']) {
      test('$route renders on a cold, signed-out app', () {
        expect(
          at(
            route,
            uri: '$route?token=t1&server=https://s',
            config: AppConfigStatus.initial,
            auth: AuthStatus.unauthenticated,
            hasServerUrl: false,
            onboardingDone: false,
          ),
          null,
        );
      });
    }

    test('a refused web sign-in keeps its reason through the boot', () {
      // A refused SSO sign-in comes back to the web app as a full page load
      // of /login?ssoError=…, while the app is still connecting (HIN-179).
      const refused = '/login?ssoError=Konto%20ist%20deaktiviert';
      expect(
        at(
          '/login',
          uri: refused,
          config: AppConfigStatus.connecting,
          auth: AuthStatus.unknown,
        ),
        '/connecting',
      );
      // Ready and signed out: the login screen, with the reason still on it.
      expect(at('/connecting', auth: AuthStatus.unauthenticated), refused);
      expect(
        at('/login', uri: refused, auth: AuthStatus.unauthenticated),
        null,
      );
      // Shown once: a later visit to the login screen carries nothing.
      expect(at('/register', auth: AuthStatus.unauthenticated), null);
      expect(at('/connecting', auth: AuthStatus.unauthenticated), '/login');
    });

    test('/auth-callback holds the code of a sign-in started here until it has '
        'signed the user in', () {
      expect(
        at(
          '/auth-callback',
          uri: '/auth-callback?code=abc',
          config: AppConfigStatus.connecting,
          auth: AuthStatus.unknown,
          ssoPending: true,
        ),
        null,
      );
      // Redeemed: the sign-in is no longer pending, the tokens are on their
      // way into the session.
      expect(
        at(
          '/auth-callback',
          uri: '/auth-callback?code=abc',
          auth: AuthStatus.authenticating,
        ),
        null,
      );
      // Signed in: the callback screen is done, so it goes home like any gate.
      expect(
        at('/auth-callback', uri: '/auth-callback?code=abc'),
        '/dashboard',
      );
    });

    test('the way back from a link this device started reaches the signed-in '
        'person (HP-25)', () {
      expect(
        at(
          '/auth-callback',
          uri: '/auth-callback?code=abc&link=1',
          ssoPending: true,
        ),
        null,
      );
      // Nobody here started a link: home, as for any gate.
      expect(
        at('/auth-callback', uri: '/auth-callback?code=abc&link=1'),
        '/dashboard',
      );
    });

    test('a callback for a sign-in this device did not start goes where the '
        'app would have gone', () {
      // A link to it in a comment, opened in a new tab while the session is
      // still being checked: somebody else's code, and nobody here asked.
      for (final auth in [AuthStatus.unknown, AuthStatus.unauthenticated]) {
        expect(
          at(
            '/auth-callback',
            uri: '/auth-callback?code=abc',
            config: AppConfigStatus.connecting,
            auth: auth,
          ),
          '/dashboard',
          reason: '$auth',
        );
      }
    });
  });

  // HIN-175: the app's terms once per device before connecting or signing in,
  // the instance's house rules after signing in whenever a version waits.
  group('the app terms', () {
    test('come before connecting on a fresh device', () {
      expect(
        at(
          '/dashboard',
          config: AppConfigStatus.needsServerUrl,
          auth: AuthStatus.unauthenticated,
          hasServerUrl: false,
          appTermsAccepted: false,
        ),
        '/terms',
      );
      expect(
        at(
          '/terms',
          config: AppConfigStatus.needsServerUrl,
          auth: AuthStatus.unauthenticated,
          hasServerUrl: false,
          appTermsAccepted: false,
        ),
        null,
      );
      // Agreed: on to connecting.
      expect(
        at(
          '/login',
          config: AppConfigStatus.needsServerUrl,
          auth: AuthStatus.unauthenticated,
          hasServerUrl: false,
        ),
        '/connect',
      );
    });

    test('come before signing in on a device that has none yet', () {
      for (final screen in ['/login', '/register', '/forgot-password']) {
        expect(
          at(screen, auth: AuthStatus.unauthenticated, appTermsAccepted: false),
          '/terms',
          reason: screen,
        );
      }
      expect(at('/terms', auth: AuthStatus.unauthenticated), '/login');
    });

    test('hold a deep link like every other gate', () {
      expect(
        at(
          '/issues/HIN-4',
          uri: issue,
          auth: AuthStatus.unauthenticated,
          appTermsAccepted: false,
        ),
        '/terms',
      );
      expect(at('/terms', auth: AuthStatus.unauthenticated), '/login');
      expect(at('/login'), issue);
    });

    /// A session from before the terms counts as agreed: storage settles that
    /// at the first launch (`app_storage_secret_store_test.dart`).
    test('never interrupt a session that is still being checked', () {
      expect(
        at('/dashboard', auth: AuthStatus.unknown, appTermsAccepted: false),
        '/login',
      );
    });

    test('meet a person a link signed in on a fresh device, before the '
        'house rules, and the link waits behind them', () {
      for (final link in [
        '/invite?token=t1',
        '/reset-password?token=t1',
        '/verify-email?token=t1',
        '/auth-callback?code=c1',
      ]) {
        // The flow itself renders while signed out, as before.
        expect(
          at(
            Uri.parse(link).path,
            uri: link,
            auth: AuthStatus.unauthenticated,
            appTermsAccepted: false,
            ssoPending: true,
          ),
          null,
          reason: link,
        );
        // It signed the person in: wherever it goes next, the terms first.
        expect(
          at('/dashboard', appTermsAccepted: false, rulesPending: true),
          '/terms',
          reason: link,
        );
      }
      expect(at(issue, uri: issue, appTermsAccepted: false), '/terms');
      expect(at('/terms', appTermsAccepted: false), null);
      // Agreed: the link that waited, before the rules ask anything.
      expect(at('/dashboard'), issue);
    });

    test('leave the public flows alone', () {
      expect(
        at(
          '/invite',
          uri: '/invite?token=t1',
          auth: AuthStatus.unauthenticated,
          appTermsAccepted: false,
        ),
        null,
      );
    });
  });

  group('the house rules', () {
    test('come first once signed in, and the link waits behind them', () {
      expect(
        at('/issues/HIN-4', uri: issue, auth: AuthStatus.unknown),
        '/login',
      );
      expect(at('/login', rulesPending: true), '/rules');
      expect(at('/rules', rulesPending: true), null);
      // Agreed: the parked link, not the dashboard.
      expect(at('/rules'), issue);
    });

    test('hold any page that was open when they became due', () {
      expect(at('/knowledge/a1', rulesPending: true), '/rules');
      expect(at('/rules'), '/knowledge/a1');
    });

    test('mean nothing while signed out', () {
      expect(
        at('/rules', auth: AuthStatus.unauthenticated, rulesPending: true),
        '/login',
      );
    });

    test('send an idle visit home once nothing waits', () {
      expect(at('/rules'), '/dashboard');
    });
  });
}
