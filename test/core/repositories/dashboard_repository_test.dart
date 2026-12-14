import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/api/api_client.dart';
import 'package:hinata/core/repositories/dashboard_repository.dart';

/// The report overview's question (HP-18): a period by its first and last day,
/// and its length in days for a server that only reads that.
void main() {
  test('asks for the period and, for older servers, its days', () async {
    final api = _RecordingApiClient()
      ..response = {'projectId': 'p1', 'days': 30};

    final overview = await DashboardRepository(
      api,
    ).overview('p1', from: DateTime(2026, 3, 1), to: DateTime(2026, 3, 31));

    expect(api.query, {
      'projectId': 'p1',
      'from': '2026-03-01',
      'to': '2026-03-31',
      'days': '31',
    });
    // An older server's answer names no first day: it counted its last days.
    expect(overview.from, isNull);
    expect(overview.days, 30);
  });
}

class _RecordingApiClient implements ApiClient {
  Map<String, dynamic>? query;
  Object? response;

  @override
  Future<dynamic> get(String path, {Map<String, dynamic>? query}) async {
    this.query = query;
    return response;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not faked');
}
