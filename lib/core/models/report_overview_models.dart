import 'package:equatable/equatable.dart';

import 'content_models.dart' show TrendPoint;
import '../util/dates.dart' show parseDate;

/// What one point of the overview's trend stands for (HP-18): a day, a week
/// or a month, dated by its first day inside the period.
enum TrendBucket { day, week, month }

/// Everything the report overview draws for one project, in one answer
/// (HIN-157): the three distributions, the trend and the time per activity.
class ReportOverview extends Equatable {
  /// The key the server counts issues without an assignee under.
  static const unassigned = 'unassigned';

  const ReportOverview({
    required this.projectId,
    this.days = 30,
    this.from,
    this.to,
    this.bucket = TrendBucket.day,
    this.createdAfter = 0,
    this.resolvedAfter = 0,
    this.byState = const {},
    this.byPriority = const {},
    this.byAssignee = const {},
    this.trend = const [],
    this.timePerActivity = const {},
  });

  factory ReportOverview.fromJson(Map<String, dynamic> json) {
    Map<String, int> counts(Object? raw) => {
      for (final entry in (raw as Map<String, dynamic>? ?? const {}).entries)
        entry.key: (entry.value as num).toInt(),
    };
    return ReportOverview(
      projectId: json['projectId'] as String,
      days: (json['days'] as num?)?.toInt() ?? 30,
      from: parseDate(json['from']),
      to: parseDate(json['to']),
      bucket:
          TrendBucket.values.asNameMap()[(json['bucket'] as String?)
              ?.toLowerCase()] ??
          TrendBucket.day,
      createdAfter: (json['createdAfter'] as num?)?.toInt() ?? 0,
      resolvedAfter: (json['resolvedAfter'] as num?)?.toInt() ?? 0,
      byState: counts(json['byState']),
      byPriority: counts(json['byPriority']),
      byAssignee: counts(json['byAssignee']),
      trend: [
        for (final row in (json['trend'] as List<dynamic>? ?? const []))
          TrendPoint.fromJson(row as Map<String, dynamic>),
      ],
      timePerActivity: counts(json['timePerActivity']),
    );
  }

  final String projectId;

  /// How many days the period covers.
  final int days;

  /// The period's first and last day, as the server counted it; null from a
  /// server that predates HP-18.
  final DateTime? from;
  final DateTime? to;

  /// What each point of [trend] stands for.
  final TrendBucket bucket;

  /// How many issues were created, and resolved, after [to]: nought for a
  /// period that runs to today. Taken off today's open count, they give the
  /// count on the period's last day.
  final int createdAfter;
  final int resolvedAfter;
  final Map<String, int> byState;
  final Map<String, int> byPriority;
  final Map<String, int> byAssignee;
  final List<TrendPoint> trend;

  /// Minutes per activity over the same period.
  final Map<String, int> timePerActivity;

  int get totalIssues => byState.values.fold(0, (sum, count) => sum + count);

  int get createdInPeriod => trend.fold(0, (sum, point) => sum + point.created);

  int get resolvedInPeriod =>
      trend.fold(0, (sum, point) => sum + point.resolved);

  int get minutesInPeriod =>
      timePerActivity.values.fold(0, (sum, minutes) => sum + minutes);

  @override
  List<Object?> get props => [
    projectId,
    days,
    from,
    to,
    bucket,
    createdAfter,
    resolvedAfter,
    byState,
    byPriority,
    byAssignee,
    trend,
    timePerActivity,
  ];
}
