import 'package:material_ui/material_ui.dart';

import 'issue_filter.dart';

/// The columns of the wide issue table (HP-66): which there are, how they
/// share the row, and which fit the room the list has.
///
/// The key and the title are always there. The state, the priority, the
/// assignee and the due date are shown until somebody hides them, as before
/// HP-66; the other fields are there to be added. A column is also how the
/// list is ordered on a wide window, so a field somebody wants to sort by is a
/// column they show.

/// How a column takes its share of the row: a part of what the fixed parts
/// leave ([flex]), never less than [minWidth] at text scale 1.
@immutable
class IssueColumnSpec {
  const IssueColumnSpec(this.flex, this.minWidth, {this.alignEnd = false});

  final int flex;
  final double minWidth;

  /// Figures line up at the end of their column, as numbers do in a table.
  final bool alignEnd;
}

/// The key column's width; fixed, as the keys are short and mono.
const double kIssueKeyWidth = 76;

/// What the check mark at the head of a line takes while selecting: the
/// 22 pt circle and the gap after it.
const double kIssueSelectBoxWidth = 32;

/// What every table line spends outside its columns: the card's padding (16
/// at the start, 4 at the end), and the options button with the gap before it.
const double _kRowChrome = 20 + 52;

const Map<IssueField, IssueColumnSpec> issueColumnSpecs = {
  IssueField.key: IssueColumnSpec(0, kIssueKeyWidth),
  IssueField.title: IssueColumnSpec(5, 220),
  IssueField.type: IssueColumnSpec(2, 96),
  IssueField.state: IssueColumnSpec(3, 110),
  IssueField.priority: IssueColumnSpec(3, 110),
  IssueField.assignee: IssueColumnSpec(3, 110),
  IssueField.reporter: IssueColumnSpec(3, 110),
  IssueField.project: IssueColumnSpec(3, 110),
  IssueField.sprint: IssueColumnSpec(3, 110),
  IssueField.start: IssueColumnSpec(2, 84),
  IssueField.due: IssueColumnSpec(2, 80),
  IssueField.points: IssueColumnSpec(1, 56, alignEnd: true),
  IssueField.estimate: IssueColumnSpec(2, 72, alignEnd: true),
  IssueField.spent: IssueColumnSpec(2, 72, alignEnd: true),
  IssueField.resolved: IssueColumnSpec(2, 84),
  IssueField.created: IssueColumnSpec(2, 84),
  IssueField.updated: IssueColumnSpec(2, 84),
};

/// Always shown: an issue is its key and its title.
const Set<IssueField> kIssueFixedColumns = {IssueField.key, IssueField.title};

/// Shown until somebody hides them: the table as it was before HP-66.
const Set<IssueField> kIssueDefaultColumns = {
  IssueField.key,
  IssueField.title,
  IssueField.state,
  IssueField.priority,
  IssueField.assignee,
  IssueField.due,
};

/// The account key a column's shown-or-hidden is kept under (HP-39).
String issueColumnPrefKey(IssueField field) => 'issues:column:${field.name}';

/// The gap before the column at [index]: wider around the title.
double issueColumnGap(int index) => index <= 2 ? 12 : 8;

/// Whether [columns], in field order, fit a line [width] px wide: the title
/// keeps the room it needs to be read and every other column its minimum.
bool issueColumnsFit(
  List<IssueField> columns,
  double width,
  TextScaler scaler,
) {
  var room = width - _kRowChrome - kIssueKeyWidth;
  var flex = 0;
  for (var i = 1; i < columns.length; i++) {
    room -= issueColumnGap(i);
    flex += issueColumnSpecs[columns[i]]!.flex;
  }
  if (room <= 0 || flex == 0) return false;
  for (final field in columns) {
    if (field == IssueField.key) continue;
    final spec = issueColumnSpecs[field]!;
    if (room * spec.flex / flex < scaler.scale(spec.minWidth)) return false;
  }
  return true;
}

/// The columns a line [width] px wide shows of [chosen]: in field order, with
/// the key and the title always, and the field the list is ordered by ([keep])
/// even where nobody chose it, so the arrow that says how the list runs is
/// never out of sight. What does not fit goes, the last chosen first; the
/// choice itself stays and comes back when the window is wide enough again.
List<IssueField> issueColumnsShown({
  required Set<IssueField> chosen,
  required double width,
  required TextScaler scaler,
  IssueField? keep,
}) {
  final columns = [
    for (final field in IssueField.values)
      if (kIssueFixedColumns.contains(field) ||
          chosen.contains(field) ||
          field == keep)
        field,
  ];
  while (!issueColumnsFit(columns, width, scaler)) {
    final drop = columns.lastIndexWhere(
      (f) => !kIssueFixedColumns.contains(f) && f != keep,
    );
    if (drop < 0) break;
    columns.removeAt(drop);
  }
  return columns;
}

/// The cells of one table line, header or issue, laid out the same way so the
/// two always line up: the key at its fixed width, every other column its
/// share, the gaps between them.
List<Widget> issueTableCells(
  List<IssueField> columns,
  Widget Function(IssueField field) cell,
) => [
  for (var i = 0; i < columns.length; i++) ...[
    if (i > 0) SizedBox(width: issueColumnGap(i)),
    if (columns[i] == IssueField.key)
      SizedBox(width: kIssueKeyWidth, child: cell(columns[i]))
    else
      Expanded(
        flex: issueColumnSpecs[columns[i]]!.flex,
        child: cell(columns[i]),
      ),
  ],
];
