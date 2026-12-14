import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';

import '../api/api_client.dart';
import '../repositories/account_repository.dart';

/// How this person last looked at each page (HP-39): a board grouped by epic,
/// the issue list sorted by priority, the calendar on its month. Keys come
/// from `ViewPrefKeys`, values are the names of the choices.
class ViewPreferences extends Equatable {
  const ViewPreferences([this.values = const {}, this.pending = const {}]);

  static const empty = ViewPreferences();

  /// Every choice, as the pages read it.
  final Map<String, String> values;

  /// Choices made on this device that the account does not hold yet: a value
  /// to set, or null to forget the key.
  final Map<String, String?> pending;

  String? operator [](String key) => values[key];

  /// The choice stored under [key] among [options], or [fallback] when there
  /// is none or it names a choice this build does not know.
  T choice<T extends Enum>(String key, List<T> options, T fallback) {
    final name = values[key];
    if (name == null) return fallback;
    for (final option in options) {
      if (option.name == name) return option;
    }
    return fallback;
  }

  /// [server]'s choices with what is still [pending] here on top.
  static ViewPreferences merged(
    Map<String, String> server,
    Map<String, String?> pending,
  ) => ViewPreferences(
    Map.unmodifiable(applied(server, pending)),
    Map.unmodifiable(pending),
  );

  /// [base] with [changes] on top: a value sets its key, null forgets it.
  static Map<String, String> applied(
    Map<String, String> base,
    Map<String, String?> changes,
  ) {
    final values = Map<String, String>.of(base);
    changes.forEach((key, value) {
      if (value == null) {
        values.remove(key);
      } else {
        values[key] = value;
      }
    });
    return values;
  }

  @override
  List<Object?> get props => [values, pending];
}

/// The person's view choices as one live value, app-wide.
///
/// Lives on the account, so every device opens a page the way it was left,
/// and is hydrated on the device, so a page opened before the account read
/// returns already shows it. A choice shows at once; the writes of a burst
/// (switching back and forth, three pages in a row) are collected for
/// [settle] and sent as one request, and requests run one after another.
///
/// What is not written yet is part of the state and so of the device's copy:
/// a run that ends before the write leaves it to the next one. A choice the
/// server could not take because the connection failed stays pending and
/// travels with the next write, and so does one the server could not take
/// right now (404 from a server without the endpoint yet, 408, 429). One it
/// refused for good (any other 4xx) is kept for this run only, on top of every
/// later account read, because the same body would be refused again.
///
/// Pending choices belong to the account they were made under: [scope] names
/// it (server and person), and a write whose scope no longer matches is
/// dropped instead of being sent under somebody else's session.
class ViewPreferencesCubit extends HydratedCubit<ViewPreferences> {
  ViewPreferencesCubit(
    this._account, {
    this.settle = defaultSettle,
    String? Function()? scope,
  }) : _scope = scope,
       super(ViewPreferences.empty);

  final AccountRepository _account;

  /// The account the app speaks to now, or null while there is none. Without
  /// it (tests, a single-account host) every write goes out.
  final String? Function()? _scope;

  /// The account the pending choices were made under; persisted with them.
  String? _pendingScope;

  /// The scope of choices made while nobody was signed in; no account has it.
  static const _kNoAccount = '#';

  /// Choices the server refused for good, kept on this device for this run.
  Map<String, String?> _kept = const {};

  /// How long a burst of choices is collected before it is written.
  final Duration settle;

  static const Duration defaultSettle = Duration(milliseconds: 600);

  /// Fixed: the default is `runtimeType.toString()`, which a web release
  /// build minifies and a rename would change, and either loses the cache.
  @override
  String get storagePrefix => 'ViewPreferencesCubit';

  Timer? _collect;
  Future<void>? _inFlight;
  bool _again = false;

  /// What the account held at the last read or write, without this device's
  /// pending choices.
  Map<String, String>? _server;

  /// Bumped by [reset]: a request of an earlier generation belongs to the
  /// account that left, and its answer is dropped.
  int _generation = 0;

  /// Set once the server answered that it keeps no view choices (404): the
  /// choices stay pending on this device, and no more writes go out this run.
  bool _unsupported = false;

  /// Takes the choices an account read brought. What this device chose and
  /// has not written yet stays on top of them, and goes out now.
  void adopt(Map<String, String> fromServer) {
    _server = fromServer;
    _show(ViewPreferences.merged(_withKept(fromServer), state.pending));
    if (state.pending.isNotEmpty && _inFlight == null && _collect == null) {
      unawaited(flush());
    }
  }

  /// Remembers [value] for [key], or forgets the key for null, and writes it
  /// to the account a moment later.
  void remember(String key, String? value) {
    if (state[key] == value && !state.pending.containsKey(key)) return;
    if (state.pending.isEmpty) {
      // Made while no account is signed in: shown here, never sent under the
      // account that signs in next.
      _pendingScope = _scope == null ? null : (_scope() ?? _kNoAccount);
    }
    // Chosen again: the server decides anew, the refusal no longer stands.
    if (_kept.containsKey(key)) _kept = {..._kept}..remove(key);
    final pending = {...state.pending, key: value};
    _show(ViewPreferences.merged(_withKept(_serverOrShown()), pending));
    _collect?.cancel();
    _collect = Timer(settle, () {
      _collect = null;
      unawaited(flush());
    });
  }

  /// Writes what is pending now, without waiting for the burst to end.
  Future<void> flush() {
    _collect?.cancel();
    _collect = null;
    final running = _inFlight;
    if (running != null) {
      _again = true;
      return running;
    }
    if (state.pending.isEmpty || _unsupported) return Future.value();
    if (_scope case final current?) {
      final scope = current();
      if (scope == null) return Future.value();
      _pendingScope ??= scope;
      if (_pendingScope != scope) {
        // Made under another account: never sent under this one.
        _pendingScope = null;
        _show(ViewPreferences.merged(_withKept(_serverOrShown()), const {}));
        return Future.value();
      }
    }
    final request = _send();
    _inFlight = request;
    return request;
  }

  Future<void> _send() async {
    final generation = _generation;
    final sent = state.pending;
    try {
      final saved = await _account.updateViewPreferences(sent);
      if (generation != _generation || isClosed) return;
      _server = saved;
      _show(ViewPreferences.merged(_withKept(saved), _without(sent)));
    } on ApiFailure catch (error) {
      if (generation != _generation || isClosed) return;
      // A server without the endpoint yet: asked again on the next start,
      // when it may have been updated, not on every choice until then.
      if (error.statusCode == 404) _unsupported = true;
      if (_refusedForGood(error.statusCode)) {
        // Kept here as the values show them, no longer pending.
        _kept = {..._kept, ...sent};
        _show(
          ViewPreferences.merged(_withKept(_serverOrShown()), _without(sent)),
        );
      }
    } catch (_) {
      // Not reached: the choices stay pending for the next write.
    } finally {
      if (generation == _generation) _inFlight = null;
    }
    if (generation != _generation || isClosed) return;
    if (state.pending.isEmpty) _pendingScope = null;
    if (_again) {
      _again = false;
      if (state.pending.isNotEmpty) await flush();
    }
  }

  /// A 4xx the same body would meet again. 401 (a session that ends or is
  /// being renewed), 404 (a server without the endpoint yet), 408 and 429
  /// pass, and the choice is sent again later.
  static bool _refusedForGood(int? status) =>
      status != null &&
      status >= 400 &&
      status < 500 &&
      status != 401 &&
      status != 404 &&
      status != 408 &&
      status != 429;

  Map<String, String> _withKept(Map<String, String> server) =>
      _kept.isEmpty ? server : ViewPreferences.applied(server, _kept);

  /// The pending choices without what [sent] carried, unless a key was
  /// chosen again meanwhile.
  Map<String, String?> _without(Map<String, String?> sent) => {
    for (final entry in state.pending.entries)
      if (!sent.containsKey(entry.key) || sent[entry.key] != entry.value)
        entry.key: entry.value,
  };

  /// The account's choices as far as this device knows them: the last read
  /// or write, or before either, what was hydrated less what is pending.
  Map<String, String> _serverOrShown() =>
      _server ??
      {
        for (final entry in state.values.entries)
          if (!state.pending.containsKey(entry.key)) entry.key: entry.value,
      };

  void _show(ViewPreferences next) {
    if (next != state) emit(next);
  }

  /// Nothing left of the person: at sign-out, account deletion and a server
  /// switch. A request still out is ignored when it answers.
  void reset() {
    _generation++;
    _collect?.cancel();
    _collect = null;
    _inFlight = null;
    _again = false;
    _server = null;
    _kept = const {};
    _unsupported = false;
    _pendingScope = null;
    _show(ViewPreferences.empty);
  }

  @override
  ViewPreferences? fromJson(Map<String, dynamic> json) {
    final values = json['values'];
    if (values is! Map) return null;
    final pending = json['pending'];
    final scope = json['scope'];
    _pendingScope = scope is String ? scope : null;
    return ViewPreferences(
      Map.unmodifiable({
        for (final entry in values.entries)
          if (entry.key is String && entry.value is String)
            entry.key as String: entry.value as String,
      }),
      Map.unmodifiable({
        if (pending is Map)
          for (final entry in pending.entries)
            if (entry.key is String &&
                (entry.value == null || entry.value is String))
              entry.key as String: entry.value as String?,
      }),
    );
  }

  @override
  Map<String, dynamic>? toJson(ViewPreferences state) => {
    'values': state.values,
    if (state.pending.isNotEmpty) 'pending': state.pending,
    if (state.pending.isNotEmpty && _pendingScope != null)
      'scope': _pendingScope,
  };

  @override
  Future<void> close() {
    _collect?.cancel();
    return super.close();
  }
}
