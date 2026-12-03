/// Shared date/time parsing for API payloads.
///
/// The backend sends every absolute timestamp as ISO-8601 **UTC** (trailing
/// `Z`) and every pure calendar date as `yyyy-MM-dd`. These two helpers encode
/// the one rule that keeps the whole app timezone-correct:
///
/// * [parseInstant] — an absolute moment (createdAt, updatedAt, resolvedAt, …).
///   Converted to the device's **local** zone at parse time, so any downstream
///   `DateFormat` / `MaterialLocalizations` renders in the user's timezone
///   automatically. Relative "x ago" helpers are unaffected either way because
///   `DateTime.difference` compares absolute instants.
///
/// * [parseDate] — a pure calendar date (dueDate, startDate, a tracker day, …).
///   It has **no** timezone and must never be shifted across zones, so it is
///   normalized to local midnight of that exact calendar day. Passing it through
///   `toLocal()` would be a bug (it could move the date to the previous day).
library;

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show DateFormat;

/// Parses an absolute timestamp into a **local** [DateTime]. Accepts an
/// ISO-8601 string (UTC or with offset) or a numeric epoch in milliseconds.
/// Returns `null` for null/blank/invalid input.
DateTime? parseInstant(Object? value) {
  if (value == null) return null;
  if (value is num) {
    return DateTime.fromMillisecondsSinceEpoch(
      value.toInt(),
      isUtc: true,
    ).toLocal();
  }
  if (value is String) {
    if (value.isEmpty) return null;
    return DateTime.tryParse(value)?.toLocal();
  }
  return null;
}

/// Parses a pure calendar date into local midnight of that day. Strips any time
/// or zone component so the date stays on the same calendar day everywhere.
DateTime? parseDate(Object? value) {
  if (value is! String || value.isEmpty) return null;
  final dt = DateTime.tryParse(value);
  if (dt == null) return null;
  return DateTime(dt.year, dt.month, dt.day);
}

/// Formats a [DateTime] as the `yyyy-MM-dd` the backend expects for a pure
/// calendar date — the inverse of [parseDate].
///
/// Reads the wall-clock fields directly rather than going through
/// `toIso8601String()`: a value that is a *day* must be sent as the day it
/// says, and a UTC-flagged `DateTime` would otherwise be formatted in UTC and
/// slide to the previous day for anyone east of Greenwich.
/// [value] at midnight of its own calendar day, in its own zone.
DateTime dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

String formatDateOnly(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

/// The first day of [day]'s week, at local midnight, in the reader's locale.
///
/// `firstDayOfWeekIndex` is 0 for Sunday and 1 for Monday: German weeks start on
/// Monday, American ones on Sunday, and a grid that always began on Monday was
/// simply wrong for several of the nine languages the app speaks. The server's
/// own weeks stay ISO — approval periods are a different question — and nothing
/// here depends on them, because a range travels as two explicit dates.
///
/// Shared by the calendar and the timesheet on purpose: they are two views of
/// the same week, one chip apart, and a copy corrected in one of them would move
/// a reader between two different weeks wearing the same label.
DateTime weekStartFor(BuildContext context, DateTime day) {
  final first = MaterialLocalizations.of(context).firstDayOfWeekIndex;
  final delta = (day.weekday % 7 - first + 7) % 7;
  return addDays(day, -delta);
}

/// [day] shifted by whole calendar days, at local midnight.
///
/// Through the constructor rather than by adding a [Duration]: a duration is an
/// exact number of hours, so in a week that changes clocks it lands at 23:00 the
/// day before and a whole grid shifts by one column.
DateTime addDays(DateTime day, int days) =>
    DateTime(day.year, day.month, day.day + days);

/// The name of [weekday] ([DateTime.monday] to [DateTime.sunday]) in the reader's
/// language, "Freitag". Through a date of that weekday, since `intl` names days of
/// dates: 1 January 2024 was a Monday.
String weekdayName(BuildContext context, int weekday) => dateFormatFor(
  DateFormat.WEEKDAY,
  Localizations.localeOf(context).toLanguageTag(),
).format(DateTime(2024, 1, weekday));

/// The day of [at] as the app tells a recent date: without the year within
/// this one, with it once it is older.
String recentDay(BuildContext context, DateTime at) {
  final locale = Localizations.localeOf(context).toString();
  final local = at.toLocal();
  return dateFormatFor(
    local.year == DateTime.now().year
        ? DateFormat.ABBR_MONTH_DAY
        : DateFormat.YEAR_ABBR_MONTH_DAY,
    locale,
  ).format(local);
}

/// The day and time of [at] as the app tells a recent moment: 22. Okt., 09:14.
String recentMoment(BuildContext context, DateTime at) {
  final locale = Localizations.localeOf(context).toString();
  final time = dateFormatFor(DateFormat.HOUR24_MINUTE, locale);
  return '${recentDay(context, at)}, ${time.format(at.toLocal())}';
}

/// The formatter for [pattern] (a skeleton such as [DateFormat.ABBR_MONTH_DAY])
/// in [locale], one per pair: building one parses its pattern, and a list
/// asks for the same few for every row it shows.
DateFormat dateFormatFor(String pattern, String locale) =>
    _formats[(pattern, locale)] ??= DateFormat(pattern, locale);

final _formats = <(String, String), DateFormat>{};
