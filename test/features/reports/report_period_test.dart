import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/models/report_overview_models.dart';
import 'package:hinata/features/reports/report_period.dart';
import 'package:hinata/features/sprint/modals/glass_modal.dart';
import 'package:intl/date_symbol_data_local.dart';

/// The overview's period (HP-18): what it covers on a given day, and how the
/// trend's axis names its ends.
void main() {
  setUpAll(() => initializeDateFormatting());

  final today = DateTime(2026, 12, 10, 15, 30);

  test('the last days count back from today, today included', () {
    final span = const LastDays(30).resolve(today);
    expect(span.from, DateTime(2026, 11, 11));
    expect(span.to, DateTime(2026, 12, 10));
  });

  test('a chosen period stops at today and keeps its start', () {
    final thisYear = ChosenPeriod(
      GlassPeriod(unit: GlassPeriodUnit.year, start: today),
    ).resolve(today);
    expect(thisYear.from, DateTime(2026));
    expect(thisYear.to, DateTime(2026, 12, 10));

    final past = ChosenPeriod(
      GlassPeriod(
        unit: GlassPeriodUnit.month,
        start: DateTime(2025, 3),
        end: DateTime(2025, 6),
      ),
    ).resolve(today);
    expect(past.from, DateTime(2025, 3));
    expect(past.to, DateTime(2025, 6, 30));
  });

  test('the presets are equal to themselves on the same day', () {
    expect(ReportPeriod.presets(today), ReportPeriod.presets(today));
    expect(ReportPeriod.presets(today), contains(const LastDays(30)));
    expect(
      ReportPeriod.presets(today)[3],
      ChosenPeriod(
        GlassPeriod(unit: GlassPeriodUnit.month, start: DateTime(2026, 12)),
      ),
    );
  });

  test('the axis names days without this year, months with their year', () {
    expect(
      trendAxisLabel(
        DateTime(2026, 3, 1),
        TrendBucket.day,
        locale: 'en',
        today: today,
      ),
      'Mar 1',
    );
    expect(
      trendAxisLabel(
        DateTime(2024, 3, 1),
        TrendBucket.week,
        locale: 'en',
        today: today,
      ),
      'Mar 1, 2024',
    );
    expect(
      trendAxisLabel(
        DateTime(2016, 1, 1),
        TrendBucket.month,
        locale: 'de',
        today: today,
      ),
      'Jan. 2016',
    );
  });
}
