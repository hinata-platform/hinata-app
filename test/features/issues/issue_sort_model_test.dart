/// The order of the issue list (HP-66) and the columns of its wide table:
/// what a click on a column head does, what the sort menu does, what the
/// server is asked for, and which columns a window shows.
library;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/features/issues/issue_columns.dart';
import 'package:hinata/features/issues/issue_filter.dart';
import 'package:hinata/features/issues/issues_screen.dart'
    show kIssueTableMinWidth;

void main() {
  group('IssueSort', () {
    test('a column head runs its field one way, the other, then lets go', () {
      var sort = IssueSort.standard;

      sort = sort.afterHeadTap(IssueField.priority);
      expect(sort, IssueSort.priorityAsc);
      sort = sort.afterHeadTap(IssueField.priority);
      expect(sort, IssueSort.priorityDesc);
      sort = sort.afterHeadTap(IssueField.priority);
      expect(sort, IssueSort.standard);
    });

    test('the moments an issue changed start with the latest', () {
      expect(
        IssueSort.standard.afterHeadTap(IssueField.updated),
        IssueSort.updatedDesc,
      );
      expect(
        IssueSort.updatedDesc.afterHeadTap(IssueField.updated),
        IssueSort.updatedAsc,
      );
      expect(
        IssueSort.updatedAsc.afterHeadTap(IssueField.updated),
        IssueSort.standard,
      );
    });

    test('another column head starts that field afresh', () {
      expect(
        IssueSort.titleDesc.afterHeadTap(IssueField.due),
        IssueSort.dueAsc,
      );
    });

    test('the menu turns the field in force around and never lets go', () {
      expect(IssueSort.dueAsc.afterMenuPick(IssueField.due), IssueSort.dueDesc);
      expect(IssueSort.dueDesc.afterMenuPick(IssueField.due), IssueSort.dueAsc);
      expect(
        IssueSort.standard.afterMenuPick(IssueField.created),
        IssueSort.createdDesc,
      );
    });

    test('asks the server for the field and the direction', () {
      expect(IssueSort.standard.wire, 'updated');
      expect(IssueSort.priorityAsc.wire, 'priority_asc');
      expect(IssueSort.assigneeDesc.wire, 'assignee_desc');
      for (final sort in IssueSort.values.skip(1)) {
        expect(
          sort.wire,
          '${sort.field!.token}_${sort.ascending ? 'asc' : 'desc'}',
        );
      }
    });

    test('every field runs both ways, and the orders kept before stay', () {
      for (final field in IssueField.values) {
        expect(IssueSort.by(field, ascending: true).field, field);
        expect(IssueSort.by(field, ascending: false).ascending, isFalse);
      }
      // What the account held before HP-66 still names the same order.
      for (final name in [
        'createdDesc',
        'createdAsc',
        'updatedDesc',
        'updatedAsc',
      ]) {
        expect(IssueSort.values.map((s) => s.name), contains(name));
      }
      expect(IssueSort.createdAsc.wire, 'created_asc');
    });
  });

  group('the columns of the wide table', () {
    const scaler = TextScaler.noScaling;
    const standard = kIssueDefaultColumns;

    test('the default columns fit the narrowest table', () {
      final shown = issueColumnsShown(
        chosen: standard,
        width: kIssueTableMinWidth,
        scaler: scaler,
      );
      expect(shown, [
        IssueField.key,
        IssueField.title,
        IssueField.state,
        IssueField.priority,
        IssueField.assignee,
        IssueField.due,
      ]);
    });

    test('what does not fit goes, the last first, and comes back', () {
      final chosen = {...standard, IssueField.reporter, IssueField.created};
      final narrow = issueColumnsShown(
        chosen: chosen,
        width: kIssueTableMinWidth,
        scaler: scaler,
      );
      expect(narrow, isNot(contains(IssueField.created)));
      expect(narrow, containsAllInOrder([IssueField.key, IssueField.title]));

      final wide = issueColumnsShown(
        chosen: chosen,
        width: 1800,
        scaler: scaler,
      );
      expect(wide, containsAll(chosen));
    });

    test('the column the list runs by stays in sight', () {
      final shown = issueColumnsShown(
        chosen: standard,
        width: kIssueTableMinWidth,
        scaler: scaler,
        keep: IssueField.updated,
      );
      expect(shown, contains(IssueField.updated));
      expect(issueColumnsFit(shown, kIssueTableMinWidth, scaler), isTrue);
    });

    test('larger text needs more room', () {
      const large = TextScaler.linear(1.6);
      final shown = issueColumnsShown(
        chosen: IssueField.values.toSet(),
        width: 1400,
        scaler: large,
      );
      expect(issueColumnsFit(shown, 1400, large), isTrue);
      expect(shown.length, lessThan(IssueField.values.length));
    });
  });
}
