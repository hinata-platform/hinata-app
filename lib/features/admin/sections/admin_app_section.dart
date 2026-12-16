import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/i18n/i18n.dart';
import '../../../core/models/core_models.dart' show PlatformFlags;
import '../../../core/models/moderation_models.dart' show OpenWay;
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/hive_widgets.dart';
import '../admin_cards.dart';
import '../admin_form_helpers.dart';
import '../policy_controls.dart' show PolicySwitch;
import 'admin_moderation_entry.dart' show OpenWayLine, registrationIsOpen;
import 'admin_social_section.dart';
import '../../../core/theme/app_type.dart';

/// Platform settings served to the apps via /api/v1/meta: the minimum required
/// app version, the store links, how people sign in, and what this platform
/// offers.
class AdminAppSection extends StatefulWidget {
  const AdminAppSection({
    super.key,
    required this.settings,
    this.onOpenTimeTracking,
    this.onOpenConnect,
    this.shiftPlanningAvailable = true,
  });

  /// Opens Admin → Connect, which sign-in with Apple and Google needs first.
  final VoidCallback? onOpenConnect;

  final Map<String, dynamic> settings;

  /// Whether this server could run shift planning at all, from
  /// `/api/v1/meta`. False without a MongoDB replica set, because assigning a
  /// shift needs a transaction; the row then says why instead of offering a
  /// switch that could not take effect.
  final bool shiftPlanningAvailable;

  /// Opens Organisation, where time tracking is kept since HIN-129. The
  /// extended time-tracking flag is derived from that module's own settings, so
  /// this section can only point at it — a switch here would write somewhere
  /// the server does not read. Null for an admin without the organisation
  /// role: the row then reports the state and leads nowhere.
  final VoidCallback? onOpenTimeTracking;

  @override
  State<AdminAppSection> createState() => _AdminAppSectionState();
}

class _AdminAppSectionState extends State<AdminAppSection> {
  Map<String, dynamic> get _app =>
      (widget.settings['app'] ??= <String, dynamic>{}) as Map<String, dynamic>;

  Map<String, dynamic> get _flags =>
      (_app['featureFlags'] ??= <String, dynamic>{}) as Map<String, dynamic>;

  /// The project-template block, created on demand so a switch always has
  /// somewhere to write. Its one field is nullable on purpose: absent means
  /// "whatever `HINATA_PROJECT_TEMPLATES_ENABLED` says", which is how an
  /// operator keeps one answer across a fleet of servers.
  Map<String, dynamic> get _projectTemplates =>
      (widget.settings['projectTemplates'] ??= <String, dynamic>{})
          as Map<String, dynamic>;

  /// What the switch resolves to while nothing is stored — filled by the server
  /// on the way out, never written back.
  bool? get _projectTemplatesEffective =>
      (_projectTemplates['effective'] as Map<String, dynamic>?)?['enabled']
          as bool?;

  /// The shift planning block (HIN-49), on demand like the one above. Absent
  /// means "whatever `HINATA_SHIFTS_ENABLED` says".
  Map<String, dynamic> get _shifts =>
      (widget.settings['shifts'] ??= <String, dynamic>{})
          as Map<String, dynamic>;

  bool? get _shiftsEffective =>
      (_shifts['effective'] as Map<String, dynamic>?)?['enabled'] as bool?;

  /// Read-only here — the Organisation page owns these values.
  Map<String, dynamic> get _timeTracking =>
      widget.settings['timeTracking'] is Map<String, dynamic>
      ? widget.settings['timeTracking'] as Map<String, dynamic>
      : const {};

  @override
  Widget build(BuildContext context) {
    return AdminCards(
      cards: {
        'releases': AdminSectionCard(
          icon: LucideIcons.smartphone,
          title: context.t('admin.appReleases'),
          subtitle: context.t('admin.appReleasesHint'),
          children: [
            AdminField(
              label: context.t('admin.minVersion'),
              initialValue: (_app['minVersion'] as String?) ?? '',
              onChanged: (v) => _app['minVersion'] = v,
              hint: '1.0.0',
            ),
            AdminField(
              label: context.t('admin.privacyPolicyUrl'),
              initialValue: (_app['privacyPolicyUrl'] as String?) ?? '',
              onChanged: (v) => _app['privacyPolicyUrl'] = v,
              hint: 'https://example.com/privacy',
              keyboardType: TextInputType.url,
            ),
            AdminField(
              label: context.t('admin.iosStoreUrl'),
              initialValue: (_app['iosStoreUrl'] as String?) ?? '',
              onChanged: (v) => _app['iosStoreUrl'] = v,
              hint: 'https://apps.apple.com/app/id000000000',
              keyboardType: TextInputType.url,
            ),
            AdminField(
              label: context.t('admin.androidStoreUrl'),
              initialValue: (_app['androidStoreUrl'] as String?) ?? '',
              onChanged: (v) => _app['androidStoreUrl'] = v,
              hint:
                  'https://play.google.com/store/apps/details?id=hn.asta.hinata',
              keyboardType: TextInputType.url,
            ),
            AdminField(
              label: context.t('admin.macosStoreUrl'),
              initialValue: (_app['macosStoreUrl'] as String?) ?? '',
              onChanged: (v) => _app['macosStoreUrl'] = v,
              hint: 'https://apps.apple.com/app/id000000000',
              keyboardType: TextInputType.url,
            ),
            AdminField(
              label: context.t('admin.windowsStoreUrl'),
              initialValue: (_app['windowsStoreUrl'] as String?) ?? '',
              onChanged: (v) => _app['windowsStoreUrl'] = v,
              hint: 'https://apps.microsoft.com/detail/XXXXXXXXXXXX',
              keyboardType: TextInputType.url,
            ),
            AdminField(
              label: context.t('admin.linuxStoreUrl'),
              initialValue: (_app['linuxStoreUrl'] as String?) ?? '',
              onChanged: (v) => _app['linuxStoreUrl'] = v,
              hint: 'https://flathub.org/apps/com.example.app',
              keyboardType: TextInputType.url,
            ),
          ],
        ),
        'signIn': AdminSectionCard(
          icon: LucideIcons.lockKeyhole,
          title: context.t('admin.authTitle'),
          subtitle: context.t('admin.authHint'),
          children: [
            _PlatformToggle(
              title: context.t('admin.localAuthTitle'),
              description: context.t('admin.localAuthHint'),
              value: _app['localAuthEnabled'] != false,
              onChanged: (v) => setState(() => _app['localAuthEnabled'] = v),
            ),
            const SizedBox(height: 14),
            _PlatformToggle(
              title: context.t('admin.registrationTitle'),
              description: context.t('admin.registrationHint'),
              value: _app['registrationEnabled'] != false,
              onChanged: (v) => setState(() => _app['registrationEnabled'] = v),
            ),
            const SizedBox(height: 14),
            _PlatformToggle(
              title: context.t('admin.approvalTitle'),
              description: context.t('admin.approvalHint'),
              value: _app['requireAdminApproval'] == true,
              onChanged: (v) =>
                  setState(() => _app['requireAdminApproval'] = v),
            ),
            // The same line Moderation shows first while this way is open
            // (HIN-175).
            if (registrationIsOpen(_app)) ...[
              const SizedBox(height: 14),
              const OpenWayLine(way: OpenWay(way: 'registration')),
            ],
          ],
        ),
        'social': AdminSocialCard(
          settings: widget.settings,
          onChanged: () => setState(() {}),
          onOpenConnect: widget.onOpenConnect,
        ),
        'platform': AdminSectionCard(
          icon: LucideIcons.slidersHorizontal,
          title: context.t('admin.platformTitle'),
          subtitle: context.t('admin.platformHint'),
          children: [
            _PlatformToggle(
              title: context.t('admin.multiAssigneeTitle'),
              description: context.t('admin.multiAssigneeHint'),
              value: _flags[PlatformFlags.multiAssignee] == true,
              onChanged: (v) =>
                  setState(() => _flags[PlatformFlags.multiAssignee] = v),
            ),
            const SizedBox(height: 14),
            _PlatformToggle(
              title: context.t('admin.emailReplyTitle'),
              description: context.t('admin.emailReplyHint'),
              value: _flags[PlatformFlags.emailReply] == true,
              onChanged: (v) =>
                  setState(() => _flags[PlatformFlags.emailReply] = v),
            ),
            const SizedBox(height: 14),
            // A stored override like the project templates below, not a raw
            // flag: the server derives `shift_planning` from this block and
            // keeps it off without transactions whatever is stored here.
            if (widget.shiftPlanningAvailable)
              PolicySwitch(
                key: const ValueKey('shiftPlanningSwitch'),
                title: context.t('admin.shiftPlanning.label'),
                description: context.t('admin.shiftPlanning.desc'),
                value: _shifts['enabled'] as bool?,
                effective: _shiftsEffective,
                onChanged: (v) => setState(() => _shifts['enabled'] = v),
              )
            else
              _PlatformRow(
                key: const ValueKey('shiftPlanningUnavailable'),
                title: context.t('admin.shiftPlanning.label'),
                description: context.t('admin.shiftPlanning.unavailable'),
                trailing: const _StateChip(on: false),
              ),
            const SizedBox(height: 14),
            // Listed here because this is where an admin looks for platform
            // behaviour, but it is not switched here: the flag reported by
            // /meta is derived from the time-tracking module's own policies,
            // and it shares a screen with the co-determination notes that
            // belong beside it.
            _PlatformLink(
              title: context.t('admin.timeTracking.advancedTitle'),
              description: context.t('admin.timeTracking.advancedFromSection'),
              // The stored value when an admin has decided one, otherwise what
              // the environment resolves to. Reading only the stored field
              // showed "off" on every instance that had never saved the
              // section — including one an operator had switched on through
              // HINATA_TIME_TRACKING_ADVANCED_ENABLED.
              state:
                  _timeTracking['advancedEnabled'] as bool? ??
                  (_timeTracking['effective']
                          as Map<String, dynamic>?)?['advancedEnabled']
                      as bool?,
              onOpen: widget.onOpenTimeTracking,
            ),
            const SizedBox(height: 14),
            // Here rather than in a card of its own: it is one switch, and it
            // answers the same question as the two above it — what this
            // platform offers. A card holding a single row read as a heading
            // with a footnote.
            PolicySwitch(
              key: const ValueKey('projectTemplatesSwitch'),
              title: context.t('admin.projectTemplates.enabledTitle'),
              description: context.t('admin.projectTemplates.enabledHint'),
              value: _projectTemplates['enabled'] as bool?,
              effective: _projectTemplatesEffective,
              onChanged: (v) =>
                  setState(() => _projectTemplates['enabled'] = v),
            ),
          ],
        ),
      },
    );
  }
}

/// A labeled platform-behaviour switch (title + explanatory description).
class _PlatformToggle extends StatelessWidget {
  const _PlatformToggle({
    required this.title,
    required this.description,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String description;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => _PlatformRow(
    title: title,
    description: description,
    trailing: HiveSwitch(value: value, onChanged: onChanged),
  );
}

/// A row that *points at* a setting instead of being it: it reports the state
/// and opens the section that owns it.
///
/// Separate from [_PlatformToggle] rather than a mode of it. One widget with a
/// switch callback and an open callback, only one of which is ever called, made
/// every caller pass a no-op to satisfy a `required` parameter documented as
/// dead — and nothing would have stopped the next caller passing a real handler
/// and wondering why it never fired.
class _PlatformLink extends StatelessWidget {
  const _PlatformLink({
    required this.title,
    required this.description,
    required this.state,
    required this.onOpen,
  });

  final String title;
  final String description;

  /// The value in force, or null when nothing here decides it — a flag left to
  /// the deployment's environment is neither on nor off from this screen.
  final bool? state;

  /// Null where there is nowhere to go — then the row reports the state and
  /// draws no chevron, rather than offering a journey it cannot make.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final row = _PlatformRow(
      title: title,
      description: description,
      // Bounded so a long translation of "on"/"off" ellipsizes instead of
      // pushing the chevron off a narrow phone.
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 130),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: _StateChip(on: state)),
            if (onOpen != null) ...[
              const SizedBox(width: 6),
              Icon(forwardChevron(context), size: 18, color: AppColors.inkSoft),
            ],
          ],
        ),
      ),
    );
    if (onOpen == null) return row;
    // The Material has to sit ABOVE the InkWell: a splash paints on the nearest
    // ancestor Material, and the card behind this row paints opaquely, so an
    // InkWell with the Material below it ripples where nobody can see it.
    return Material(
      color: Colors.transparent,
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onOpen,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: row,
          ),
        ),
      ),
    );
  }
}

/// The shared frame both of the rows above draw.
class _PlatformRow extends StatelessWidget {
  const _PlatformRow({
    super.key,
    required this.title,
    required this.description,
    required this.trailing,
  });

  final String title;
  final String description;
  final Widget trailing;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: AppType.body,
                fontWeight: FontWeight.w600,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              description,
              style: TextStyle(
                fontSize: AppType.label,
                color: AppColors.inkSoft,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(width: 12),
      trailing,
    ],
  );
}

/// The current state of a setting that is configured elsewhere.
class _StateChip extends StatelessWidget {
  const _StateChip({required this.on});

  /// On, off, or — null — decided somewhere this screen cannot see, which is a
  /// third state and not a synonym for off.
  final bool? on;

  @override
  Widget build(BuildContext context) {
    final lit = on == true;
    final known = on != null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: lit ? AppColors.accentSoft : AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: lit ? AppColors.accentLine : AppColors.hairline2,
        ),
      ),
      child: Text(
        context.t(
          !known
              ? 'admin.envDefault'
              : lit
              ? 'admin.stateOn'
              : 'admin.stateOff',
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: AppType.caption,
          fontWeight: FontWeight.w600,
          color: lit ? AppColors.accentInk : AppColors.inkSoft,
        ),
      ),
    );
  }
}
