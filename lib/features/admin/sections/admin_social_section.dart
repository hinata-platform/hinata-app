import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/i18n/i18n.dart';
import '../../../core/models/moderation_models.dart' show OpenWay;
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_type.dart';
import '../../../core/widgets/hive_widgets.dart' show forwardChevron;
import '../../sprint/modals/glass_modal.dart'
    show GlassToastKind, showGlassToast;
import '../admin_form_helpers.dart';
import 'admin_moderation_entry.dart' show OpenWayLine, instanceApprovalOn;

/// Sign-in with Apple and Google (HP-25, SPEC 6.5): two switches, who comes in
/// without approval, and what Connect has to offer first.
///
/// The server holds the rules and refuses what breaks them; this card shows
/// them before a save does. Google never runs without Apple (App Review 4.8),
/// so switching Google on brings Apple with it, and Apple stays on while Google
/// is. A switch comes on only while Connect offers that provider to this
/// server; one that is on can always go off.
class AdminSocialCard extends StatefulWidget {
  const AdminSocialCard({
    super.key,
    required this.settings,
    this.onChanged,
    this.onOpenConnect,
  });

  /// The whole settings draft: the switches live in its `app` block, and the
  /// answer to a save may carry `appleEnabledForGoogle` at the top.
  final Map<String, dynamic> settings;

  /// Called after every change to the draft.
  final VoidCallback? onChanged;

  /// Opens Admin → Connect. Null where this admin cannot go there: then the
  /// sentence about Connect stands without a link.
  final VoidCallback? onOpenConnect;

  @override
  State<AdminSocialCard> createState() => _AdminSocialCardState();
}

class _AdminSocialCardState extends State<AdminSocialCard> {
  /// The server stores at most this many (`@Size(max = 100)`).
  static const _domainsMax = 100;

  /// Apple came on in this draft because Google did.
  bool _appleCameWithGoogle = false;

  Map<String, dynamic> get _app =>
      (widget.settings['app'] ??= <String, dynamic>{}) as Map<String, dynamic>;

  bool get _apple => _app['socialAppleEnabled'] == true;
  bool get _google => _app['socialGoogleEnabled'] == true;

  /// What Connect offers this server right now, filled in by the server and
  /// never stored.
  List<String> get _offered => [
    ...((_app['socialConnectProviders'] as List?) ?? const [])
        .whereType<String>(),
  ];

  String get _domains => ((_app['socialAllowedDomains'] as List?) ?? const [])
      .whereType<String>()
      .join(', ');

  void _set(void Function() change) {
    setState(change);
    widget.onChanged?.call();
  }

  void _setApple(bool on) => _set(() {
    _app['socialAppleEnabled'] = on;
    if (!on) _appleCameWithGoogle = false;
  });

  void _setGoogle(bool on) {
    final bringsApple = on && !_apple;
    _set(() {
      _app['socialGoogleEnabled'] = on;
      if (bringsApple) {
        _app['socialAppleEnabled'] = true;
        _appleCameWithGoogle = true;
      }
    });
    if (bringsApple) {
      showGlassToast(
        context,
        context.t('admin.app.social.appleEnabledToast'),
        kind: GlassToastKind.info,
      );
    }
  }

  /// Commas, spaces or new lines between them; a leading @ is dropped, as the
  /// server does it.
  void _putDomains(String text) => _set(() {
    _app['socialAllowedDomains'] = <String>{
      for (final part in text.split(RegExp(r'[,;\s]+')))
        if (part.replaceFirst('@', '').trim().toLowerCase() case final domain
            when domain.isNotEmpty)
          domain,
    }.take(_domainsMax).toList();
  });

  @override
  Widget build(BuildContext context) {
    final offered = _offered;
    final appleOffered = offered.contains('apple');
    final googleOffered = offered.contains('google');
    final appleLocked = _apple && _google;

    final appleChange = appleLocked || (!_apple && !appleOffered)
        ? null
        : _setApple;
    // Google on brings Apple with it, so it needs Apple offered as well.
    final googleChange =
        !_google && !(googleOffered && (_apple || appleOffered))
        ? null
        : _setGoogle;

    final withGoogle =
        _google &&
        (_appleCameWithGoogle ||
            widget.settings['appleEnabledForGoogle'] == true);
    final connectNote = !appleOffered
        ? 'admin.app.social.connectRequired'
        : !googleOffered
        ? 'admin.app.social.googleNotOffered'
        : null;
    final gate = instanceApprovalOn(_app);

    return AdminSectionCard(
      icon: LucideIcons.keyRound,
      title: context.t('admin.app.social.title'),
      subtitle: context.t('admin.app.social.hint'),
      children: [
        AdminToggle(
          label: context.t('admin.app.social.apple'),
          subtitle: context.t(
            appleLocked
                ? 'admin.app.social.appleLocked'
                : 'admin.app.social.appleHint',
          ),
          value: _apple,
          onChanged: appleChange,
        ),
        AdminToggle(
          label: context.t('admin.app.social.google'),
          subtitle: context.t('admin.app.social.googleHint'),
          value: _google,
          onChanged: googleChange,
        ),
        if (withGoogle) ...[
          const SizedBox(height: 10),
          AdminNote(
            text: context.t('admin.app.social.appleWithGoogle'),
            icon: LucideIcons.info,
            tone: AdminNoteTone.info,
          ),
        ],
        if (connectNote != null) ...[
          const SizedBox(height: 10),
          AdminNote(
            text: context.t(connectNote),
            icon: LucideIcons.plugZap,
            tone: AdminNoteTone.info,
          ),
          if (widget.onOpenConnect != null) ...[
            const SizedBox(height: 6),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: widget.onOpenConnect,
                icon: Icon(forwardChevron(context), size: 16),
                iconAlignment: IconAlignment.end,
                label: Text(context.t('admin.app.social.openConnect')),
              ),
            ),
          ],
        ],
        if (_apple || _google) ...[
          const SizedBox(height: 14),
          if (gate)
            AdminNote(
              text: context.t('admin.app.social.instanceGate'),
              icon: LucideIcons.userCheck,
              tone: AdminNoteTone.info,
            )
          else ...[
            TextFormField(
              initialValue: _domains,
              autocorrect: false,
              keyboardType: TextInputType.url,
              style: TextStyle(fontSize: AppType.body, color: AppColors.ink),
              decoration: adminInputDecoration(
                context,
                label: context.t('admin.app.social.domains'),
                hint: 'example.org',
                helper: context.t('admin.app.social.domainsHint'),
              ),
              onChanged: _putDomains,
            ),
            // The server counts this way as open by the Apple switch: Google
            // never runs without it.
            if (_apple && _domains.isEmpty) ...[
              const SizedBox(height: 10),
              const OpenWayLine(way: OpenWay(way: 'social')),
            ],
          ],
        ],
      ],
    );
  }
}
