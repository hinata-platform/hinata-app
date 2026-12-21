import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_client.dart';
import '../../core/repositories/auth_repository.dart';
import '../../core/blocs/app_config_bloc.dart';
import '../../core/i18n/i18n.dart';
import '../../core/models/oauth_consent.dart';
import '../../core/models/personal_access_token.dart' show patScopeKey;
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/branding/org_logo.dart';
import '../../core/widgets/hex_mark.dart';
import '../../core/widgets/hive_empty_state.dart';
import '../../core/widgets/hive_loader.dart';
import '../../core/widgets/soft_card.dart';
import '../sprint/modals/glass_modal.dart' show showGlassErrorToast;
import 'oauth_consent_cubit.dart';
import '../../core/theme/app_type.dart';

/// The OAuth 2.1 consent screen an AI client (e.g. Claude) lands the user on
/// when it starts an authorization flow against their Hinata instance.
///
/// The backend validates `GET /oauth/authorize?...` and 302-redirects the
/// browser here, to `/oauth-consent?request_id=<id>`. The router already gates
/// this route behind authentication (an unauthenticated user is bounced to
/// `/login` and returned here, query param intact). This page fetches the
/// pending request, shows the requesting client + scopes, and on Allow/Deny
/// hard-navigates the browser to the `redirectUri` the backend returns (the AI
/// client's callback). Web-only — the connector flow runs in a browser.
class OAuthConsentScreen extends StatelessWidget {
  const OAuthConsentScreen({super.key, required this.requestId});

  final String requestId;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => OAuthConsentCubit(context.read<AuthRepository>()),
    child: _OAuthConsentScreenBody(requestId: requestId),
  );
}

class _OAuthConsentScreenBody extends StatefulWidget {
  const _OAuthConsentScreenBody({required this.requestId});

  final String requestId;

  @override
  State<_OAuthConsentScreenBody> createState() => _OAuthConsentScreenState();
}

class _OAuthConsentScreenState extends State<_OAuthConsentScreenBody> {
  OAuthConsentCubit get _consent => context.read<OAuthConsentCubit>();

  OAuthConsentInfo? _info;
  bool _loading = true;

  /// True once the request could not be loaded (unknown/expired link, or a
  /// transport error) — the screen shows the "please retry" state.
  bool _failed = false;

  /// True while a decision POST + browser redirect is in flight. Stays true
  /// after a successful decision (the tab is on its way to the AI client).
  bool _deciding = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.requestId.isEmpty) {
      setState(() {
        _failed = true;
        _loading = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final info = await _consent.info(widget.requestId);
      if (mounted) {
        setState(() {
          _info = info;
          _loading = false;
        });
      }
    } catch (_) {
      // A 404 (unknown/expired request) or any transport error resolves to the
      // same friendly "retry from your AI client" state.
      if (mounted) {
        setState(() {
          _failed = true;
          _loading = false;
        });
      }
    }
  }

  Future<void> _decide(bool approved) async {
    final info = _info;
    if (info == null || _deciding) return;
    setState(() => _deciding = true);
    try {
      final redirectUri = await _consent.decide(
        info.requestId,
        approved: approved,
        grantedScopes: info.scopes,
      );
      if (!mounted) return;
      // Hand the browser back to the AI client's callback. On web this is a hard
      // same-tab navigation that tears this page down; keep [_deciding] true so
      // no second decision can start while the redirect is in flight.
      final uri = Uri.tryParse(redirectUri);
      if (uri != null) {
        await launchUrl(
          uri,
          webOnlyWindowName: kIsWeb ? '_self' : null,
          mode: kIsWeb
              ? LaunchMode.platformDefault
              : LaunchMode.externalApplication,
        );
      }
    } on ApiFailure catch (f) {
      if (mounted) {
        setState(() => _deciding = false);
        showGlassErrorToast(context, context.t(f.message));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _deciding = false);
        showGlassErrorToast(context, context.t('errors.unexpected'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, viewport) {
            // Tall enough: the card fits the window and only the permission
            // list scrolls, so the decision stays in view. On a very short
            // window (a phone in landscape) the whole card scrolls instead.
            final fits = viewport.maxHeight >= _ConsentCard.minFittingHeight;
            final card = ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: _body(context, scrollList: fits),
            );
            return Center(
              child: fits
                  ? Padding(padding: const EdgeInsets.all(24), child: card)
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: card,
                    ),
            );
          },
        ),
      ),
    );
  }

  Widget _body(BuildContext context, {required bool scrollList}) {
    if (_loading) {
      return const SoftCard(
        padding: EdgeInsets.symmetric(vertical: 56),
        child: Center(child: HiveLoader()),
      );
    }
    if (_failed || _info == null) {
      return SoftCard(
        padding: const EdgeInsets.all(28),
        child: HiveEmptyState(
          title: context.t('oauthConsent.expired.title'),
          message: context.t('oauthConsent.expired.message'),
        ),
      );
    }
    return _ConsentCard(
      info: _info!,
      scrollList: scrollList,
      busy: _deciding,
      onAllow: () => _decide(true),
      onDeny: () => _decide(false),
    );
  }
}

/// The consent card itself: brand mark, "`<client>` wants to access your
/// Hinata account", the requested scopes and the redirect target, and
/// Allow/Deny.
///
/// The scopes sit in one inset list, reads first and changes second, so the
/// riskier half is easy to find. When [scrollList] is set the list is the only
/// part that scrolls: the card keeps to the window and Allow/Deny stay in view
/// however many scopes a client asks for.
class _ConsentCard extends StatelessWidget {
  const _ConsentCard({
    required this.info,
    required this.scrollList,
    required this.busy,
    required this.onAllow,
    required this.onDeny,
  });

  /// Below this window height the whole card scrolls instead of the list:
  /// the fixed parts alone take about 420 points.
  static const double minFittingHeight = 560;

  /// The scope list never grows past this, about six rows.
  static const double maxListHeight = 340;

  final OAuthConsentInfo info;
  final bool scrollList;
  final bool busy;
  final VoidCallback onAllow;
  final VoidCallback onDeny;

  @override
  Widget build(BuildContext context) {
    final organization = context.select(
      (AppConfigBloc bloc) => bloc.state.meta?.organizationName,
    );
    final product = organization ?? 'Hinata';
    final reads = [
      for (final scope in info.scopes)
        if (_isRead(scope)) scope,
    ];
    final changes = [
      for (final scope in info.scopes)
        if (!_isRead(scope)) scope,
    ];
    final list = _ScopeList(reads: reads, changes: changes, scroll: scrollList);
    return SoftCard(
      padding: const EdgeInsets.fromLTRB(28, 28, 28, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The card's copy already names the organization; the mark above it
          // saying "Hinata" is the contradiction this feature exists to fix —
          // and on a consent screen, showing whose instance is being authorized
          // is what lets someone recognize a page that is not theirs.
          const Center(
            child: OrgLogo(
              height: 36,
              maxWidth: 220,
              alignment: Alignment.center,
              fallback: HexMark(size: 36),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            context.t(
              'oauthConsent.title',
              variables: {'client': info.clientName},
            ),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            context.t(
              'oauthConsent.subtitle',
              variables: {'client': info.clientName, 'product': product},
            ),
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.inkSoft, fontSize: AppType.label),
          ),
          const SizedBox(height: 20),
          Text(
            context.t('oauthConsent.scopesHeader'),
            style: TextStyle(
              fontSize: AppType.caption,
              fontWeight: FontWeight.w700,
              color: AppColors.inkSoft,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 8),
          if (info.scopes.isEmpty)
            Text(
              context.t('oauthConsent.noScopes'),
              style: TextStyle(
                fontSize: AppType.label,
                color: AppColors.inkFaint,
              ),
            )
          else if (scrollList)
            // Capped as well, so a tall window keeps a compact card and the
            // list scrolls inside it.
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: maxListHeight),
                child: list,
              ),
            )
          else
            list,
          const SizedBox(height: 14),
          _RedirectNote(host: info.redirectHost),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: busy ? null : onAllow,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 15),
            ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: busy
                  ? SizedBox(
                      key: const ValueKey('loader'),
                      width: 22,
                      height: 22,
                      child: HiveLoader(
                        size: 22,
                        strokeWidth: 2,
                        color: AppColors.primary,
                      ),
                    )
                  : Text(
                      context.t('oauthConsent.allow'),
                      key: const ValueKey('label'),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
            ),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: busy ? null : onDeny,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.inkSoft,
              padding: const EdgeInsets.symmetric(vertical: 13),
            ),
            child: Text(context.t('oauthConsent.deny')),
          ),
        ],
      ),
    );
  }

  static bool _isRead(String scope) => scope.endsWith(':read');
}

/// The requested scopes as one inset list with a "change" and a "read"
/// section. Changes come first and each section says how many it holds, so
/// the rights that matter most are in view even when the list is capped.
/// Scrolls on its own (with a visible bar) when [scroll] is set.
class _ScopeList extends StatefulWidget {
  const _ScopeList({
    required this.reads,
    required this.changes,
    required this.scroll,
  });

  final List<String> reads;
  final List<String> changes;
  final bool scroll;

  @override
  State<_ScopeList> createState() => _ScopeListState();
}

class _ScopeListState extends State<_ScopeList> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[
      if (widget.changes.isNotEmpty) ...[
        _ScopeSection(
          label:
              '${context.t('oauthConsent.groupChange')} '
              '(${widget.changes.length})',
        ),
        for (final scope in widget.changes) _ScopeRow(scope: scope),
      ],
      if (widget.reads.isNotEmpty) ...[
        _ScopeSection(
          label:
              '${context.t('oauthConsent.groupRead')} '
              '(${widget.reads.length})',
        ),
        for (final scope in widget.reads) _ScopeRow(scope: scope),
      ],
    ];
    final column = Column(mainAxisSize: MainAxisSize.min, children: rows);
    return Container(
      key: const ValueKey('oauthConsent.scopeList'),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        border: Border.all(color: AppColors.hairline2),
      ),
      clipBehavior: Clip.antiAlias,
      child: widget.scroll
          ? Scrollbar(
              controller: _controller,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: _controller,
                padding: const EdgeInsets.only(bottom: 4),
                child: column,
              ),
            )
          : Padding(padding: const EdgeInsets.only(bottom: 4), child: column),
    );
  }
}

/// A small section label inside the scope list.
class _ScopeSection extends StatelessWidget {
  const _ScopeSection({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            label,
            style: TextStyle(
              fontSize: AppType.caption,
              fontWeight: FontWeight.w700,
              color: AppColors.inkFaint,
              letterSpacing: 0.2,
            ),
          ),
        ),
      ),
    );
  }
}

/// One requested scope on one line: a friendly label (from the shared
/// `pat.scope.*` keys, falling back to the raw id) with the mono scope id at
/// the end. Wraps instead of clipping at large text sizes.
class _ScopeRow extends StatelessWidget {
  const _ScopeRow({required this.scope});

  final String scope;

  @override
  Widget build(BuildContext context) {
    final key = patScopeKey(scope);
    final label = context.t(key);
    final title = Text(
      label == key ? scope : label,
      style: TextStyle(
        fontSize: AppType.label,
        fontWeight: FontWeight.w600,
        color: AppColors.ink,
      ),
    );
    final id = TextStyle(
      fontFamily: AppTheme.fontMono,
      fontSize: AppType.caption,
      color: AppColors.inkFaint,
    );
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // On a phone the id goes under the label: next to it, it would
            // break in the middle of the word.
            final stacked = constraints.maxWidth < _sideBySideMinWidth;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(
                    LucideIcons.check,
                    size: 15,
                    color: AppColors.success,
                  ),
                ),
                const SizedBox(width: 10),
                if (stacked)
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        title,
                        const SizedBox(height: 1),
                        Text(scope, style: id),
                      ],
                    ),
                  )
                else ...[
                  Expanded(flex: 3, child: title),
                  const SizedBox(width: 10),
                  // Flexible, at most two fifths of the row: at a large text
                  // size the id wraps at its end instead of squeezing the
                  // label.
                  Flexible(
                    flex: 2,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(scope, textAlign: TextAlign.end, style: id),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  /// Below this row width the scope id sits under its label.
  static const double _sideBySideMinWidth = 380;
}

/// The "you'll be sent back to `<host>`" reassurance line.
class _RedirectNote extends StatelessWidget {
  const _RedirectNote({required this.host});

  final String host;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(LucideIcons.externalLink, size: 15, color: AppColors.inkFaint),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            context.t('oauthConsent.redirectNote', variables: {'host': host}),
            style: TextStyle(
              fontSize: AppType.caption,
              color: AppColors.inkFaint,
            ),
          ),
        ),
      ],
    );
  }
}
