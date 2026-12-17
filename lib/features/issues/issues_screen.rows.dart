part of 'issues_screen.dart';

/// A grouped-section header that toggles its rows on tap, with a chevron that
/// rotates to point right when collapsed — the same affordance as the board's
/// swimlanes.
class _CollapsibleHeader extends StatelessWidget {
  const _CollapsibleHeader({
    required this.collapsed,
    required this.header,
    required this.onTap,
  });

  final bool collapsed;
  final Widget header;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      child: Semantics(
        button: true,
        expanded: !collapsed,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 2),
                child: AnimatedRotation(
                  turns: collapsed ? -chevronTurn(context) : 0,
                  duration: const Duration(milliseconds: 160),
                  child: Icon(
                    LucideIcons.chevronDown,
                    size: 18,
                    color: AppColors.inkSoft,
                  ),
                ),
              ),
              Flexible(child: header),
            ],
          ),
        ),
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({
    required this.leading,
    required this.label,
    required this.count,
  });

  final Widget leading;
  final String label;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 9),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: AppType.body,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: AppColors.hairline),
            ),
            child: Text(
              '$count',
              style: TextStyle(
                fontFamily: AppTheme.fontMono,
                fontSize: AppType.caption,
                fontWeight: FontWeight.w600,
                color: AppColors.inkSoft,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 11,
      height: 11,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

/// Localised label for an enum-like [code] under [prefix] (`type`/`priority`),
/// humanising the raw code when no translation exists.
String _enumLabel(BuildContext context, String prefix, String code) {
  final key = '$prefix.${code.toLowerCase()}';
  final value = context.t(key);
  if (value != key) return value;
  return code
      .split(RegExp(r'[_ ]'))
      .where((w) => w.isNotEmpty)
      .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
      .join(' ');
}

// ───────────────────────────── table ────────────────────────────────────

/// The column heads of the wide issue table. Each orders the list when
/// clicked (HP-66): its field in its first direction, then the other way, then
/// the list's own order again. An arrow marks the column the list runs by, and
/// only once somebody chose one. While selecting, the heads move over by the
/// check box the rows gain, so every head stays over its column.
class _IssueTableHeader extends StatelessWidget {
  const _IssueTableHeader({
    required this.columns,
    required this.sort,
    required this.onSort,
    required this.selecting,
  });

  final List<IssueField> columns;
  final IssueSort sort;
  final ValueChanged<IssueSort> onSort;
  final bool selecting;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Row(
        children: [
          if (selecting) const SizedBox(width: kIssueSelectBoxWidth),
          ...issueTableCells(
            columns,
            (field) => SortableColumnHead(
              label: context.t(field.labelKey),
              ascending: sort.field == field ? sort.ascending : null,
              alignEnd: issueColumnSpecs[field]!.alignEnd,
              onTap: () => onSort(sort.afterHeadTap(field)),
            ),
          ),
          // With the 16 pt padding, the room the row's 8 pt gap, 44 pt options
          // button and 4 pt end padding take, so every head sits over its
          // column.
          const SizedBox(width: 40),
        ],
      ),
    );
  }
}

/// The narrowest list width at which the issue table still gives its title a
/// fair share, at text scale 1.
///
/// The table spends about 190 px on fixed parts (card padding, the id column,
/// the gaps, the chevron) and divides the rest 5 : 3 : 3 : 3 : 2, so the title
/// gets 5/16 of it, less its type glyph. At 1000 px that leaves the title some
/// 220 px, roughly thirty characters: enough to tell two issues apart. On a
/// tablet's ~680 px it was ~120 px, about fifteen characters, and every title
/// in the list read "Wire up project …". Below this width the list draws the
/// phone's cards instead, which give the title the full width and two lines.
const double kIssueTableMinWidth = 1000;

/// Whether a list [width] px wide draws issues as a table or as cards. One
/// rule for every issue list, so the same window never shows the table on one
/// page and cards on the next. Pass the width the list really has (a
/// [LayoutBuilder] or [SliverLayoutBuilder]), not the window's.
///
/// The threshold grows with the text scale: larger text needs more pixels for
/// the same number of characters, in the title and in the badges beside it.
bool issueTableFits(BuildContext context, double width) =>
    width >= MediaQuery.textScalerOf(context).scale(kIssueTableMinWidth);

/// The table's columns for a line nobody gave any: the default ones.
final List<IssueField> _kDefaultColumnList = [
  for (final field in IssueField.values)
    if (kIssueDefaultColumns.contains(field)) field,
];

class IssueRow extends StatelessWidget {
  const IssueRow({
    super.key,
    required this.issue,
    this.table,
    this.columns,
    this.assignee,
    this.assigneeAvatar,
    this.assigneePronouns,
    this.reporter,
    this.reporterAvatar,
    this.projectName,
    this.sprintName,
    this.onTap,
    this.palette,
    this.selectionMode = false,
    this.selected = false,
    this.onToggleSelect,
    this.onLongPress,
    this.actions = const [],
  });

  final Issue issue;

  /// Table line (true) or the phone's card (false). The host list decides it
  /// once with [issueTableFits] so its column header agrees with every row;
  /// left null, the row falls back to the window's layout class.
  final bool? table;

  /// The columns of a table line, in order; null for the table's default
  /// columns. The host list works them out once, with
  /// [issueColumnsShown], so every line and the header agree.
  final List<IssueField>? columns;

  final String? assignee;
  final String? assigneeAvatar;
  final String? assigneePronouns;

  /// The reporter's name and picture, the project's name and the sprint's,
  /// for the columns that show them.
  final String? reporter;
  final String? reporterAvatar;
  final String? projectName;
  final String? sprintName;

  final VoidCallback? onTap;

  final ProjectPalette? palette;

  /// While the host list is in multi-select mode a tap toggles this row instead
  /// of opening the issue, and a check mark is shown at the head of the row.
  final bool selectionMode;
  final bool selected;
  final VoidCallback? onToggleSelect;

  /// Long-press enters multi-select mode in the host list. Offered in the
  /// options menu too, as "Select", for anyone who cannot press and hold.
  final VoidCallback? onLongPress;

  /// What the host page adds to the options menu, above "Copy link".
  final List<IssueCardAction> actions;

  List<IssueCardAction> _actions(BuildContext context) => [
    if (onLongPress != null)
      IssueCardAction(
        label: context.t('issues.selection.select'),
        icon: LucideIcons.circleCheck,
        onSelected: onLongPress,
      ),
    ...actions,
  ];

  // With a mouse the "…" waits for a hover or focus; while selecting there is
  // no "…" at all (a tap ticks the row), so there is nothing to reveal.
  @override
  Widget build(BuildContext context) =>
      HoverReveal(enabled: !selectionMode, builder: _build);

  Widget _build(BuildContext context, HoverRevealController reveal) {
    final due = dueLabel(context, issue.dueDate);
    final compact = table == null ? context.isCompact : !table!;
    final name = assignee ?? '';

    final tap = selectionMode
        ? onToggleSelect
        // No refresh callback: the detail sheet broadcasts its changes on
        // IssueEvents, which every list that renders rows already listens to.
        : (onTap ?? () => showIssueDetailSheet(context, issueId: issue.id));
    final stateColor =
        palette?.stateColor(issue.state) ??
        AppColors.stateColor(issue.state.toUpperCase());
    // While selecting, a tap ticks the row: no menu competes with it.
    final options = selectionMode
        ? null
        : RevealOnHover(
            shown: reveal.shown,
            afterRoom: compact,
            child: IssueCardOptionsButton(
              issue: issue,
              actions: _actions(context),
              onMenuOpen: reveal.setMenuOpen,
            ),
          );
    void secondary(TapUpDetails details) => reveal.whileMenuOpen(
      () => showIssueCardMenuAt(
        context,
        details,
        issue: issue,
        actions: _actions(context),
      ),
    );

    if (compact) {
      return _selectable(
        context,
        FrostedItem(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 14, 13),
          onTap: tap,
          onSecondaryTapUp: selectionMode ? null : secondary,
          selected: selected,
          corner: options,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (selectionMode) ...[
                    _SelectBox(selected: selected),
                    const SizedBox(width: 10),
                  ],
                  TypeGlyph(type: issue.type),
                  const SizedBox(width: 8),
                  // A key never breaks; the priority's name gives way first.
                  IdMono(issue.readableId),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: MakeRoomOnHover(
                        shown: options == null ? null : reveal.shown,
                        child: PriorityFlag(
                          priority: issue.priority,
                          withLabel: true,
                        ),
                      ),
                    ),
                  ),
                  // Room for the options button in the card's corner.
                  if (options != null)
                    const SizedBox(width: HoverReveal.cornerReserve),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                issue.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppType.body,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 10),
              // The facts under the title wrap onto a second line before they
              // squeeze the state's name at large text sizes.
              Wrap(
                spacing: 12,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StateDotBadge(state: issue.state, color: stateColor),
                  if (issue.hasSubtasks) SubtaskBadge(issue: issue),
                  if (due != null)
                    _DueMeta(
                      text: due.text,
                      late: due.late,
                      offset: issue.dueOffset,
                    ),
                  if (name.isNotEmpty)
                    HiveAvatar(
                      name: name,
                      imageUrl: assigneeAvatar,
                      pronouns: assigneePronouns,
                      size: 22,
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return _selectable(
      context,
      FrostedItem(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 4, 4),
        onTap: tap,
        onSecondaryTapUp: selectionMode ? null : secondary,
        selected: selected,
        child: Row(
          children: [
            if (selectionMode) ...[
              _SelectBox(selected: selected),
              const SizedBox(width: 10),
            ],
            ...issueTableCells(
              columns ?? _kDefaultColumnList,
              (field) => _cell(
                context,
                field,
                due,
                typeColumn: columns?.contains(IssueField.type) ?? false,
              ),
            ),
            const SizedBox(width: 8),
            // The line's options where its chevron was: the line opens on a
            // tap all the same. While selecting, a blank of the same width
            // keeps every column over its head.
            options ?? const SizedBox(width: 44, height: 44),
          ],
        ),
      ),
    );
  }

  /// What a table line shows in [field]'s column. The title carries the
  /// type's glyph unless the type has a column of its own ([typeColumn]).
  Widget _cell(
    BuildContext context,
    IssueField field,
    ({String text, bool late})? due, {
    required bool typeColumn,
  }) {
    Widget start(Widget child) =>
        Align(alignment: AlignmentDirectional.centerStart, child: child);
    Widget faint(String? text, {bool mono = false, bool end = false}) => Align(
      alignment: end
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Text(
        text == null || text.isEmpty ? '—' : text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: mono ? AppTheme.fontMono : null,
          fontSize: mono ? AppType.caption : AppType.label,
          color: text == null || text.isEmpty
              ? AppColors.inkFaint
              : AppColors.inkSoft,
        ),
      ),
    );
    String? day(DateTime? at) => at == null ? null : recentDay(context, at);
    switch (field) {
      case IssueField.key:
        return IdMono(issue.readableId);
      case IssueField.title:
        return Row(
          children: [
            if (!typeColumn) ...[
              TypeGlyph(type: issue.type),
              const SizedBox(width: 9),
            ],
            Flexible(
              child: Text(
                issue.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppType.label,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (issue.tags.isNotEmpty) ...[
              const SizedBox(width: 8),
              Flexible(
                child: LabelTag(
                  issue.tags.first,
                  hue: palette?.labelHue(issue.tags.first),
                ),
              ),
            ],
            if (issue.hasSubtasks) ...[
              const SizedBox(width: 8),
              SubtaskBadge(issue: issue),
            ],
          ],
        );
      case IssueField.type:
        return Row(
          children: [
            TypeGlyph(type: issue.type),
            const SizedBox(width: 6),
            Flexible(
              child: faint(
                _enumLabel(context, 'type', issue.type.toUpperCase()),
              ),
            ),
          ],
        );
      case IssueField.state:
        return start(
          StateDotBadge(
            state: issue.state,
            color: palette?.stateColor(issue.state),
          ),
        );
      case IssueField.priority:
        return start(PriorityFlag(priority: issue.priority, withLabel: true));
      case IssueField.assignee:
        return _person(assignee, assigneeAvatar, assigneePronouns);
      case IssueField.reporter:
        return _person(reporter, reporterAvatar, null);
      case IssueField.project:
        return faint(projectName);
      case IssueField.sprint:
        return faint(issue.sprintId == null ? null : sprintName);
      case IssueField.start:
        return faint(day(issue.startDate), mono: true);
      case IssueField.due:
        return Text(
          due?.text ?? '—',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: AppTheme.fontMono,
            fontSize: AppType.caption,
            color: due != null && due.late
                ? AppColors.dangerInk
                : AppColors.inkSoft,
          ),
        );
      case IssueField.points:
        return faint(issue.storyPoints?.toString(), mono: true, end: true);
      case IssueField.estimate:
        return faint(
          issue.estimateMinutes == null
              ? null
              : fmtDuration(context, issue.estimateMinutes),
          mono: true,
          end: true,
        );
      case IssueField.spent:
        return faint(
          issue.spentMinutes == 0
              ? null
              : fmtDuration(context, issue.spentMinutes),
          mono: true,
          end: true,
        );
      case IssueField.resolved:
        return faint(day(issue.resolvedAt), mono: true);
      case IssueField.created:
        return faint(day(issue.createdAt), mono: true);
      case IssueField.updated:
        return faint(day(issue.updatedAt), mono: true);
    }
  }

  /// A person's picture and first name, or a dash for nobody.
  Widget _person(String? name, String? avatar, String? pronouns) {
    if (name == null || name.isEmpty) {
      return Text('—', style: TextStyle(color: AppColors.inkFaint));
    }
    return Row(
      children: [
        HiveAvatar(name: name, imageUrl: avatar, pronouns: pronouns, size: 24),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            name.split(' ').first,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: AppType.label, color: AppColors.inkSoft),
          ),
        ),
      ],
    );
  }

  /// Adds the long-press gesture that puts the host list into multi-select
  /// mode. [HitTestBehavior.opaque] so the press registers on the card's
  /// padding too, not only on its text.
  /// Adds the long press that starts selecting, and the same as a named
  /// action for assistive technology: a screen reader or switch user cannot
  /// press and hold, and "Select" in the actions menu says what it does. While
  /// selecting, the row reports whether it is ticked.
  Widget _selectable(BuildContext context, Widget card) {
    final longPress = onLongPress;
    if (longPress == null) return card;
    return Semantics(
      selected: selectionMode ? selected : null,
      customSemanticsActions: selectionMode
          ? null
          : {
              CustomSemanticsAction(
                label: context.t('issues.selection.select'),
              ): longPress,
            },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: longPress,
        child: card,
      ),
    );
  }
}

/// The check mark at the head of a row while selecting: an empty ring, or the
/// filled accent circle with a tick, as in a selection on iOS.
class _SelectBox extends StatelessWidget {
  const _SelectBox({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? AppColors.accent : Colors.transparent,
        border: Border.all(
          color: selected ? AppColors.accent : AppColors.inkFaint,
          width: 1.5,
        ),
      ),
      child: selected
          ? Icon(LucideIcons.check, size: 14, color: AppColors.onAccent)
          : null,
    ),
  );
}

/// The due date under a card's title, with the clock glyph when it follows
/// the project's event date and in red once it has passed.
class _DueMeta extends StatelessWidget {
  const _DueMeta({required this.text, required this.late, this.offset});

  final String text;
  final bool late;
  final RelativeDate? offset;

  @override
  Widget build(BuildContext context) {
    final color = late ? AppColors.dangerInk : AppColors.inkSoft;
    final glyph = Icon(
      offset == null ? LucideIcons.calendar : LucideIcons.calendarClock,
      size: 13,
      color: color,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // The rule behind the date, where there is one. The date stays the
        // headline, and this says it will move with the event.
        if (offset != null)
          Tooltip(message: offsetSentence(context, offset!), child: glyph)
        else
          glyph,
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(
            fontFamily: AppTheme.fontMono,
            fontSize: AppType.caption,
            color: color,
          ),
        ),
      ],
    );
  }
}
