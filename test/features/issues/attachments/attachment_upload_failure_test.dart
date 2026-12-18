import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/api/api_client.dart';
import 'package:hinata/core/repositories/issue_repository.dart';
import 'package:hinata/core/util/file_pick.dart';
import 'package:hinata/features/issues/attachments/attachments_section.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../support/recording_fake.dart';

/// A file the server refuses never sits in the list, and a failed upload that
/// does keep its tile can still be retried or dismissed.
void main() {
  final key = GlobalKey<AttachmentsSectionState>();
  final file = ChosenFile(
    name: 'docker-compose.dev.yml',
    size: 4300,
    bytes: Uint8List(4300),
  );

  Future<FakeIssueRepository> pumpSection(
    WidgetTester tester,
    void Function(FakeIssueRepository issues) arrange,
  ) async {
    final events = StreamController<List<int>>();
    addTearDown(events.close);
    final issues = FakeIssueRepository()
      ..answer<Stream<List<int>>>(#attachmentEventStream, events.stream);
    arrange(issues);
    await tester.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<IssueRepository>.value(value: issues),
          RepositoryProvider<ApiClient>.value(value: FakeApiClient()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AttachmentsSection(
                key: key,
                issueId: 'i1',
                initial: const [],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return issues;
  }

  int uploads(FakeIssueRepository issues) =>
      issues.calls.where((c) => c.memberName == #uploadAttachment).length;

  testWidgets('a file the server refuses leaves the list', (tester) async {
    await pumpSection(
      tester,
      (issues) => issues.fail(
        #uploadAttachment,
        ApiFailure('error.upload.refused.type', statusCode: 415),
      ),
    );

    key.currentState!.enqueue([file]);
    await tester.pump();
    await tester.pump();

    expect(find.text('docker-compose.dev.yml'), findsNothing);
    expect(find.text('issues.attachments.uploadFailed'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a dropped connection keeps the tile, and cancel removes it', (
    tester,
  ) async {
    final issues = await pumpSection(
      tester,
      (issues) => issues.fail(#uploadAttachment, ApiFailure('errors.network')),
    );

    key.currentState!.enqueue([file]);
    await tester.pump();
    await tester.pump();
    expect(find.text('issues.attachments.uploadFailed'), findsOneWidget);

    await tester.tap(find.byIcon(LucideIcons.refreshCw));
    await tester.pump();
    await tester.pump();
    expect(uploads(issues), 2);

    await tester.tap(find.byIcon(LucideIcons.x));
    await tester.pump();
    expect(find.text('docker-compose.dev.yml'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });
}
