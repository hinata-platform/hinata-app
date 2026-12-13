import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../blocs/view_preferences_cubit.dart';

/// A view switch that is on or off (the Gantt chart's links, a descending
/// order), as a [ViewChoice] keeps it.
enum ViewFlag {
  off,
  on;

  static ViewFlag of(bool value) => value ? on : off;

  bool get isOn => this == on;
}

/// One page's view choice, read from and written to the account (HP-39).
///
/// [value] is what the page shows. [choose] is how the page reports that the
/// person picked another; the default is written as "nothing chosen", so the
/// account only holds what differs. [onChanged] hears of a choice the page did
/// not make itself, typically the account read that arrives after a page
/// opened on a new device, so it can show it.
///
/// Without a [ViewPreferencesCubit] above it (a page pumped alone in a test,
/// a preview) the choice lives on the page only.
class ViewChoice<T extends Enum> {
  ViewChoice(
    this._prefs, {
    required this.key,
    required this.options,
    required this.fallback,
    this.onChanged,
  }) {
    _last = value;
    _sub = _prefs?.stream.listen((_) {
      final next = value;
      if (next == _last) return;
      _last = next;
      onChanged?.call(next);
    });
  }

  /// The choice under [key] for the page at [context].
  factory ViewChoice.of(
    BuildContext context, {
    required String key,
    required List<T> options,
    required T fallback,
    void Function(T value)? onChanged,
  }) => ViewChoice(
    context.read<ViewPreferencesCubit?>(),
    key: key,
    options: options,
    fallback: fallback,
    onChanged: onChanged,
  );

  /// The choice under [key] as the page at [context] opens, read once; for a
  /// page that hands it to something built before it, such as a cubit.
  static T read<T extends Enum>(
    BuildContext context, {
    required String key,
    required List<T> options,
    required T fallback,
  }) =>
      context.read<ViewPreferencesCubit?>()?.state.choice(
        key,
        options,
        fallback,
      ) ??
      fallback;

  /// Remembers [value] under [key]; [fallback] is written as nothing.
  static void write<T extends Enum>(
    BuildContext context, {
    required String key,
    required T value,
    required T fallback,
  }) => context.read<ViewPreferencesCubit?>()?.remember(
    key,
    value == fallback ? null : value.name,
  );

  final ViewPreferencesCubit? _prefs;
  final String key;
  final List<T> options;
  final T fallback;
  final void Function(T value)? onChanged;

  late T _last;
  StreamSubscription<ViewPreferences>? _sub;

  /// The choice the account holds, or [fallback].
  T get value =>
      _prefs?.state.choice(key, options, fallback) ?? _local ?? fallback;

  T? _local;

  /// Remembers [choice] for the next visit, on every device.
  void choose(T choice) {
    _last = choice;
    final prefs = _prefs;
    if (prefs == null) {
      _local = choice;
      return;
    }
    prefs.remember(key, choice == fallback ? null : choice.name);
  }

  void dispose() => unawaited(_sub?.cancel());
}
