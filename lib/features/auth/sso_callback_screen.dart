import 'dart:async';

import 'package:material_ui/material_ui.dart';
import '../../core/widgets/hive_loader.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/blocs/auth_bloc.dart';
import '../../core/i18n/i18n.dart';
import '../../core/models/core_models.dart' show socialProviderOrder;
import '../../core/repositories/auth_repository.dart';
import '../../core/storage/app_storage.dart';
import 'social/social_link_offer.dart';
import 'social/social_link_return.dart';
import 'social/social_nonce.dart';
import 'auth_shell.dart';
import 'auth_flow_cubit.dart';

/// Outcome of every handoff code this process has tried: absent = untouched,
/// null = a redemption is in flight, true/false = it finished.
///
/// The same callback can arrive twice — app_links hands a cold-start link to
/// both `getInitialLink()` and `uriLinkStream`, and a router refresh can rebuild
/// this route — and the code is single-use, so a second POST is guaranteed to
/// fail. Without this ledger that second failure papers over the first
/// redemption's success and throws the signed-in user back to the login screen.
final Map<String, bool?> _handoffAttempts = <String, bool?>{};

/// Forgets every handoff this process tried — for tests, which share the
/// process and would otherwise see each other's sign-ins as still underway.
@visibleForTesting
void resetSsoHandoffLedger() => _handoffAttempts.clear();

/// How long the sign-in may take before we stop waiting. Covers the redeem POST
/// (10s connect + 20s receive) plus the `/me` check that follows it, with room
/// to spare — anything past this is a stall, not a slow network.
const _handoffTimeout = Duration(seconds: 45);

/// Landing screen for the SSO flow: after a successful identity-provider login
/// the server redirects to `<origin>/auth-callback?code=...` (web) or
/// `hinata://auth-callback?code=...` (native). The `code` is a single-use
/// handoff token; this screen redeems it for the real access/refresh pair via a
/// POST (so bearer tokens never travel in the URL) and hands them to
/// [AuthBloc], which routes the now-authenticated user to the dashboard.
///
/// This screen owns its own way out. The router deliberately allows
/// `/auth-callback` for an unauthenticated user (it has to — the user is
/// mid-sign-in), which means a failed handoff is NOT corrected by a redirect:
/// nothing else will ever move the user off this route. Every failure path here
/// must therefore navigate to `/login` itself, or the user is left staring at a
/// spinner forever with the app unusable.
class SsoCallbackScreen extends StatelessWidget {
  const SsoCallbackScreen({
    super.key,
    this.code,
    this.error,
    this.iss,
    this.link = false,
    this.linkDetails = const {},
  });

  /// Single-use handoff code; redeemed for the token pair with the verifier
  /// [launchSso] kept for the sign-in this device started.
  ///
  /// Tokens in the link are not taken, as older servers sent them: any page
  /// can link here, and a pair in the link would be somebody else's account.
  final String? code;

  /// What the server reported when the sign-in did not end in the app: why
  /// Hinata refused a person the identity provider had accepted (HIN-179), or
  /// what went wrong at the provider.
  ///
  /// Never shown here: it goes on to the login screen, which gives a known
  /// reason its own sentence and anything else the general one, since any
  /// page can link here with any text.
  final String? error;

  /// The origin of the server that sent this way back (RFC 9207). Every way
  /// back from Apple or Google carries it (HP-25), and it must be the server
  /// the sign-in started at; for SSO it is checked when present.
  final String? iss;

  /// The way back from linking Apple or Google inside an account: its code
  /// completes the link in the account, it signs nobody in.
  final bool link;

  /// What a refusal for an address with an account offers (HP-71):
  /// `linkPledge` and `linkProvider`, or `linkBlocked`. A pledge counts only
  /// on the way back of a sign-in with Apple or Google this device started,
  /// with its verifier; the reason why none is offered goes on to the login
  /// screen with [error].
  final Map<String, String> linkDetails;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => AuthFlowCubit(context.read<AuthRepository>()),
    child: _SsoCallbackScreenBody(
      code: code,
      error: error,
      iss: iss,
      link: link,
      linkDetails: linkDetails,
    ),
  );
}

class _SsoCallbackScreenBody extends StatefulWidget {
  const _SsoCallbackScreenBody({
    this.code,
    this.error,
    this.iss,
    this.link = false,
    this.linkDetails = const {},
  });

  final String? code;
  final String? error;
  final String? iss;
  final bool link;
  final Map<String, String> linkDetails;

  @override
  State<_SsoCallbackScreenBody> createState() => _SsoCallbackScreenState();
}

class _SsoCallbackScreenState extends State<_SsoCallbackScreenBody> {
  // Captured up front so the sign-in never depends on this widget still being
  // mounted: the route can be left while the redeem POST is still in flight,
  // and the tokens it comes back with must still reach the bloc. They belong to
  // the app, not to this screen.
  late final AuthBloc _auth;
  late final AuthFlowCubit _flow;
  Timer? _watchdog;

  /// Whether the link question is open: a second delivery of the same way
  /// back must not ask again.
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    // Resolved eagerly, while the element is certainly alive — a lazy `late`
    // would run the lookup on whichever code path touches it first, which may
    // be after this screen was replaced.
    _auth = context.read<AuthBloc>();
    _flow = context.read<AuthFlowCubit>();
    // Nothing can hold this screen longer than the timeout, whatever goes wrong
    // below — a redeem that never settles, a bloc that never emits, a server
    // that accepts the connection and then goes quiet.
    _watchdog = Timer(
      _handoffTimeout,
      () => _bail('auth.ssoTimedOut', evenIfUnderway: true),
    );
    _follow();
  }

  /// A second link on the same route — the router keeps this screen and hands
  /// it the new query. A fresh code in it is a sign-in of its own and is
  /// redeemed; before, it was dropped, and the one link that carried the
  /// success went nowhere.
  @override
  void didUpdateWidget(covariant _SsoCallbackScreenBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.code != oldWidget.code || widget.error != oldWidget.error) {
      _follow();
    }
  }

  /// Whether a sign-in is already on its way: a handoff being redeemed, or
  /// tokens being checked.
  ///
  /// An error or an empty link that arrives meanwhile is not this sign-in's
  /// outcome. On iOS the identity provider's callback could arrive twice, and
  /// the duplicate's failure reached the app first: acting on it sent the
  /// person to the login screen with "the sign-in link was incomplete" while
  /// their sign-in was completing behind it.
  bool get _signInUnderway =>
      _auth.state.status == AuthStatus.authenticating ||
      _handoffAttempts.containsValue(null);

  /// Whether this way back comes from the server the sign-in started at.
  ///
  /// A sign-in with Apple or Google remembered its server's origin, and the
  /// way back must name it: otherwise a second server (or a page posing as
  /// one) could hand this app a code it got for itself. An SSO way back is
  /// checked against the current server when it names one at all.
  ///
  /// The code and its verifier go to the server the app talks to now, so a
  /// sign-in with Apple or Google also ends when the person switched servers
  /// since it started: the new server must never receive them.
  bool _fromOurServer(PendingSso? pending) {
    final iss = widget.iss;
    String? current() {
      try {
        return serverOrigin(_auth.storage.serverUrl ?? '');
      } on FormatException {
        return null;
      }
    }

    if (pending != null && pending.kind != PendingSsoKind.sso) {
      return iss != null && iss == pending.origin && iss == current();
    }
    if (iss == null) return true;
    return iss == current();
  }

  void _follow() {
    final pending = _auth.storage.pendingSso();
    if (widget.link ||
        pending?.kind == PendingSsoKind.socialLink ||
        pending?.kind == PendingSsoKind.emailConfirm) {
      _returnToAccount(pending);
      return;
    }
    if (!_fromOurServer(pending)) {
      // Not this sign-in's way back: it is over, and nothing in it is used.
      _auth.storage.clearPendingSsoVerifier();
      _bail('auth.social.wrongServer');
      return;
    }
    final code = widget.code;
    if (code != null && code.isNotEmpty) {
      if (_handoffAttempts.containsKey(code)) {
        switch (_handoffAttempts[code]) {
          // Still in flight on the instance we replaced — it drives the bloc,
          // so just wait for it (the watchdog bounds the wait).
          case null:
            break;
          // Already redeemed: the tokens are stored, so re-check the session
          // instead of burning this screen on a POST that must fail.
          case true:
            _auth.add(const AuthChecked());
          // Already failed once; a single-use code will not start working.
          case false:
            _bail('auth.ssoExchangeFailed');
        }
      } else {
        _redeem(code);
      }
    } else if (widget.error != null) {
      // Hinata refused the person, or the provider did, or the server could
      // not finish with it. The reason goes on as it came: the login screen
      // turns it into one of our sentences, as for a web sign-in.
      if (_offeredLink(pending) case final link?) {
        unawaited(_offerLink(link));
        return;
      }
      _bail(
        widget.error!,
        details: {
          for (final key in const ['linkBlocked', 'linkProvider'])
            key: ?widget.linkDetails[key],
        },
      );
    } else {
      // Nothing usable in the URL: back to login.
      _bail('auth.ssoNoCode');
    }
  }

  /// The link a refusal offers for an address with an account (HP-71), bound
  /// to the verifier of the sign-in with Apple or Google this device started
  /// at the server the way back came from; null for anything else.
  PendingSocialLink? _offeredLink(PendingSso? pending) {
    final pledge = widget.linkDetails['linkPledge'];
    final provider = pending?.provider;
    final origin = pending?.origin;
    if (widget.error != 'ssoAccountNotLinked' ||
        pledge == null ||
        pledge.isEmpty ||
        pending == null ||
        pending.kind != PendingSsoKind.social ||
        provider == null ||
        !socialProviderOrder.contains(provider) ||
        origin == null) {
      return null;
    }
    return PendingSocialLink(
      provider: provider,
      pledge: pledge,
      verifier: pending.verifier,
      origin: origin,
    );
  }

  /// Asks whether to link [link]; the sign-in this device started is over
  /// either way. Without a yes, the login screen comes back without a word.
  Future<void> _offerLink(PendingSocialLink link) async {
    // The question waits for the person, not for a sign-in: no timeout ends it.
    _watchdog?.cancel();
    if (!mounted || _asking) return;
    _asking = true;
    // Called from initState: the question opens once that has returned.
    await Future<void>.value();
    if (!mounted) return;
    // The sign-in stays pending until the answer: the router keeps this screen
    // only while one waits, and the app settling its connection after a cold
    // start (always on the web) would otherwise take the question away.
    final chosen = await offerSocialLink(context, link);
    await _auth.storage.clearPendingSsoVerifier();
    if (!chosen && mounted) _bail('cancelled');
  }

  Future<void> _redeem(String code) async {
    // No sign-in of this device waits for a code: the link came from somewhere
    // else, and its code is somebody else's sign-in. The router keeps such a
    // link off this screen; this is the screen's own word on it.
    final verifier = _auth.storage.pendingSsoVerifier();
    if (verifier == null) {
      _bail('auth.ssoExchangeFailed');
      return;
    }
    _handoffAttempts[code] = null;
    try {
      final pair = await _flow.exchangeSso(code, verifier);
      _handoffAttempts[code] = true;
      // Before the tokens go in: from here the router lets the callback stand
      // only while they sign the person in, and a later link to it finds no
      // sign-in waiting.
      await _auth.storage.clearPendingSsoVerifier();
      // Deliberately not gated on `mounted`: if a duplicate delivery replaced
      // this screen mid-request, dropping the tokens here would waste the one
      // redemption the code has and strand the user.
      _auth.add(SsoTokensReceived(pair.access, pair.refresh));
    } on SsoTwoFactorRequired catch (challenge) {
      // Apple or Google signed in an account with two-factor: the code is
      // asked for on the login screen, as after a password.
      _handoffAttempts[code] = true;
      await _auth.storage.clearPendingSsoVerifier();
      _auth.add(TwoFactorChallenged(challenge.mfaToken));
      _toSecondStep();
    } catch (_) {
      // Invalid / expired / replayed code, or the exchange never reached the
      // server. Either way this sign-in is over — send the user back to the
      // login screen with a reason instead of spinning forever.
      _handoffAttempts[code] = false;
      _bail('auth.ssoExchangeFailed');
    }
  }

  /// The way back from a link started in the account: the code (or the reason
  /// it failed) goes to the account's security section, which completes the
  /// link with a confirmation. Nothing is redeemed here.
  void _returnToAccount(PendingSso? pending) {
    final code = widget.code;
    SocialLinkReturn back;
    final confirming = pending?.kind == PendingSsoKind.emailConfirm;
    if (pending == null ||
        (pending.kind != PendingSsoKind.socialLink && !confirming)) {
      back = const SocialLinkReturn(error: 'auth.ssoExchangeFailed');
    } else if (!_fromOurServer(pending)) {
      back = const SocialLinkReturn(error: 'auth.social.wrongServer');
    } else if (widget.error != null) {
      back = SocialLinkReturn(error: widget.error);
    } else if (code == null || code.isEmpty) {
      back = const SocialLinkReturn(error: 'auth.ssoNoCode');
    } else {
      back = SocialLinkReturn(code: code, verifier: pending.verifier);
    }
    _auth.storage.clearPendingSsoVerifier();
    // Every way back names the account it was started from, a failed one too:
    // only that account hears about it.
    // An address change waits for its own way back, with the address it is
    // to send once confirmed (HP-77); a link goes to the security section.
    (confirming ? emailConfirmReturns : socialLinkReturns).value =
        SocialLinkReturn(
          code: back.code,
          verifier: back.verifier,
          account: pending?.account,
          error: back.error,
          email: confirming ? pending?.email : null,
        );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _watchdog?.cancel();
      GoRouter.of(context).go('/settings?section=security');
    });
  }

  /// Leaves for the login screen's second step: no reason, nothing failed.
  void _toSecondStep() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _watchdog?.cancel();
      GoRouter.of(context).go('/login');
    });
  }

  /// Leaves the callback screen for `/login`, carrying [reason] so the login
  /// screen can explain what happened. Nothing else navigates away from this
  /// route, so this is the only exit from a failed handoff.
  ///
  /// Not while another sign-in is underway ([_signInUnderway]): that one ends
  /// in the dashboard, or in its own failure, which comes back through here.
  /// Only the watchdog leaves regardless — [evenIfUnderway] — because a sign-in
  /// that never finishes must not hold the screen forever either.
  void _bail(
    String reason, {
    bool evenIfUnderway = false,
    Map<String, String> details = const {},
  }) {
    // Deferred: this is reachable straight from initState (no usable code in
    // the URL), and navigating while the route is still being built throws.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // A concurrent redemption may have signed the user in while this failure
      // was on its way; bouncing to /login would undo it.
      if (_auth.state.status == AuthStatus.authenticated) return;
      if (!evenIfUnderway && _signInUnderway) return;
      _watchdog?.cancel();
      // Settle the auth state too: a half-finished handoff can leave the bloc in
      // `authenticating`, which renders the login screen with every control
      // disabled — a second dead end right behind this one.
      _auth.add(const AuthChecked());
      GoRouter.of(context).go(
        Uri(
          path: '/login',
          queryParameters: {'ssoError': reason, ...details},
        ).toString(),
      );
    });
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AuthShell(
      maxContentWidth: 360,
      child: AuthGlassCard(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const HiveLoader(),
            const SizedBox(height: 16),
            Text(context.t('auth.signingIn'), textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
