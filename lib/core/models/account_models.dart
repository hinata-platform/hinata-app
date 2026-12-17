import 'package:equatable/equatable.dart';

import '../util/dates.dart';
import 'time_models.dart' show PomodoroConfig;

/// How an account was provisioned. SSO origins make email + password
/// read-only ("managed by your identity provider").
enum AuthOrigin {
  local,
  oidc,
  saml,
  ldap;

  static AuthOrigin fromWire(String? value) => switch (value?.toUpperCase()) {
    'OIDC' => AuthOrigin.oidc,
    'SAML' => AuthOrigin.saml,
    'LDAP' => AuthOrigin.ldap,
    _ => AuthOrigin.local,
  };

  bool get isSso => this != AuthOrigin.local;

  /// The protocol of an SSO origin, the same in every language; null for a
  /// local account, which is named in words (`account.origin.*`).
  String? get protocol => switch (this) {
    AuthOrigin.local => null,
    AuthOrigin.oidc => 'OpenID Connect',
    AuthOrigin.saml => 'SAML',
    AuthOrigin.ldap => 'LDAP',
  };
}

/// The signed-in user as seen by the self-service `/me` surface.
/// How this account's timer counts, when it is left to count by itself.
///
/// Bounds are stated here as well as on the server: a stepper that offers a
/// number the server refuses is a 400 the person cannot make sense of.
class TimePreferences extends Equatable {
  const TimePreferences({
    this.pomodoroWork = 25,
    this.pomodoroShortBreak = 5,
    this.pomodoroLongBreak = 15,
    this.pomodoroCycles = 4,
    this.countdownMinutes = 25,
    this.sound = true,
    this.dailyTargetMinutes,
    this.weeklyTargetMinutes,
    this.dailyReminderAt = defaultDailyReminderAt,
    this.weeklyReminderAt = defaultWeeklyReminderAt,
    this.weeklyReminderDay = defaultWeeklyReminderDay,
  });

  /// 17:00 for the day and 16:00 for the week, as minutes of the day.
  static const int defaultDailyReminderAt = 17 * 60;
  static const int defaultWeeklyReminderAt = 16 * 60;
  static const int defaultWeeklyReminderDay = DateTime.friday;

  /// What a switched-on target starts at when the operator suggests none.
  static const int fallbackDailyTarget = 8 * 60;
  static const int fallbackWeeklyTarget = 40 * 60;
  static const int maxDailyTarget = 24 * 60;
  static const int maxWeeklyTarget = 7 * 24 * 60;

  static const _weekdays = [
    'MONDAY',
    'TUESDAY',
    'WEDNESDAY',
    'THURSDAY',
    'FRIDAY',
    'SATURDAY',
    'SUNDAY',
  ];

  static const int minWork = 1;
  static const int maxWork = 180;
  static const int minBreak = 1;
  static const int maxBreak = 60;
  static const int minLongBreak = 1;
  static const int maxLongBreak = 180;
  static const int minCycles = 2;
  static const int maxCycles = 12;
  static const int minCountdown = 1;
  static const int maxCountdown = 24 * 60;

  final int pomodoroWork;
  final int pomodoroShortBreak;
  final int pomodoroLongBreak;
  final int pomodoroCycles;

  /// What the countdown offers first — the last length that was chosen.
  final int countdownMinutes;

  /// Whether the end of an interval plays a sound. The toast appears either way.
  final bool sound;

  /// The minutes this person wants to record on a working day; null for no
  /// daily reminder. Their own, and only ever reminded to them (HIN-92).
  final int? dailyTargetMinutes;

  /// The minutes this person wants to record in a week; null for no weekly
  /// reminder.
  final int? weeklyTargetMinutes;

  /// Minutes of the day, on the person's own clock, the reminders are due.
  final int dailyReminderAt;
  final int weeklyReminderAt;

  /// [DateTime.monday] to [DateTime.sunday].
  final int weeklyReminderDay;

  /// The lengths a pomodoro started now would count by.
  PomodoroConfig get pomodoro => PomodoroConfig(
    work: pomodoroWork,
    shortBreak: pomodoroShortBreak,
    longBreak: pomodoroLongBreak,
    cycles: pomodoroCycles,
  );

  TimePreferences copyWith({
    int? pomodoroWork,
    int? pomodoroShortBreak,
    int? pomodoroLongBreak,
    int? pomodoroCycles,
    int? countdownMinutes,
    bool? sound,
    int? dailyTargetMinutes,
    bool clearDailyTarget = false,
    int? weeklyTargetMinutes,
    bool clearWeeklyTarget = false,
    int? dailyReminderAt,
    int? weeklyReminderAt,
    int? weeklyReminderDay,
  }) => TimePreferences(
    pomodoroWork: pomodoroWork ?? this.pomodoroWork,
    pomodoroShortBreak: pomodoroShortBreak ?? this.pomodoroShortBreak,
    pomodoroLongBreak: pomodoroLongBreak ?? this.pomodoroLongBreak,
    pomodoroCycles: pomodoroCycles ?? this.pomodoroCycles,
    countdownMinutes: countdownMinutes ?? this.countdownMinutes,
    sound: sound ?? this.sound,
    dailyTargetMinutes: clearDailyTarget
        ? null
        : dailyTargetMinutes ?? this.dailyTargetMinutes,
    weeklyTargetMinutes: clearWeeklyTarget
        ? null
        : weeklyTargetMinutes ?? this.weeklyTargetMinutes,
    dailyReminderAt: dailyReminderAt ?? this.dailyReminderAt,
    weeklyReminderAt: weeklyReminderAt ?? this.weeklyReminderAt,
    weeklyReminderDay: weeklyReminderDay ?? this.weeklyReminderDay,
  );

  factory TimePreferences.fromJson(Map<String, dynamic> json) {
    final day = _weekdays.indexOf(json['weeklyReminderDay'] as String? ?? '');
    return TimePreferences(
      pomodoroWork: (json['pomodoroWork'] as num?)?.toInt() ?? 25,
      pomodoroShortBreak: (json['pomodoroShortBreak'] as num?)?.toInt() ?? 5,
      pomodoroLongBreak: (json['pomodoroLongBreak'] as num?)?.toInt() ?? 15,
      pomodoroCycles: (json['pomodoroCycles'] as num?)?.toInt() ?? 4,
      countdownMinutes: (json['countdownMinutes'] as num?)?.toInt() ?? 25,
      sound: json['sound'] as bool? ?? true,
      dailyTargetMinutes: (json['dailyTargetMinutes'] as num?)?.toInt(),
      weeklyTargetMinutes: (json['weeklyTargetMinutes'] as num?)?.toInt(),
      dailyReminderAt:
          (json['dailyReminderAt'] as num?)?.toInt() ?? defaultDailyReminderAt,
      weeklyReminderAt:
          (json['weeklyReminderAt'] as num?)?.toInt() ??
          defaultWeeklyReminderAt,
      weeklyReminderDay: day < 0 ? defaultWeeklyReminderDay : day + 1,
    );
  }

  Map<String, dynamic> toJson() => {
    'pomodoroWork': pomodoroWork,
    'pomodoroShortBreak': pomodoroShortBreak,
    'pomodoroLongBreak': pomodoroLongBreak,
    'pomodoroCycles': pomodoroCycles,
    'countdownMinutes': countdownMinutes,
    'sound': sound,
    // The server merges what it is sent, so an absent target would keep the
    // stored one; 0 is how a target is removed.
    'dailyTargetMinutes': dailyTargetMinutes ?? 0,
    'weeklyTargetMinutes': weeklyTargetMinutes ?? 0,
    'dailyReminderAt': dailyReminderAt,
    'weeklyReminderAt': weeklyReminderAt,
    'weeklyReminderDay': _weekdays[weeklyReminderDay - 1],
  };

  @override
  List<Object?> get props => [
    pomodoroWork,
    pomodoroShortBreak,
    pomodoroLongBreak,
    pomodoroCycles,
    countdownMinutes,
    sound,
    dailyTargetMinutes,
    weeklyTargetMinutes,
    dailyReminderAt,
    weeklyReminderAt,
    weeklyReminderDay,
  ];
}

/// Standard brand or one tint, as iOS 27's "Customize" sheet offers it.
enum TintStyle {
  defaultStyle('DEFAULT'),
  tinted('TINTED');

  const TintStyle(this.wire);
  final String wire;

  static TintStyle fromWire(String? value) => switch (value) {
    'TINTED' => TintStyle.tinted,
    _ => TintStyle.defaultStyle,
  };
}

/// The colour this person gives the app (HIN-150): a hue and how strongly it
/// tints the accent and the glass chrome. One tint; the rail and every dark
/// step are derived from the same hue. Lives on the account so every device
/// agrees, and is cached on the device for the first frame.
class TintPreferences extends Equatable {
  const TintPreferences({
    this.style = TintStyle.defaultStyle,
    this.hue = defaultHue,
    this.level = defaultLevel,
  });

  /// The measured oklch hue of the brand honey `#D9A032`.
  static const int defaultHue = 79;
  static const int defaultLevel = 100;
  static const int maxHue = 359;
  static const int maxLevel = 100;

  static const standard = TintPreferences();

  final TintStyle style;

  /// oklch hue, 0 to 359.
  final int hue;

  /// 0 leaves the glass clear and the accent pale; 100 is the full tint.
  final int level;

  TintPreferences copyWith({TintStyle? style, int? hue, int? level}) =>
      TintPreferences(
        style: style ?? this.style,
        hue: hue ?? this.hue,
        level: level ?? this.level,
      );

  /// Tolerant on purpose: a missing field is the standard, a value outside
  /// its bounds is clamped, an unknown style is the standard. The server
  /// sanitises the same way, so the two never disagree.
  factory TintPreferences.fromJson(Map<String, dynamic> json) =>
      TintPreferences(
        style: TintStyle.fromWire(json['style'] as String?),
        hue: ((json['hue'] as num?)?.toInt() ?? defaultHue).clamp(0, maxHue),
        level: ((json['level'] as num?)?.toInt() ?? defaultLevel).clamp(
          0,
          maxLevel,
        ),
      );

  Map<String, dynamic> toJson() => {
    'style': style.wire,
    'hue': hue,
    'level': level,
  };

  @override
  List<Object?> get props => [style, hue, level];
}

class Me extends Equatable {
  const Me({
    required this.id,
    required this.displayName,
    required this.username,
    required this.email,
    required this.emailVerified,
    required this.origin,
    required this.roles,
    required this.active,
    required this.twoFactor,
    required this.notificationPreferences,
    this.timePreferences = const TimePreferences(),
    this.tint = TintPreferences.standard,
    this.viewPreferences = const {},
    this.createdWith,
    this.pendingEmail,
    this.title,
    this.pronouns,
    this.locale = 'en',
    this.timezone,
    this.avatarUrl,
    this.createdAt,
    this.passwordChangedAt,
  });

  final String id;
  final String displayName;
  final String username;
  final String email;
  final bool emailVerified;
  final String? pendingEmail;
  final String? title;
  final String? pronouns;
  final String locale;

  /// The IANA zone the account is stamped with (`Europe/Berlin`) — what the
  /// server renders documents and checks "not in the future" against. Kept in
  /// step with the device by `TimeZoneSync`; null until a client has said.
  final String? timezone;
  final String? avatarUrl;
  final AuthOrigin origin;
  final List<String> roles;
  final bool active;
  final DateTime? createdAt;
  final DateTime? passwordChangedAt;
  final TwoFactor twoFactor;
  final NotifPrefs notificationPreferences;

  /// How this person likes their timer to count. Their own, never an
  /// administrator's: HIN-60 R2/R7 — nobody else prescribes the length of
  /// somebody's breaks.
  final TimePreferences timePreferences;

  /// The colour this person gives the app; see [TintPreferences].
  final TintPreferences tint;

  /// How this person last looked at each page (HP-39), by the keys in
  /// `ViewPrefKeys`; see `ViewPreferencesCubit`.
  final Map<String, String> viewPreferences;

  /// `apple` or `google` when a first sign-in there made this account; null
  /// for one made any other way.
  final String? createdWith;

  Me copyWith({
    String? displayName,
    String? title,
    String? pronouns,
    String? avatarUrl,
    bool clearAvatar = false,
  }) => Me(
    id: id,
    displayName: displayName ?? this.displayName,
    username: username,
    email: email,
    emailVerified: emailVerified,
    pendingEmail: pendingEmail,
    title: title ?? this.title,
    pronouns: pronouns ?? this.pronouns,
    locale: locale,
    timezone: timezone,
    avatarUrl: clearAvatar ? null : (avatarUrl ?? this.avatarUrl),
    origin: origin,
    roles: roles,
    active: active,
    createdAt: createdAt,
    passwordChangedAt: passwordChangedAt,
    twoFactor: twoFactor,
    notificationPreferences: notificationPreferences,
    timePreferences: timePreferences,
    tint: tint,
    viewPreferences: viewPreferences,
    createdWith: createdWith,
  );

  String get initials {
    final parts = displayName.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) {
      final first = parts.first;
      return first.substring(0, first.length >= 2 ? 2 : 1).toUpperCase();
    }
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
        .toUpperCase();
  }

  factory Me.fromJson(Map<String, dynamic> json) => Me(
    id: json['id'] as String,
    displayName: json['displayName'] as String? ?? json['username'] as String,
    username: json['username'] as String,
    email: json['email'] as String,
    emailVerified: json['emailVerified'] as bool? ?? true,
    pendingEmail: json['pendingEmail'] as String?,
    title: json['title'] as String?,
    pronouns: json['pronouns'] as String?,
    locale: json['locale'] as String? ?? 'en',
    timezone: switch (json['timezone']) {
      final String zone when zone.trim().isNotEmpty => zone.trim(),
      _ => null,
    },
    avatarUrl: json['avatarUrl'] as String?,
    origin: AuthOrigin.fromWire(json['origin'] as String?),
    roles: ((json['roles'] as List<dynamic>?) ?? const []).cast<String>(),
    active: json['active'] as bool? ?? true,
    createdAt: _date(json['createdAt']),
    passwordChangedAt: _date(json['passwordChangedAt']),
    twoFactor: TwoFactor.fromJson(
      (json['twoFactor'] as Map<String, dynamic>?) ?? const {},
    ),
    notificationPreferences: NotifPrefs.fromJson(
      (json['notificationPreferences'] as Map<String, dynamic>?) ?? const {},
    ),
    timePreferences: TimePreferences.fromJson(
      (json['timePreferences'] as Map<String, dynamic>?) ?? const {},
    ),
    tint: TintPreferences.fromJson(
      (json['tint'] as Map<String, dynamic>?) ?? const {},
    ),
    viewPreferences: viewPreferencesFromJson(json['viewPreferences']),
    createdWith: switch (json['createdWith']) {
      final String provider when provider.isNotEmpty => provider,
      _ => null,
    },
  );

  @override
  List<Object?> get props => [
    id,
    displayName,
    email,
    emailVerified,
    pendingEmail,
    title,
    pronouns,
    locale,
    timezone,
    twoFactor,
    timePreferences,
    tint,
    viewPreferences,
    createdWith,
  ];
}

/// The view choices a server sent (HP-39): only string values, so a value of
/// another kind from a newer server is skipped rather than failing the read.
Map<String, String> viewPreferencesFromJson(Object? json) => {
  if (json is Map)
    for (final entry in json.entries)
      if (entry.key is String && entry.value is String)
        entry.key as String: entry.value as String,
};

class TwoFactor extends Equatable {
  const TwoFactor({
    required this.enabled,
    this.method = 'TOTP',
    this.recoveryRemaining = 0,
    this.enabledAt,
  });

  final bool enabled;
  final String method;
  final int recoveryRemaining;
  final DateTime? enabledAt;

  factory TwoFactor.fromJson(Map<String, dynamic> json) => TwoFactor(
    enabled: json['enabled'] as bool? ?? false,
    method: json['method'] as String? ?? 'TOTP',
    recoveryRemaining: (json['recoveryRemaining'] as num?)?.toInt() ?? 0,
    enabledAt: _date(json['enabledAt']),
  );

  @override
  List<Object?> get props => [enabled, method, recoveryRemaining];
}

/// A signed-in device. The [current] device cannot be revoked from the list.
class DeviceSession extends Equatable {
  const DeviceSession({
    required this.id,
    required this.current,
    required this.kind,
    this.os,
    this.client,
    this.app,
    this.location,
    this.ipMasked,
    this.lastActive,
  });

  final String id;
  final bool current;
  final String kind; // desktop | phone | tablet
  final String? os;
  final String? client;
  final String? app;
  final String? location;
  final String? ipMasked;
  final DateTime? lastActive;

  factory DeviceSession.fromJson(Map<String, dynamic> json) => DeviceSession(
    id: json['id'] as String,
    current: json['current'] as bool? ?? false,
    kind: json['kind'] as String? ?? 'desktop',
    os: json['os'] as String?,
    client: json['client'] as String?,
    app: json['app'] as String?,
    location: json['location'] as String?,
    ipMasked: json['ipMasked'] as String?,
    lastActive: _date(json['lastActive']),
  );

  @override
  List<Object?> get props => [id, current, kind, lastActive];
}

/// Per-event delivery toggles for one notification channel pair.
class ChannelPair extends Equatable {
  const ChannelPair({required this.email, required this.push});

  final bool email;
  final bool push;

  ChannelPair copyWith({bool? email, bool? push}) =>
      ChannelPair(email: email ?? this.email, push: push ?? this.push);

  factory ChannelPair.fromJson(Map<String, dynamic> json) => ChannelPair(
    email: json['email'] as bool? ?? false,
    push: json['push'] as bool? ?? false,
  );

  Map<String, dynamic> toJson() => {'email': email, 'push': push};

  @override
  List<Object?> get props => [email, push];
}

/// Whether e-mail and push follow a schedule (HIN-131).
enum NotifSchedule {
  /// Any day, any time.
  always,

  /// On chosen days between two times of day.
  custom;

  String get wire => name.toUpperCase();

  static NotifSchedule? fromWire(Object? value) => switch ('$value') {
    'ALWAYS' => NotifSchedule.always,
    'CUSTOM' => NotifSchedule.custom,
    _ => null,
  };
}

/// Notification matrix, two master channel switches and the times e-mail and
/// push may arrive.
class NotifPrefs extends Equatable {
  const NotifPrefs({
    required this.emailEnabled,
    required this.pushEnabled,
    required this.events,
    this.schedule,
    this.weekdays,
    this.from,
    this.until,
    this.defaultWeekdays = workingWeekdays,
    this.defaultSchedule,
    this.defaultFrom,
    this.defaultUntil,
  });

  final bool emailEnabled;
  final bool pushEnabled;
  final Map<String, ChannelPair> events;

  /// The person's choice, or null for the organisation's default. Null with
  /// [weekdays] set is a choice made before schedules existed: those days,
  /// all day long.
  final NotifSchedule? schedule;

  /// The days (ISO, [DateTime.monday] to [DateTime.sunday], ascending) on which
  /// e-mail and push may reach the person, or null to follow
  /// [defaultWeekdays]. Outside them both channels wait; the bell in the app
  /// keeps everything and security mail always goes out.
  final List<int>? weekdays;

  /// The window's start and end as `HH:mm` in the person's zone, or both null
  /// for the whole day. An end before the start runs over midnight.
  final String? from;
  final String? until;

  /// What a null [weekdays] works out to: the working days where the person
  /// lives, as the server reckons them from locale and time zone. Read-only.
  final List<int> defaultWeekdays;

  /// What applies without a choice, from the organisation's day count:
  /// office hours on working days, or always. Null from a server that predates
  /// schedules, which only knew days. Read-only, like the two times below.
  final NotifSchedule? defaultSchedule;
  final String? defaultFrom;
  final String? defaultUntil;

  /// Monday to Friday, the fallback when an older server sends no default.
  static const List<int> workingWeekdays = [1, 2, 3, 4, 5];

  /// The office hours a first switch to [NotifSchedule.custom] starts from.
  static const String officeFrom = '09:00';
  static const String officeUntil = '17:00';

  /// Whether the person chose anything at all.
  bool get followsDefault => schedule == null && weekdays == null;

  /// The schedule that applies right now.
  NotifSchedule get effectiveSchedule =>
      schedule ??
      (weekdays != null
          ? NotifSchedule.custom
          : (defaultSchedule ?? NotifSchedule.custom));

  /// The days that actually apply right now.
  List<int> get effectiveWeekdays => weekdays ?? defaultWeekdays;

  /// The window that applies right now; both null for the whole day.
  String? get effectiveFrom => _window.$1;
  String? get effectiveUntil => _window.$2;

  (String?, String?) get _window {
    if (schedule == NotifSchedule.custom) return (from, until);
    if (schedule == null && weekdays != null) return (null, null);
    return (defaultFrom, defaultUntil);
  }

  /// Whether the person picked their own days instead of the default.
  bool get hasCustomWeekdays => weekdays != null;

  /// Nullable fields take an explicit null to go back to the default, so they
  /// default to a sentinel rather than to null.
  NotifPrefs copyWith({
    bool? emailEnabled,
    bool? pushEnabled,
    Map<String, ChannelPair>? events,
    Object? schedule = _keepWeekdays,
    Object? weekdays = _keepWeekdays,
    Object? from = _keepWeekdays,
    Object? until = _keepWeekdays,
  }) => NotifPrefs(
    emailEnabled: emailEnabled ?? this.emailEnabled,
    pushEnabled: pushEnabled ?? this.pushEnabled,
    events: events ?? this.events,
    schedule: identical(schedule, _keepWeekdays)
        ? this.schedule
        : schedule as NotifSchedule?,
    weekdays: identical(weekdays, _keepWeekdays)
        ? this.weekdays
        : weekdays as List<int>?,
    from: identical(from, _keepWeekdays) ? this.from : from as String?,
    until: identical(until, _keepWeekdays) ? this.until : until as String?,
    defaultWeekdays: defaultWeekdays,
    defaultSchedule: defaultSchedule,
    defaultFrom: defaultFrom,
    defaultUntil: defaultUntil,
  );

  factory NotifPrefs.fromJson(Map<String, dynamic> json) {
    final raw = (json['events'] as Map<String, dynamic>?) ?? const {};
    final defaults = _weekdaysFromJson(json['defaultWeekdays']);
    return NotifPrefs(
      emailEnabled: json['emailEnabled'] as bool? ?? true,
      pushEnabled: json['pushEnabled'] as bool? ?? true,
      events: raw.map(
        (k, v) => MapEntry(k, ChannelPair.fromJson(v as Map<String, dynamic>)),
      ),
      schedule: NotifSchedule.fromWire(json['schedule']),
      weekdays: _weekdaysFromJson(json['weekdays']),
      from: json['from'] as String?,
      until: json['until'] as String?,
      defaultWeekdays: (defaults == null || defaults.isEmpty)
          ? workingWeekdays
          : defaults,
      defaultSchedule: NotifSchedule.fromWire(json['defaultSchedule']),
      defaultFrom: json['defaultFrom'] as String?,
      defaultUntil: json['defaultUntil'] as String?,
    );
  }

  /// The defaults are the server's to compute and are never sent back.
  Map<String, dynamic> toJson() => {
    'emailEnabled': emailEnabled,
    'pushEnabled': pushEnabled,
    'events': events.map((k, v) => MapEntry(k, v.toJson())),
    'schedule': schedule?.wire,
    'weekdays': weekdays?.map(dayOfWeekWire).toList(),
    'from': from,
    'until': until,
  };

  @override
  List<Object?> get props => [
    emailEnabled,
    pushEnabled,
    events,
    schedule,
    weekdays,
    from,
    until,
    defaultWeekdays,
    defaultSchedule,
    defaultFrom,
    defaultUntil,
  ];
}

const Object _keepWeekdays = Object();

/// Java `DayOfWeek` names, Monday first — index `weekday - 1`.
const _dayOfWeekNames = [
  'MONDAY',
  'TUESDAY',
  'WEDNESDAY',
  'THURSDAY',
  'FRIDAY',
  'SATURDAY',
  'SUNDAY',
];

/// The wire name of an ISO [weekday] (1 Monday to 7 Sunday).
String dayOfWeekWire(int weekday) => _dayOfWeekNames[weekday - 1];

/// Parses a list of `DayOfWeek` names into sorted, distinct ISO weekdays.
/// Unknown names are dropped; null stays null.
List<int>? _weekdaysFromJson(dynamic value) {
  if (value is! List) return null;
  final days = <int>{};
  for (final name in value) {
    final i = _dayOfWeekNames.indexOf('$name'.toUpperCase());
    if (i >= 0) days.add(i + 1);
  }
  return days.toList()..sort();
}

/// TOTP enrolment payload returned by the setup endpoint.
class TotpSetup extends Equatable {
  const TotpSetup({required this.secret, required this.otpauthUri});

  final String secret;
  final String otpauthUri;

  /// The secret grouped in 4s for manual entry into an authenticator app.
  String get groupedSecret {
    final buffer = StringBuffer();
    for (var i = 0; i < secret.length; i += 4) {
      if (i > 0) buffer.write(' ');
      buffer.write(secret.substring(i, (i + 4).clamp(0, secret.length)));
    }
    return buffer.toString();
  }

  factory TotpSetup.fromJson(Map<String, dynamic> json) => TotpSetup(
    secret: json['secret'] as String,
    otpauthUri: json['otpauthUri'] as String,
  );

  @override
  List<Object?> get props => [secret, otpauthUri];
}

/// A team membership shown in the read-only Access overview.
class AccessTeam extends Equatable {
  const AccessTeam({
    required this.id,
    required this.key,
    required this.name,
    required this.hue,
    required this.role,
    required this.members,
  });

  final String id;
  final String key;
  final String name;
  final int hue;
  final String role;
  final int members;

  factory AccessTeam.fromJson(Map<String, dynamic> json) => AccessTeam(
    id: json['id'] as String,
    key: json['key'] as String? ?? '',
    name: json['name'] as String? ?? '',
    hue: (json['hue'] as num?)?.toInt() ?? 70,
    role: json['role'] as String? ?? 'Member',
    members: (json['members'] as num?)?.toInt() ?? 0,
  );

  @override
  List<Object?> get props => [id, role];
}

/// A project membership shown in the read-only Access overview.
class AccessProject extends Equatable {
  const AccessProject({
    required this.id,
    required this.key,
    required this.name,
    required this.color,
    required this.role,
  });

  final String id;
  final String key;
  final String name;
  final String color; // hex
  final String role;

  factory AccessProject.fromJson(Map<String, dynamic> json) => AccessProject(
    id: json['id'] as String,
    key: json['key'] as String? ?? '',
    name: json['name'] as String? ?? '',
    color: json['color'] as String? ?? '#AEC6F4',
    role: json['role'] as String? ?? 'Viewer',
  );

  @override
  List<Object?> get props => [id, role];
}

/// Somebody the reader blocks (HIN-168), as their list in the settings shows
/// them. Private to the reader: the person is never told.
class BlockedPerson extends Equatable {
  const BlockedPerson({
    required this.id,
    required this.displayName,
    this.avatarUrl,
    this.blockedAt,
  });

  final String id;
  final String displayName;
  final String? avatarUrl;
  final DateTime? blockedAt;

  factory BlockedPerson.fromJson(Map<String, dynamic> json) => BlockedPerson(
    id: json['id'] as String,
    displayName: json['displayName'] as String? ?? '',
    avatarUrl: json['avatarUrl'] as String?,
    blockedAt: _date(json['blockedAt']),
  );

  @override
  List<Object?> get props => [id, displayName, avatarUrl, blockedAt];
}

/// A mail sender whose external images the reader always loads (HIN-181):
/// the domain they trusted and when.
class TrustedSender extends Equatable {
  const TrustedSender({required this.domain, this.addedAt});

  final String domain;
  final DateTime? addedAt;

  factory TrustedSender.fromJson(Map<String, dynamic> json) => TrustedSender(
    domain: json['domain'] as String,
    addedAt: _date(json['addedAt']),
  );

  @override
  List<Object?> get props => [domain, addedAt];
}

DateTime? _date(dynamic value) => parseInstant(value);
