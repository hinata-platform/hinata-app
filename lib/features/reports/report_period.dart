import 'package:intl/intl.dart' show DateFormat;

import '../../core/models/report_overview_models.dart';
import '../sprint/modals/glass_modal.dart' show GlassPeriod, GlassPeriodUnit;

/// The period a report overview covers (HP-18): the last few days, counted
/// back from today, or a period of the reader's choosing — a day, a month or a
/// year, or a run of them.
sealed class ReportPeriod {
  const ReportPeriod();

  /// The quick choices of the period menu, in the order it lists them.
  static List<ReportPeriod> presets(DateTime today) => [
    const LastDays(7),
    const LastDays(30),
    const LastDays(90),
    thisMonth(today),
    thisYear(today),
  ];

  /// The month [today] falls in.
  static ReportPeriod thisMonth(DateTime today) =>
      ChosenPeriod(GlassPeriod(unit: GlassPeriodUnit.month, start: today));

  /// The year [today] falls in.
  static ReportPeriod thisYear(DateTime today) =>
      ChosenPeriod(GlassPeriod(unit: GlassPeriodUnit.year, start: today));

  /// The first and the last day this period covers on [today], the last never
  /// after today: the rest of this month has nothing to count yet.
  ({DateTime from, DateTime to}) resolve(DateTime today);
}

/// Today as the server counts days: the UTC calendar day, at local midnight
/// like every other calendar day in the app. A period that ends on it runs to
/// now; one that ends before it is in the past.
DateTime utcToday() {
  final now = DateTime.now().toUtc();
  return DateTime(now.year, now.month, now.day);
}

/// The last [days] days, today included.
final class LastDays extends ReportPeriod {
  const LastDays(this.days);

  final int days;

  @override
  ({DateTime from, DateTime to}) resolve(DateTime today) {
    final to = DateTime(today.year, today.month, today.day);
    return (from: DateTime(to.year, to.month, to.day - (days - 1)), to: to);
  }

  @override
  bool operator ==(Object other) => other is LastDays && other.days == days;

  @override
  int get hashCode => days.hashCode;
}

/// A period picked in the period picker.
final class ChosenPeriod extends ReportPeriod {
  const ChosenPeriod(this.period);

  final GlassPeriod period;

  @override
  ({DateTime from, DateTime to}) resolve(DateTime today) {
    final day = DateTime(today.year, today.month, today.day);
    return (from: period.from, to: period.to.isAfter(day) ? day : period.to);
  }

  @override
  bool operator ==(Object other) =>
      other is ChosenPeriod && other.period == period;

  @override
  int get hashCode => period.hashCode;
}

/// The label of one end of the trend's axis: the day, or the month when the
/// trend counts months; the year only when it is not this one.
String trendAxisLabel(
  DateTime date,
  TrendBucket bucket, {
  required String locale,
  required DateTime today,
}) {
  if (bucket == TrendBucket.month) return DateFormat.yMMM(locale).format(date);
  return date.year == today.year
      ? DateFormat.MMMd(locale).format(date)
      : DateFormat.yMMMd(locale).format(date);
}
