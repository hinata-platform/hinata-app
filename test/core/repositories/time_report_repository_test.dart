import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/api/api_client.dart';
import 'package:hinata/core/models/time_report_models.dart';
import 'package:hinata/core/repositories/time_report_repository.dart';

/// A report file lists its groups in the order the summary on screen shows
/// them (HP-66); the CSV holds entries only, so it asks for no order.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a document asks for the groups in the order chosen', () async {
    final api = _RecordingApiClient();

    await TimeReportRepository(
      api,
    ).export(const ReportQuery(), 'pdf', order: ReportGroupOrder.labelAsc);

    expect(Uri.parse(api.path!).queryParameters['sort'], 'label_asc');
  });

  test('the standard order and the CSV name no order', () async {
    final api = _RecordingApiClient();
    final reports = TimeReportRepository(api);

    await reports.export(const ReportQuery(), 'xlsx');
    expect(Uri.parse(api.path!).queryParameters, isNot(contains('sort')));

    await reports.export(
      const ReportQuery(),
      'csv',
      order: ReportGroupOrder.totalDesc,
    );
    expect(Uri.parse(api.path!).queryParameters, isNot(contains('sort')));
  });
}

class _RecordingApiClient implements ApiClient {
  String? path;

  @override
  Future<({Uint8List bytes, String? Function(String name) header})> getFile(
    String path, {
    Duration? receiveTimeout,
  }) async {
    this.path = path;
    return (bytes: Uint8List(0), header: (String _) => null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not faked');
}
