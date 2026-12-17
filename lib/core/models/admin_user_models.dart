import 'package:flutter/foundation.dart';

/// Domain model for the admin **User management** board — the platform-level
/// account (role, auth origin, lifecycle status), distinct from per-team
/// membership. Mirrors the server `AdminUserResponse`/`AdminUserListResponse`.

enum AdminRole {
  user,
  admin;

  String get wire => this == AdminRole.admin ? 'ADMIN' : 'USER';

  static AdminRole fromWire(String? value) =>
      value == 'ADMIN' ? AdminRole.admin : AdminRole.user;
}

/// Whom the user list shows: a platform role, or the people who moderate
/// (HIN-26), a role held beside it.
enum UserRoleFilter {
  admin('ADMIN'),
  user('USER'),
  moderator('MODERATOR');

  const UserRoleFilter(this.wire);

  final String wire;
}

/// Where an account came from. [apple] and [google] are local accounts that a
/// first sign-in with that provider made; the person still owns their address
/// and password here, so neither counts as SSO.
enum UserOrigin {
  local,
  apple,
  google,
  oidc,
  saml,
  ldap;

  /// OIDC/SAML/LDAP are governed by an external identity provider.
  bool get isSso =>
      this == UserOrigin.oidc ||
      this == UserOrigin.saml ||
      this == UserOrigin.ldap;

  String get wire => name.toUpperCase();

  static UserOrigin fromWire(String? value) => switch (value?.toUpperCase()) {
    'APPLE' => UserOrigin.apple,
    'GOOGLE' => UserOrigin.google,
    'OIDC' => UserOrigin.oidc,
    'SAML' => UserOrigin.saml,
    'LDAP' => UserOrigin.ldap,
    _ => UserOrigin.local,
  };
}

/// A link to Apple or Google, as an administrator sees it: which, and since
/// when. Never the identity it binds.
@immutable
class AdminSocialLink {
  const AdminSocialLink({required this.provider, this.linkedAt});

  factory AdminSocialLink.fromJson(Map<String, dynamic> json) =>
      AdminSocialLink(
        provider: (json['provider'] as String?) ?? '',
        linkedAt: DateTime.tryParse(
          json['linkedAt'] as String? ?? '',
        )?.toLocal(),
      );

  /// `apple` or `google`.
  final String provider;
  final DateTime? linkedAt;
}

enum UserStatus {
  active,
  disabled,
  invited,
  pendingApproval;

  String get wire =>
      this == UserStatus.pendingApproval ? 'PENDING' : name.toUpperCase();

  static UserStatus fromWire(String? value) => switch (value) {
    'DISABLED' => UserStatus.disabled,
    'INVITED' => UserStatus.invited,
    'PENDING' => UserStatus.pendingApproval,
    _ => UserStatus.active,
  };
}

enum UserSortKey { name, role, origin, status, lastActive, joinedAt }

extension UserSortKeyX on UserSortKey {
  String get wire => switch (this) {
    UserSortKey.name => 'name',
    UserSortKey.role => 'role',
    UserSortKey.origin => 'origin',
    UserSortKey.status => 'status',
    UserSortKey.lastActive => 'lastActive',
    UserSortKey.joinedAt => 'joinedAt',
  };
}

@immutable
class AdminUser {
  const AdminUser({
    required this.id,
    required this.name,
    required this.username,
    required this.email,
    this.avatarUrl,
    required this.title,
    this.pronouns,
    required this.role,
    this.orgAdmin = false,
    this.moderator = false,
    required this.origin,
    required this.status,
    required this.twoFA,
    required this.sso,
    this.ssoLinked = false,
    required this.sessions,
    this.lastActive,
    this.invitedAt,
    this.invitedBy,
    this.joinedAt,
    this.suspended = false,
    this.suspendedUntil,
    this.socialLinks = const [],
    this.createdAt,
  });

  final String id;
  final String name;
  final String username;
  final String email;
  final String? avatarUrl;
  final String title;
  final String? pronouns;
  final AdminRole role;

  /// Holds the organisation role (`ORG_ADMIN`, HIN-129): keeps time tracking,
  /// absences, holidays and billing for the organisation. Independent of
  /// [role] — neither implies the other.
  final bool orgAdmin;

  /// Reviews reported content and decides on it (`MODERATOR`, HIN-26). Like
  /// [orgAdmin], independent of [role].
  final bool moderator;
  final UserOrigin origin;
  final UserStatus status;
  final bool twoFA;
  final bool sso;

  /// Bound to an identity at an SSO provider (HIN-179). An administrator can
  /// undo that when the person's key at the provider changed.
  final bool ssoLinked;
  final int sessions;
  final DateTime? lastActive;
  final DateTime? invitedAt;
  final String? invitedBy;
  final DateTime? joinedAt;

  /// Moderation suspended the account (HIN-172). Its [status] stays
  /// `disabled`; who decided it and why stays with moderation.
  final bool suspended;

  /// When the suspension ends by itself; null until further notice.
  final DateTime? suspendedUntil;

  /// Apple and Google, where the person may sign in with them, in the order
  /// linked. The one that made the account is among them and is [origin].
  final List<AdminSocialLink> socialLinks;

  /// When the account was written. A first sign-in waiting for approval has
  /// not joined yet, so this is the only date it has.
  final DateTime? createdAt;

  /// Invitation links live 7 days; anything older is expired and must be re-sent.
  bool get inviteExpired =>
      status == UserStatus.invited &&
      invitedAt != null &&
      DateTime.now().difference(invitedAt!).inDays > 7;

  static DateTime? _date(dynamic v) =>
      v == null ? null : DateTime.tryParse(v as String)?.toLocal();

  factory AdminUser.fromJson(Map<String, dynamic> json) => AdminUser(
    id: json['id'] as String,
    name: (json['name'] as String?) ?? '',
    username: (json['username'] as String?) ?? '',
    email: (json['email'] as String?) ?? '',
    avatarUrl: json['avatarUrl'] as String?,
    title: (json['title'] as String?) ?? '',
    pronouns: json['pronouns'] as String?,
    role: AdminRole.fromWire(json['role'] as String?),
    orgAdmin: json['orgAdmin'] == true,
    moderator: json['moderator'] == true,
    // A local account that Apple or Google made reads as that provider.
    origin: UserOrigin.fromWire(
      (json['createdWith'] as String?) ?? json['origin'] as String?,
    ),
    status: UserStatus.fromWire(json['status'] as String?),
    twoFA: json['twoFA'] == true,
    sso: json['sso'] == true,
    ssoLinked: json['ssoLinked'] == true,
    sessions: (json['sessions'] as num?)?.toInt() ?? 0,
    lastActive: _date(json['lastActive']),
    invitedAt: _date(json['invitedAt']),
    invitedBy: json['invitedBy'] as String?,
    joinedAt: _date(json['joinedAt']),
    suspended: json['suspended'] == true,
    suspendedUntil: _date(json['suspendedUntil']),
    socialLinks: [
      for (final link in (json['socialLinks'] as List<dynamic>?) ?? const [])
        if (link is Map<String, dynamic>) AdminSocialLink.fromJson(link),
    ],
    createdAt: _date(json['createdAt']),
  );
}

/// Global KPI tallies, independent of the active filters.
@immutable
class AdminUserCounts {
  const AdminUserCounts({
    required this.total,
    required this.admins,
    required this.active,
    required this.invited,
    required this.expiredInvites,
    required this.disabled,
    required this.activeAdmins,
    this.pendingApproval = 0,
  });

  final int total;
  final int admins;
  final int active;
  final int invited;
  final int expiredInvites;
  final int disabled;
  final int activeAdmins;
  final int pendingApproval;

  static int _int(dynamic v) => (v as num?)?.toInt() ?? 0;

  factory AdminUserCounts.fromJson(Map<String, dynamic> json) =>
      AdminUserCounts(
        total: _int(json['total']),
        admins: _int(json['admins']),
        active: _int(json['active']),
        invited: _int(json['invited']),
        expiredInvites: _int(json['expiredInvites']),
        disabled: _int(json['disabled']),
        activeAdmins: _int(json['activeAdmins']),
        pendingApproval: _int(json['pendingApproval']),
      );

  static const empty = AdminUserCounts(
    total: 0,
    admins: 0,
    active: 0,
    invited: 0,
    expiredInvites: 0,
    disabled: 0,
    activeAdmins: 0,
  );
}

/// One page of the directory plus the unpaged [total] and global [counts].
@immutable
class AdminUserPage {
  const AdminUserPage({
    required this.items,
    required this.total,
    required this.page,
    required this.perPage,
    required this.counts,
  });

  final List<AdminUser> items;
  final int total;
  final int page;
  final int perPage;
  final AdminUserCounts counts;

  factory AdminUserPage.fromJson(Map<String, dynamic> json) => AdminUserPage(
    items: ((json['items'] as List<dynamic>?) ?? [])
        .map((e) => AdminUser.fromJson(e as Map<String, dynamic>))
        .toList(),
    total: (json['total'] as num?)?.toInt() ?? 0,
    page: (json['page'] as num?)?.toInt() ?? 1,
    perPage: (json['perPage'] as num?)?.toInt() ?? 25,
    counts: json['counts'] is Map<String, dynamic>
        ? AdminUserCounts.fromJson(json['counts'] as Map<String, dynamic>)
        : AdminUserCounts.empty,
  );

  /// The sole remaining active admin can't be demoted or deleted.
  bool isLastActiveAdmin(AdminUser u) =>
      u.role == AdminRole.admin &&
      u.status == UserStatus.active &&
      counts.activeAdmins <= 1;
}
