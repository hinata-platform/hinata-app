/// Domain layer — one repository per domain, all sharing the single
/// [ApiClient] data source. Constructed once at startup via
/// [HinataRepositories] and provided app-wide with `MultiRepositoryProvider`.
library;

import '../api/api_client.dart';
import 'account_repository.dart';
import 'moderation_repository.dart';
import 'admin_repository.dart';
import 'article_repository.dart';
import 'auth_repository.dart';
import 'billing_repository.dart';
import 'absence_repository.dart';
import 'availability_repository.dart';
import 'board_repository.dart';
import 'comment_repository.dart';
import 'dashboard_repository.dart';
import 'git_repository.dart';
import 'issue_repository.dart';
import 'media_repository.dart';
import 'meta_repository.dart';
import 'notification_repository.dart';
import 'org_settings_repository.dart';
import 'project_repository.dart';
import 'search_repository.dart';
import 'shift_repository.dart';
import 'social_repository.dart';
import 'sprint_repository.dart';
import 'team_repository.dart';
import 'time_report_repository.dart';
import 'time_repository.dart';
import 'time_usage_repository.dart';
import 'timesheet_repository.dart';
import 'user_repository.dart';
import 'weekly_summary_repository.dart';

export 'account_repository.dart';
export 'moderation_repository.dart';
export 'admin_repository.dart';
export 'article_repository.dart';
export 'auth_repository.dart';
export 'absence_repository.dart';
export 'availability_repository.dart';
export 'billing_repository.dart';
export 'board_repository.dart';
export 'comment_repository.dart';
export 'dashboard_repository.dart';
export 'git_repository.dart';
export 'issue_repository.dart';
export 'media_repository.dart';
export 'meta_repository.dart';
export 'notification_repository.dart';
export 'org_settings_repository.dart';
export 'project_repository.dart';
export 'search_repository.dart';
export 'shift_repository.dart';
export 'sprint_repository.dart';
export 'team_repository.dart';
export 'time_report_repository.dart';
export 'time_repository.dart';
export 'social_repository.dart';
export 'time_usage_repository.dart';
export 'timesheet_repository.dart';
export 'user_repository.dart';
export 'weekly_summary_repository.dart';

/// Composition root for the domain layer: builds every repository exactly once
/// over the shared [ApiClient].
class HinataRepositories {
  factory HinataRepositories(ApiClient api) {
    final boards = BoardRepository(api);
    return HinataRepositories._(
      meta: MetaRepository(api),
      auth: AuthRepository(api),
      account: AccountRepository(api),
      users: UserRepository(api),
      projects: ProjectRepository(api),
      issues: IssueRepository(api),
      comments: CommentRepository(api),
      media: MediaRepository(api),
      boards: boards,
      sprints: SprintRepository(api, boards: boards),
      timesheet: TimesheetRepository(api),
      time: TimeRepository(api),
      timeUsage: TimeUsageRepository(api),
      timeReports: TimeReportRepository(api),
      billing: BillingRepository(api),
      availability: AvailabilityRepository(api),
      absences: AbsenceRepository(api),
      search: SearchRepository(api),
      articles: ArticleRepository(api),
      dashboard: DashboardRepository(api),
      weeklySummary: WeeklySummaryRepository(api),
      notifications: NotificationRepository(api),
      admin: AdminRepository(api),
      organization: OrgSettingsRepository(api),
      teams: TeamRepository(api),
      git: GitRepository(api),
      shifts: ApiShiftRepository(api),
      moderation: ModerationRepository(api),
      social: SocialRepository(api),
    );
  }

  const HinataRepositories._({
    required this.meta,
    required this.auth,
    required this.account,
    required this.users,
    required this.projects,
    required this.issues,
    required this.comments,
    required this.media,
    required this.boards,
    required this.sprints,
    required this.timesheet,
    required this.time,
    required this.timeUsage,
    required this.timeReports,
    required this.billing,
    required this.availability,
    required this.absences,
    required this.search,
    required this.articles,
    required this.dashboard,
    required this.weeklySummary,
    required this.notifications,
    required this.admin,
    required this.organization,
    required this.teams,
    required this.git,
    required this.shifts,
    required this.moderation,
    required this.social,
  });

  /// Sign-in with Apple and Google, and linking them to an account (HP-25).
  final SocialRepository social;

  final MetaRepository meta;
  final AuthRepository auth;
  final AccountRepository account;
  final UserRepository users;
  final ProjectRepository projects;
  final IssueRepository issues;
  final CommentRepository comments;
  final MediaRepository media;
  final BoardRepository boards;
  final SprintRepository sprints;
  final TimesheetRepository timesheet;
  final TimeRepository time;

  /// Budget and estimate usage of projects and issues (HIN-152).
  final TimeUsageRepository timeUsage;

  /// Summary, detailed and workload reports, their files, the CSV import and
  /// saved reports (HIN-93).
  final TimeReportRepository timeReports;

  /// Rates, money reports and invoices (HIN-96).
  final BillingRepository billing;
  final AvailabilityRepository availability;

  /// Absence types, entitlements and balances (HIN-116), behind their own flag.
  final AbsenceRepository absences;
  final SearchRepository search;
  final ArticleRepository articles;
  final DashboardRepository dashboard;
  final WeeklySummaryRepository weeklySummary;
  final NotificationRepository notifications;
  final AdminRepository admin;

  /// The organisation's own settings, for organisation admins (HIN-129).
  final OrgSettingsRepository organization;
  final TeamRepository teams;
  final GitRepository git;

  /// Shift planning (HIN-27); its routes answer only while `shift_planning`
  /// is on.
  final ShiftRepository shifts;

  /// Reporting, the reader's own reports and the moderation's notices
  /// (HIN-173), and the moderators' cases, decisions and figures (HIN-174).
  final ModerationRepository moderation;
}
