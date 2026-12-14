/// The keys under which the account keeps how a page was last looked at
/// (HP-39). One place, so two pages never share a key by accident and the
/// server's alphabet (`[a-z][A-Za-z0-9]*` words joined by `:`, `-` or `_`,
/// at most 96 characters) is kept in one spot.
///
/// A board choice holds for every board: grouped by epic on one board, every
/// board opens grouped by epic, whichever project it belongs to.
///
/// Keys of the form `board:<id>:view`, `board:<id>:grouping` and
/// `board:<id>:sprintTab` are how apps before 11.3.1 named a board's choice;
/// the server keeps them under the topic's key, so never use that form again.
abstract final class ViewPrefKeys {
  /// Board or timeline, on a Kanban board.
  static const boardView = 'board:view';

  /// The lanes of a board's wall (none, epic, assignee, …), Kanban and Scrum.
  static const boardGrouping = 'board:grouping';

  /// Planning, active sprint or insights, on a Scrum board.
  static const sprintTab = 'board:sprintTab';

  static const issuesGrouping = 'issues:grouping';
  static const issuesSort = 'issues:sort';

  static const ganttZoom = 'gantt:zoom';
  static const ganttDependencies = 'gantt:dependencies';
  static const ganttRelated = 'gantt:related';
  static const ganttCriticalPath = 'gantt:criticalPath';

  /// The time module's page last opened from the navigation.
  static const timeView = 'time:view';
  static const timeCalendarSpan = 'time:calendarSpan';

  /// Whether the time calendar draws the events of subscribed calendars.
  static const timeCalendarEvents = 'time:calendarEvents';
  static const timeReportTab = 'time:reportTab';
  static const timeReportGroupBy = 'time:reportGroupBy';
  static const timeReportChart = 'time:reportChart';

  /// The order of the summary's groups (HP-66).
  static const timeReportGroupOrder = 'time:reportGroupOrder';
  static const timeAbsenceGroupBy = 'time:absenceGroupBy';
  static const timeBillingKind = 'time:billingKind';
  static const timeBillingGroupBy = 'time:billingGroupBy';

  /// The shift planning's page last opened from the navigation.
  static const shiftsView = 'shifts:view';
  static const shiftsCalendarSpan = 'shifts:calendarSpan';

  /// The team absence calendar: a quarter instead of a month, and only the
  /// people who are away.
  static const absencesQuarter = 'absences:quarter';
  static const absencesAwayOnly = 'absences:awayOnly';

  static const commentSort = 'comments:sort';

  static const adminUsersSort = 'admin:usersSort';
  static const adminUsersSortDesc = 'admin:usersSortDesc';
}
