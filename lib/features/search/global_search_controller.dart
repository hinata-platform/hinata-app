import 'dart:async';

import 'package:dio/dio.dart' show CancelToken;
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/repositories/search_repository.dart';
import 'command_registry.dart';
import '../../core/models/search_api.dart';
import '../../core/storage/app_storage.dart';
import 'search_hit_mapper.dart';
import 'search_models.dart';

/// A category group of results, in [SearchCat] order.
class SearchGroup {
  const SearchGroup(this.cat, this.items, {this.more = false});
  final SearchCat cat;
  final List<SearchEntry> items;

  /// Whether the category's own scope holds more than the overview shows.
  final bool more;
}

/// How many hits a server that does not say whether there are more sends per
/// category when searching everything. Only the estimate for such a server
/// reads it; a current one sends `more` per group.
const int kSearchOverviewCap = 5;

/// Drives the global search palette. Commands are matched client-side (pure UI
/// actions, instant/offline); everything else (issues, comments, projects,
/// teams, people, boards, knowledge, attachments and the modules' own records)
/// is searched server-side via `/api/v1/search` (debounced, stale responses
/// discarded). See [[project_global_search]].
class GlobalSearchController extends ChangeNotifier {
  GlobalSearchController({required this.repository, required this.storage}) {
    _recents = storage.recentSearches.toList();
  }

  final SearchRepository repository;
  final AppStorage storage;

  /// Long enough that a steady typist sends one request per pause, not one
  /// per key; a scope change waits the same, so tabbing through the chips
  /// asks only for the one it stops on.
  static const _debounce = Duration(milliseconds: 300);

  bool _disposed = false;
  Timer? _debounceTimer;
  int _reqSeq = 0;

  /// The request in flight; a newer search aborts it.
  CancelToken? _inFlight;

  // ---- client-side commands ----
  List<SearchEntry> _commands = const [];

  /// Archive trigger words. Typing one (alone or as a prefix) switches the
  /// server search to archived issues + projects; the rest of the query keeps
  /// filtering within the archive. Every supported app language is always
  /// accepted (a German user may think in either word, and the set must not
  /// depend on i18n assets being loaded); [load] adds the locale's own word
  /// from i18n on top for future languages.
  final Set<String> _archivedKeywords = {'archived', 'archiviert'};

  // ---- server results (already mapped to SearchEntry) ----
  List<SearchGroup> _serverGroups = const [];
  final Map<SearchCat, int> _counts = {};
  Map<SearchCat, int> get counts => _counts;

  /// Categories whose count stopped at the server's ceiling ("99+").
  final Set<SearchCat> _capped = {};
  Set<SearchCat> get cappedCounts => _capped;

  /// The scopes on offer: every category whose module this server runs.
  List<SearchCat> _available = SearchCat.values;
  List<SearchCat> get available => _available;

  SearchLabels? _labels;

  bool _loading = false;
  bool get loading => _loading;

  // ---- query state ----
  String _query = '';
  String get query => _query;
  SearchCat? _scope; // null = All
  SearchCat? get scope => _scope;
  int _selected = 0;
  int get selected => _selected;

  List<String> _recents = const [];
  List<String> get recents => _recents;

  // ---- derived (recomposed on every change) ----
  List<SearchGroup> _groups = const [];
  List<SearchGroup> get groups => _groups;
  List<SearchEntry> _flat = const [];

  bool get showRecents => _query.trim().isEmpty && _scope == null;
  int get flatLength => showRecents ? _recents.length : _flat.length;

  @override
  void dispose() {
    _disposed = true;
    _debounceTimer?.cancel();
    _inFlight?.cancel();
    super.dispose();
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  /// Builds the client [commands] (localised via [labels]), settles which
  /// categories this server offers and fetches the initial counts.
  Future<void> load({
    required SearchLabels labels,
    required List<PaletteCommand> commands,
    SearchModules modules = const SearchModules(),
  }) async {
    _labels = labels;
    _available = availableSearchCats(modules);
    // i18next echoes the raw key when it can't resolve (e.g. assets not yet
    // reloaded) — a dot marks that case, so never treat it as a keyword.
    final localized = labels.t('search.archivedKeyword').trim().toLowerCase();
    if (localized.isNotEmpty && !localized.contains('.')) {
      _archivedKeywords.add(localized);
    }
    _commands = _buildCommands(labels, commands);
    _recount();
    _recompose();
    _safeNotify();
    await _runSearch();
  }

  // ─────────────────────────── searching ────────────────────────────────

  /// Fires the server search for the current query/scope. A newer request
  /// aborts the one in flight, and an answer that still arrives for an older
  /// one is dropped.
  Future<void> _runSearch() async {
    _inFlight?.cancel();
    _inFlight = null;
    // Commands-only scope never needs the backend.
    if (_scope == SearchCat.commands) {
      _serverGroups = const [];
      _recompose();
      _safeNotify();
      return;
    }
    final seq = ++_reqSeq;
    final cancel = _inFlight = CancelToken();
    _loading = true;
    try {
      final parsed = _parseArchiveKeyword(_query);
      final response = await repository.search(
        query: parsed.query,
        scope: _scope?.name,
        archived: parsed.archived,
        cancelToken: cancel,
      );
      if (_disposed || seq != _reqSeq) return; // stale
      _applyResponse(response);
      _loading = false;
      _recompose();
      _safeNotify();
    } on ApiFailure {
      if (_disposed || seq != _reqSeq) return;
      _loading = false;
      _safeNotify();
    }
  }

  void _applyResponse(SearchApiResponse response) {
    // Counts come with a blank query only; a typed one leaves the last ones.
    for (final entry in response.counts.entries) {
      final cat = searchCatFromName(entry.key);
      if (cat == null) continue;
      _counts[cat] = entry.value;
      if (response.cappedCounts.contains(entry.key.toUpperCase())) {
        _capped.add(cat);
      } else {
        _capped.remove(cat);
      }
    }
    // Grouped results → SearchEntry. A category this app does not know (a
    // newer server) or whose module it does not offer is skipped.
    final labels = _labels;
    final groups = <SearchGroup>[];
    if (labels != null) {
      for (final group in response.groups) {
        final cat = searchCatFromName(group.category);
        if (cat == null || !_available.contains(cat)) continue;
        groups.add(
          SearchGroup(
            cat,
            [for (final hit in group.items) mapSearchHit(hit, labels)],
            more:
                _scope == null &&
                (group.more ?? group.items.length >= kSearchOverviewCap),
          ),
        );
      }
    }
    _serverGroups = groups;
  }

  /// The count a scope chip shows: `99+` past the server's ceiling, nothing
  /// where the server sent no count (it ran out of time for it).
  String? countLabel(SearchCat cat) {
    final count = _counts[cat];
    if (count == null) return null;
    return _capped.contains(cat) ? '99+' : '$count';
  }

  /// Detects an archive keyword ("archiviert" / "archived", any supported
  /// language) at the start of the query and strips it:
  /// `archiviert login bug` → archived search for `login bug`.
  ({String query, bool archived}) _parseArchiveKeyword(String raw) {
    final trimmed = raw.trim();
    final lower = trimmed.toLowerCase();
    for (final keyword in _archivedKeywords) {
      if (lower == keyword) return (query: '', archived: true);
      if (lower.startsWith('$keyword ')) {
        return (
          query: trimmed.substring(keyword.length).trim(),
          archived: true,
        );
      }
    }
    return (query: trimmed, archived: false);
  }

  // ─────────────────────────── composition ──────────────────────────────

  /// Combines matched commands (client) with the server groups into the final
  /// ordered, capped group list + flat selectable list.
  void _recompose() {
    final out = <SearchGroup>[];

    final commands = _matchCommands();
    if (commands.isNotEmpty) out.add(SearchGroup(SearchCat.commands, commands));

    // Server groups already arrive in category order and pre-capped.
    out.addAll(_serverGroups);

    _groups = out;
    _flat = [for (final g in out) ...g.items];
    if (_selected >= flatLength) {
      _selected = flatLength == 0 ? 0 : flatLength - 1;
    }
    if (_selected < 0) _selected = 0;
  }

  /// Client-side fuzzy match over commands (every term a substring of `keys`).
  List<SearchEntry> _matchCommands() {
    if (_scope != null && _scope != SearchCat.commands) return const [];
    final terms = _query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    final cap = _scope == SearchCat.commands ? 24 : 5;
    if (terms.isEmpty) {
      // Empty query only surfaces commands under the Commands scope.
      return _scope == SearchCat.commands
          ? _commands.take(cap).toList()
          : const [];
    }
    final scored = <({SearchEntry it, int s})>[];
    for (final it in _commands) {
      var ok = true;
      var score = 0;
      for (final term in terms) {
        final at = it.keys.indexOf(term);
        if (at == -1) {
          ok = false;
          break;
        }
        score += at;
        if (it.title.toLowerCase().startsWith(term)) score -= 40;
      }
      if (ok) scored.add((it: it, s: score));
    }
    scored.sort((a, b) => a.s - b.s);
    return [for (final e in scored.take(cap)) e.it];
  }

  void _recount() {
    _counts[SearchCat.commands] = _commands.length;
  }

  // ---- mutations ----
  void setQuery(String value) {
    _query = value;
    _selected = 0;
    _recompose(); // instant command feedback; server results follow
    _safeNotify();
    _debounceTimer?.cancel();
    _debounceTimer = Timer(_debounce, _runSearch);
  }

  void setScope(SearchCat? value) {
    _scope = value;
    _selected = 0;
    _debounceTimer?.cancel();
    // Commands need no server, so they show at once; any other scope waits
    // like typing does.
    if (value == SearchCat.commands) {
      unawaited(_runSearch());
      return;
    }
    _recompose();
    _safeNotify();
    _debounceTimer = Timer(_debounce, _runSearch);
  }

  /// Tab / Shift+Tab through `[All, ...categories]`.
  void cycleScope(bool forward) {
    final chips = <SearchCat?>[null, ..._available];
    final i = chips.indexOf(_scope);
    final next = (i + (forward ? 1 : chips.length - 1)) % chips.length;
    setScope(chips[next]);
  }

  void moveSelection(int delta) {
    final len = flatLength;
    if (len == 0) return;
    _selected = (_selected + delta).clamp(0, len - 1);
    notifyListeners();
  }

  void setSelected(int index) {
    if (index == _selected) return;
    _selected = index;
    notifyListeners();
  }

  /// The currently selected result entry (null in the recents state).
  SearchEntry? get selectedEntry {
    if (showRecents) return null;
    if (_selected < 0 || _selected >= _flat.length) return null;
    return _flat[_selected];
  }

  /// The currently selected recent query (null outside the recents state).
  String? get selectedRecent {
    if (!showRecents) return null;
    if (_selected < 0 || _selected >= _recents.length) return null;
    return _recents[_selected];
  }

  // ---- recents ----
  void pushRecent(String term) {
    final t = term.trim();
    if (t.isEmpty) return;
    final next = [
      t,
      for (final r in _recents)
        if (r.toLowerCase() != t.toLowerCase()) r,
    ].take(AppStorage.recentSearchMax).toList();
    _recents = next;
    storage.setRecentSearches(next);
    notifyListeners();
  }

  void clearRecents() {
    _recents = const [];
    storage.setRecentSearches(const []);
    _selected = 0;
    notifyListeners();
  }

  // ─────────────────────────── commands ─────────────────────────────────

  /// The palette's commands, from the registry every feature contributes to.
  ///
  /// Localized here rather than in the registry: a command is a label plus a
  /// haystack, and the haystack has to hold both what it is called in the
  /// reader's language and the English words somebody might reach for anyway.
  List<SearchEntry> _buildCommands(
    SearchLabels labels,
    List<PaletteCommand> commands,
  ) => [
    for (final command in commands)
      SearchEntry(
        cat: SearchCat.commands,
        key: 'c-${command.id}',
        title: labels.t(command.labelKey),
        subtitle: command.contextKey == null
            ? null
            : labels.t(command.contextKey!),
        keys: [
          labels.t(command.labelKey),
          if (command.contextKey != null) labels.t(command.contextKey!),
          command.keywords,
        ].join(' ').toLowerCase(),
        leadingIcon: command.icon,
        hint: command.hint,
        closesOnSelect: command.closesOnSelect,
        onSelect: command.invoke,
      ),
  ];
}
