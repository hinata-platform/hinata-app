import 'package:equatable/equatable.dart';

import 'work_models.dart' show Project, RelativeDateBasis;

/// Well-known platform feature-flag keys (admin-configurable in Adminbereich →
/// App). All default to OFF when absent, keeping the platform Jira-conform until
/// an admin opts in.
class PlatformFlags {
  PlatformFlags._();

  /// Allow assigning multiple people to an issue (off → single assignee).
  static const multiAssignee = 'multi_assignee';

  /// Allow replying by e-mail to the original sender of an email-to-ticket
  /// issue (surfaces the "Reply by email" action on such issues).
  static const emailReply = 'emailReply';

  /// Expose the embedded MCP server surface: Personal Access Token management in
  /// account settings (and the admin MCP configuration section).
  static const mcp = 'mcp';

  /// Expose the extended time-tracking module (timer, policies, approvals,
  /// reports, billing). Off → the plain timesheet stays exactly as it is and
  /// the server answers every extended route with 404 `error.feature.disabled`.
  /// Configured on the Organisation page (org admins), not in the raw flag editor.
  static const advancedTimeTracking = 'advanced_time_tracking';

  /// Expose absence management 2.0: absence types with their own rules, yearly
  /// entitlements, balances and (from A2) requests. Its own switch beside the
  /// one above, configured on the Organisation page, and nested under
  /// it: the server only reports this on when the extended module is on too,
  /// because every day it counts comes from a working pattern, a holiday
  /// calendar and the capacity built on them. Off → the routes answer 404
  /// `error.feature.disabled` and absences stay what they were: a span
  /// somebody enters that shapes capacity.
  static const absenceManagement = 'absence_management';

  /// Expose billing (HIN-96): hourly rates, the money reports and invoices.
  /// Switched on by an organisation admin under Zeiterfassung, and nested
  /// under the extended module like absence management: the server only
  /// reports it on while that module is on too. Off → no amount appears
  /// anywhere and `/api/v1/billing/**` answers 404 `error.feature.disabled`.
  static const billing = 'billing';

  /// Expose project templates and deadlines kept as an offset from a project's
  /// event date: copying a project, marking one as a template, creating a
  /// project from one, and moving an event date with a preview of the
  /// deadlines that follow. Configured in Adminbereich → App, not in the raw
  /// flag editor. Off → none of those entries exist and the server answers the
  /// module's routes with 404 `error.feature.disabled`.
  static const projectTemplates = 'project_templates';

  /// Expose shift planning: events with shifts people sign up for, a planning
  /// view and a calendar under "Schichten". Configured in Adminbereich → App.
  /// The server only reports it on while MongoDB transactions are available
  /// (a replica set), see [ServerMeta.shiftPlanningAvailable]. Off → no nav
  /// entry, the `/shifts` routes show the shell's not-found page and the
  /// server answers the module's routes with 404 `error.feature.disabled`.
  static const shiftPlanning = 'shift_planning';
}

/// Sign-in with Apple and Google (HP-25): the providers this app knows, in
/// the order they are shown, Apple first.
const socialProviderOrder = ['apple', 'google'];

/// The providers in `/api/v1/meta` `socialSignIn {enabled, providers}`, with
/// App Review guideline 4.8 applied here as well as on the server: Google is
/// only ever offered together with Apple. A server that reports Google alone
/// (an old or changed self-hosted one) gets no social button at all. A server
/// that predates the field, or sends anything malformed, offers nothing.
List<String> coupledSocialProviders(Object? json) {
  if (json is! Map || json['enabled'] != true) return const [];
  final providers = json['providers'];
  if (providers is! List) return const [];
  final offered = [
    for (final p in socialProviderOrder)
      if (providers.contains(p)) p,
  ];
  if (!offered.contains('apple')) return const [];
  return List.unmodifiable(offered);
}

/// Server metadata from GET /api/v1/meta (version gate, branding, flags).
class ServerMeta extends Equatable {
  const ServerMeta({
    required this.serverVersion,
    required this.minAppVersion,
    required this.setupCompleted,
    this.organizationName,
    this.logoUrl,
    this.privacyPolicyUrl = '',
    this.iosStoreUrl = '',
    this.androidStoreUrl = '',
    this.macosStoreUrl = '',
    this.windowsStoreUrl = '',
    this.linuxStoreUrl = '',
    this.featureFlags = const {},
    this.localAuthEnabled = true,
    this.registrationEnabled = true,
    this.adminApprovalRequired = false,
    this.passwordMinLength = 10,
    this.uploadLimits = const UploadLimits(),
    this.defaultDeadlineBasis = RelativeDateBasis.calendar,
    this.shiftPlanningAvailable = true,
    this.moderation = const ModerationMeta(),
    this.socialProviders = const [],
  });

  final String serverVersion;
  final String minAppVersion;
  final bool setupCompleted;
  final String? organizationName;
  final String? logoUrl;
  final String privacyPolicyUrl;

  /// App-store listings the update gate links to, by platform. Configured in
  /// the admin area; blank when not set.
  final String iosStoreUrl;
  final String androidStoreUrl;
  final String macosStoreUrl;
  final String windowsStoreUrl;

  /// Linux has no single store, so this is whatever the operator ships from —
  /// a Flathub page, their own download page, a distribution's listing.
  final String linuxStoreUrl;
  final Map<String, bool> featureFlags;

  /// Whether local email/password auth (sign-in, sign-up, forgot-password) is
  /// enabled. Off → the login screen shows SSO only. Defaults true for
  /// backward-compatibility with servers that predate the flag.
  final bool localAuthEnabled;

  /// Whether the public self-registration (sign-up) flow is open.
  final bool registrationEnabled;

  /// Whether a verified sign-up still needs admin approval (shown as a hint on
  /// the sign-up screen).
  final bool adminApprovalRequired;

  /// Minimum password length the server enforces for local accounts (sign-up,
  /// reset, invite acceptance). Defaults to 10 for servers that predate the
  /// field so the client stays in sync with the backend policy.
  final int passwordMinLength;
  final UploadLimits uploadLimits;

  /// How a new relative deadline counts where a project does not say, the
  /// organisation's default. Calendar days on a server that predates the
  /// field. Read through [deadlineBasisFor].
  final RelativeDateBasis defaultDeadlineBasis;

  /// Whether this server could run shift planning at all. False when MongoDB
  /// runs without a replica set, because assigning a shift needs a
  /// transaction; the admin switch then shows why instead of a toggle. True
  /// on a server that predates the field.
  final bool shiftPlanningAvailable;

  /// Reporting, blocking and the operator's contact for reports (HIN-26).
  final ModerationMeta moderation;

  /// Sign-in with Apple and Google the server offers (HP-25): `[]`,
  /// `['apple']` or `['apple', 'google']`, never Google alone, see
  /// [coupledSocialProviders]. Empty on a server that predates the field.
  final List<String> socialProviders;

  factory ServerMeta.fromJson(Map<String, dynamic> json) => ServerMeta(
    serverVersion: json['serverVersion'] as String? ?? '0.0.0',
    minAppVersion: json['minAppVersion'] as String? ?? '0.0.0',
    setupCompleted: json['setupCompleted'] as bool? ?? false,
    organizationName: json['organizationName'] as String?,
    logoUrl: (json['logoUrl'] as String?)?.trim().isEmpty ?? true
        ? null
        : (json['logoUrl'] as String).trim(),
    privacyPolicyUrl: json['privacyPolicyUrl'] as String? ?? '',
    iosStoreUrl: json['iosStoreUrl'] as String? ?? '',
    androidStoreUrl: json['androidStoreUrl'] as String? ?? '',
    macosStoreUrl: json['macosStoreUrl'] as String? ?? '',
    windowsStoreUrl: json['windowsStoreUrl'] as String? ?? '',
    linuxStoreUrl: json['linuxStoreUrl'] as String? ?? '',
    featureFlags: (json['featureFlags'] as Map<String, dynamic>? ?? {}).map(
      (k, v) => MapEntry(k, v == true),
    ),
    localAuthEnabled: json['localAuthEnabled'] as bool? ?? true,
    registrationEnabled: json['registrationEnabled'] as bool? ?? true,
    adminApprovalRequired: json['adminApprovalRequired'] as bool? ?? false,
    passwordMinLength: (json['passwordMinLength'] as num?)?.toInt() ?? 10,
    uploadLimits: json['uploadLimits'] is Map<String, dynamic>
        ? UploadLimits.fromJson(json['uploadLimits'] as Map<String, dynamic>)
        : const UploadLimits(),
    defaultDeadlineBasis: RelativeDateBasis.fromWire(
      json['defaultDeadlineBasis'] as String?,
    ),
    shiftPlanningAvailable: json['shiftPlanningAvailable'] as bool? ?? true,
    moderation: json['moderation'] is Map<String, dynamic>
        ? ModerationMeta.fromJson(json['moderation'] as Map<String, dynamic>)
        : const ModerationMeta(),
    socialProviders: coupledSocialProviders(json['socialSignIn']),
  );

  bool isFlagEnabled(String flag) => featureFlags[flag] ?? false;

  /// Multiple assignees per issue (default off → single-assignee, Jira-style).
  bool get multiAssignee => isFlagEnabled(PlatformFlags.multiAssignee);

  /// Reply-by-email to the sender of email-to-ticket issues (default off).
  bool get emailReply => isFlagEnabled(PlatformFlags.emailReply);

  /// The extended time-tracking module (default off). The base timesheet is
  /// always available; this only decides whether the module's routes, nav entry
  /// and endpoints exist for this client.
  bool get advancedTimeTracking =>
      isFlagEnabled(PlatformFlags.advancedTimeTracking);

  /// Absence management 2.0 (default off). The server only reports this on
  /// while the extended module above is on too, so a screen may read it alone
  /// and does not have to check both.
  bool get absenceManagement => isFlagEnabled(PlatformFlags.absenceManagement);

  /// Billing (default off); only ever on with the extended module.
  bool get billing => isFlagEnabled(PlatformFlags.billing);

  /// Project templates and relative deadlines (default off). Decides whether
  /// the copy and template entries exist at all and whether a deadline can be
  /// kept as an offset; the projects themselves are unaffected either way.
  bool get projectTemplates => isFlagEnabled(PlatformFlags.projectTemplates);

  /// Shift planning (default off). Decides whether the "Schichten" nav entry
  /// and the `/shifts` routes exist for this client.
  bool get shiftPlanning => isFlagEnabled(PlatformFlags.shiftPlanning);

  /// Whether this server moderates: reporting and blocking are offered only
  /// then. Not a switch; a server that predates moderation sends nothing.
  bool get supportsModeration => moderation.version >= 1;

  @override
  List<Object?> get props => [
    serverVersion,
    minAppVersion,
    setupCompleted,
    organizationName,
    logoUrl,
    privacyPolicyUrl,
    iosStoreUrl,
    androidStoreUrl,
    macosStoreUrl,
    windowsStoreUrl,
    linuxStoreUrl,
    localAuthEnabled,
    registrationEnabled,
    adminApprovalRequired,
    passwordMinLength,
    // Both were missing here, and a value left out of `props` is a value the UI
    // never hears about: an admin flipping a feature flag (or raising an upload
    // limit) produced a ServerMeta *equal* to the old one, so every bloc
    // listener and `context.watch` saw no change and nothing rebuilt.
    featureFlags,
    uploadLimits,
    defaultDeadlineBasis,
    shiftPlanningAvailable,
    moderation,
    socialProviders,
  ];
}

/// How a new relative deadline counts for [project]: the project's own
/// basis, else the organisation's default from [meta], else calendar days.
///
/// The one place the deadline editors (create sheet, detail sheet, bulk edit)
/// ask, so the fallback order cannot drift apart between them.
RelativeDateBasis deadlineBasisFor(Project? project, ServerMeta? meta) {
  final organisation = meta?.defaultDeadlineBasis ?? RelativeDateBasis.calendar;
  return project?.effectiveDeadlineBasis(organisation) ?? organisation;
}

/// Outcome of a one-off reachability probe of a *candidate* server — a timed
/// `GET /api/v1/meta` against a URL the app is not yet connected to. Powers the
/// "add server" connection test (latency, TLS, version) before committing to a
/// switch. See [MetaRepository.probeServer].
class ServerProbe {
  const ServerProbe({
    required this.ms,
    required this.version,
    required this.tls,
    required this.setupCompleted,
    this.org,
  });

  /// Round-trip latency to the meta endpoint, in milliseconds.
  final int ms;

  /// The server's reported version (e.g. `2.8.0`).
  final String version;

  /// Whether the probe reached the server over HTTPS.
  final bool tls;

  /// Whether first-run setup has been completed on this server.
  final bool setupCompleted;

  /// The organization name, when the server advertises one.
  final String? org;
}

/// What a server says about moderation before anyone signs in (HIN-26): which
/// version of reporting and blocking it speaks, and whom the operator names for
/// reports. A server that predates moderation sends nothing, which reads as
/// version 0 with no contact.
class ModerationMeta extends Equatable {
  const ModerationMeta({
    this.version = 0,
    this.contactEmail,
    this.imprintUrl,
    this.contactMissing = false,
    this.rulesVersion,
    this.rulesUrl,
  });

  final int version;

  /// Where reports and questions about moderation go.
  final String? contactEmail;

  /// The operator's imprint.
  final String? imprintUrl;

  /// No contact for reports is named yet; the admin area warns until there is.
  final bool contactMissing;

  /// The current version of the house rules (HIN-175); null on a server
  /// without them.
  final int? rulesVersion;

  /// The house rules as a page anybody can open, without an account.
  final String? rulesUrl;

  static String? _text(Object? value) {
    final text = (value as String?)?.trim();
    return text == null || text.isEmpty ? null : text;
  }

  factory ModerationMeta.fromJson(Map<String, dynamic> json) => ModerationMeta(
    version: (json['version'] as num?)?.toInt() ?? 0,
    contactEmail: _text(json['contactEmail']),
    imprintUrl: _text(json['imprintUrl']),
    contactMissing: json['contactMissing'] as bool? ?? false,
    rulesVersion: (json['rulesVersion'] as num?)?.toInt(),
    rulesUrl: _text(json['rulesUrl']),
  );

  @override
  List<Object?> get props => [
    version,
    contactEmail,
    imprintUrl,
    contactMissing,
    rulesVersion,
    rulesUrl,
  ];
}

/// Attachment upload constraints supplied by the server so the client can
/// validate a selection before sending. Defaults mirror the server defaults.
class UploadLimits extends Equatable {
  const UploadLimits({
    this.maxFileMb = 25,
    this.maxFiles = 10,
    this.maxRequestMb = 100,
    this.allowedContentTypes = const [],
  });

  /// Max size of a single file, in megabytes.
  final int maxFileMb;

  /// Max number of files per upload batch.
  final int maxFiles;

  /// Max aggregate size of one upload batch, in megabytes.
  final int maxRequestMb;

  /// Allowed MIME types; empty means "trust the server to reject".
  final List<String> allowedContentTypes;

  int get maxFileBytes => maxFileMb * 1024 * 1024;
  int get maxRequestBytes => maxRequestMb * 1024 * 1024;

  factory UploadLimits.fromJson(Map<String, dynamic> json) => UploadLimits(
    maxFileMb: json['maxFileMb'] as int? ?? 25,
    maxFiles: json['maxFiles'] as int? ?? 10,
    maxRequestMb: json['maxRequestMb'] as int? ?? 100,
    allowedContentTypes:
        ((json['allowedContentTypes'] as List<dynamic>?) ?? const [])
            .map((e) => e.toString())
            .toList(growable: false),
  );

  @override
  List<Object?> get props => [
    maxFileMb,
    maxFiles,
    maxRequestMb,
    allowedContentTypes,
  ];
}

class AuthUser extends Equatable {
  const AuthUser({
    required this.id,
    required this.email,
    required this.username,
    required this.displayName,
    required this.roles,
    this.avatarUrl,
    this.title,
    this.pronouns,
    this.locale = 'en',
    this.rulesPending = false,
    this.rulesVersion,
  });

  final String id;
  final String email;
  final String username;
  final String displayName;
  final Set<String> roles;
  final String? avatarUrl;
  final String? title;
  final String? pronouns;
  final String locale;

  /// Whether this person still has to accept the house rules before going on
  /// (HIN-175). False on a server without them.
  final bool rulesPending;

  /// The current version of the house rules, as the server said at sign-in.
  final int? rulesVersion;

  bool get isAdmin => roles.contains('ADMIN');

  /// Runs the organisation's time, absence and billing side (`ORG_ADMIN`).
  /// Independent of [isAdmin]: neither role implies the other, and neither
  /// opens anybody's projects.
  bool get isOrgAdmin => roles.contains('ORG_ADMIN');

  /// Reviews reported content and decides on it (`MODERATOR`, HIN-26). Sees
  /// only what was reported; independent of [isAdmin] like the role above.
  bool get isModerator => roles.contains('MODERATOR');

  factory AuthUser.fromJson(Map<String, dynamic> json) => AuthUser(
    id: json['id'] as String,
    email: json['email'] as String,
    username: json['username'] as String,
    displayName: json['displayName'] as String? ?? json['username'] as String,
    roles: ((json['roles'] as List<dynamic>?) ?? []).cast<String>().toSet(),
    avatarUrl: json['avatarUrl'] as String?,
    title: json['title'] as String?,
    pronouns: json['pronouns'] as String?,
    locale: json['locale'] as String? ?? 'en',
    rulesPending: json['rulesPending'] as bool? ?? false,
    rulesVersion: (json['rulesVersion'] as num?)?.toInt(),
  );

  @override
  List<Object?> get props => [
    id,
    email,
    username,
    displayName,
    roles,
    title,
    pronouns,
    rulesPending,
    rulesVersion,
  ];
}

/// Outcome of a password login: either a token pair (+ user), or a 2FA
/// challenge carrying the short-lived [mfaToken] the caller completes with a
/// TOTP / recovery code before a real session is issued.
class LoginResult {
  const LoginResult._({
    required this.mfaRequired,
    this.access,
    this.refresh,
    this.user,
    this.mfaToken,
    this.link,
  });

  factory LoginResult.tokens({
    required String access,
    required String refresh,
    required AuthUser user,
    SocialLinkResult? link,
  }) => LoginResult._(
    mfaRequired: false,
    access: access,
    refresh: refresh,
    user: user,
    link: link,
  );

  factory LoginResult.twoFactor(String mfaToken) =>
      LoginResult._(mfaRequired: true, mfaToken: mfaToken);

  final bool mfaRequired;
  final String? access;
  final String? refresh;
  final AuthUser? user;
  final String? mfaToken;

  /// What came of the link pledge the sign-in carried, or null without one.
  final SocialLinkResult? link;
}

/// What came of a link pledge carried into a sign-in (HP-71): [provider]
/// linked, or, with [refused] set, the reason nothing was.
class SocialLinkResult extends Equatable {
  const SocialLinkResult({this.provider, this.refused});

  /// The answer of `/api/v1/auth/login` or `/api/v1/auth/2fa`, or null when
  /// the sign-in carried no pledge.
  static SocialLinkResult? fromJson(Map<String, dynamic> json) {
    final linked = json['linkedProvider'];
    final refused = json['linkRefused'];
    if (linked is String) return SocialLinkResult(provider: linked);
    if (refused is String) return SocialLinkResult(refused: refused);
    return null;
  }

  final String? provider;
  final String? refused;

  bool get linked => refused == null && provider != null;

  @override
  List<Object?> get props => [provider, refused];
}

class DirectoryUser extends Equatable {
  const DirectoryUser({
    required this.id,
    required this.username,
    required this.displayName,
    this.avatarUrl,
    this.title,
    this.pronouns,
  });

  final String id;
  final String username;
  final String displayName;
  final String? avatarUrl;
  final String? title;
  final String? pronouns;

  factory DirectoryUser.fromJson(Map<String, dynamic> json) => DirectoryUser(
    id: json['id'] as String,
    username: json['username'] as String? ?? '',
    displayName: json['displayName'] as String? ?? '',
    avatarUrl: json['avatarUrl'] as String?,
    title: json['title'] as String?,
    pronouns: json['pronouns'] as String?,
  );

  @override
  List<Object?> get props => [id, username, displayName, pronouns];
}

class SsoProvider extends Equatable {
  const SsoProvider({
    required this.id,
    required this.displayName,
    required this.loginUrl,
  });

  final String id;
  final String displayName;
  final String loginUrl;

  factory SsoProvider.fromJson(Map<String, dynamic> json) => SsoProvider(
    id: json['id'] as String,
    displayName: json['displayName'] as String? ?? json['id'] as String,
    loginUrl: json['loginUrl'] as String,
  );

  @override
  List<Object?> get props => [id, displayName, loginUrl];
}

/// Compares dotted semantic versions; returns true when [current] < [minimum].
bool isVersionBelow(String current, String minimum) {
  List<int> parse(String v) => v
      .split('.')
      .map((p) => int.tryParse(p.replaceAll(RegExp(r'[^0-9].*'), '')) ?? 0)
      .toList();
  final a = parse(current);
  final b = parse(minimum);
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0;
    final y = i < b.length ? b[i] : 0;
    if (x != y) return x < y;
  }
  return false;
}
