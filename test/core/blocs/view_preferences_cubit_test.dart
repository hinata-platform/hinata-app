import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/blocs/view_preferences_cubit.dart';
import 'package:hinata/core/models/account_models.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';

import '../../support/timer_surface_fakes.dart';
import '../../support/view_preferences_fakes.dart';

/// How the person last looked at each page lives on the account and is
/// cached on the device (HP-39). What is worth pinning: the cache key never
/// moves, a choice shows at once, a burst is one write, nothing chosen here is
/// lost to a late account read or a dropped connection, and a sign-out leaves
/// nothing of the person behind.
void main() {
  late MemoryStorage storage;
  late FakeViewPreferencesRepository account;

  setUp(() {
    storage = MemoryStorage();
    HydratedBloc.storage = storage;
    account = FakeViewPreferencesRepository();
  });

  ViewPreferencesCubit cubit({String? Function()? scope}) =>
      ViewPreferencesCubit(
        account,
        settle: const Duration(milliseconds: 20),
        scope: scope,
      );

  test('hydrates under a fixed key, from what a previous run wrote', () async {
    storage.values['ViewPreferencesCubit'] = {
      'values': {'gantt:zoom': 'month'},
    };
    final prefs = cubit();
    expect(prefs.storagePrefix, 'ViewPreferencesCubit');
    expect(prefs.state['gantt:zoom'], 'month');
    await prefs.close();
  });

  test(
    'a choice shows at once and a burst is written as one request',
    () async {
      {
        final prefs = cubit();
        prefs.remember('board:b1:grouping', 'epic');
        prefs.remember('board:b1:grouping', 'assignee');
        prefs.remember('gantt:zoom', 'month');
        expect(prefs.state['board:b1:grouping'], 'assignee');
        expect(account.writes, isEmpty);

        await _settled();

        expect(account.writes, [
          {'board:b1:grouping': 'assignee', 'gantt:zoom': 'month'},
        ]);
        expect(prefs.state.pending, isEmpty);
        await prefs.close();
      }
    },
  );

  test('choosing the default again forgets the key on the account', () async {
    {
      final prefs = cubit();
      prefs.adopt({'issues:sort': 'createdDesc'});
      prefs.remember('issues:sort', null);
      await _settled();

      expect(account.writes.single, {'issues:sort': null});
      expect(prefs.state['issues:sort'], isNull);
      await prefs.close();
    }
  });

  test('choice reads a stored name, and a name this build does not know '
      'reads as the fallback', () {
    const prefs = ViewPreferences({'a': 'month', 'b': 'decade'});
    expect(prefs.choice('a', _Span.values, _Span.week), _Span.month);
    expect(prefs.choice('b', _Span.values, _Span.week), _Span.week);
    expect(prefs.choice('c', _Span.values, _Span.week), _Span.week);
  });

  test('an account read that arrives later keeps what this device chose '
      'meanwhile', () async {
    {
      final prefs = cubit();
      prefs.remember('gantt:zoom', 'month');
      prefs.adopt({'gantt:zoom': 'week', 'issues:grouping': 'state'});

      expect(prefs.state['gantt:zoom'], 'month');
      expect(prefs.state['issues:grouping'], 'state');
      await _settled();
      expect(account.held['gantt:zoom'], 'month');
      await prefs.close();
    }
  });

  test('a write that never reached the server stays pending and goes with '
      'the next one', () async {
    {
      final prefs = cubit();
      account.failWith = 0;
      prefs.remember('gantt:zoom', 'month');
      await _settled();
      expect(prefs.state.pending, {'gantt:zoom': 'month'});

      account.failWith = null;
      prefs.remember('issues:grouping', 'state');
      await _settled();

      expect(account.writes.last, {
        'gantt:zoom': 'month',
        'issues:grouping': 'state',
      });
      expect(prefs.state.pending, isEmpty);
      await prefs.close();
    }
  });

  test('a refused write is kept on the device and not sent again', () async {
    {
      final prefs = cubit();
      account.failWith = 409;
      prefs.remember('gantt:zoom', 'month');
      await _settled();

      expect(prefs.state['gantt:zoom'], 'month');
      expect(prefs.state.pending, isEmpty);
      account.failWith = null;
      prefs.remember('issues:grouping', 'state');
      await _settled();
      expect(account.writes.last, {'issues:grouping': 'state'});
      await prefs.close();
    }
  });

  test(
    'a refused choice outlives a later account read that lacks it',
    () async {
      final prefs = cubit();
      account.failWith = 400;
      prefs.remember('gantt:zoom', 'month');
      await _settled();

      prefs.adopt({'issues:sort': 'priority'});

      expect(prefs.state['gantt:zoom'], 'month');
      expect(prefs.state['issues:sort'], 'priority');
      await prefs.close();
    },
  );

  test('a refused choice made again goes to the server and is no longer '
      'held over its answer', () async {
    final prefs = cubit();
    account.failWith = 409;
    prefs.remember('gantt:zoom', 'month');
    await _settled();

    account.failWith = null;
    prefs.remember('gantt:zoom', null);
    await _settled();

    expect(account.writes.last, {'gantt:zoom': null});
    expect(prefs.state['gantt:zoom'], isNull);
    await prefs.close();
  });

  test(
    'a session being renewed, a server without the endpoint yet, or one '
    'that asks to wait keeps the choice pending for the next write',
    () async {
      for (final status in [401, 404, 408, 429]) {
        final prefs = cubit();
        account.failWith = status;
        prefs.remember('gantt:zoom', 'month');
        await _settled();

        expect(prefs.state.pending, {'gantt:zoom': 'month'}, reason: '$status');
        account.failWith = null;
        prefs.reset();
        await prefs.close();
      }
    },
  );

  test(
    'a choice made under one account is never written under the next',
    () async {
      var scope = 'https://a.example#u1';
      final prefs = cubit(scope: () => scope);
      final gate = Completer<void>();
      account.gate = gate.future;
      prefs.remember('issues:sort', 'priority');
      await _settled();
      account.gate = null;
      gate.complete();
      await _settled();
      expect(account.writes, [
        {'issues:sort': 'priority'},
      ]);

      prefs.remember('gantt:zoom', 'month');
      scope = 'https://b.example#u2';
      await _settled();

      expect(account.writes, hasLength(1));
      expect(prefs.state.pending, isEmpty);
      expect(prefs.state['gantt:zoom'], isNull);
      await prefs.close();
    },
  );

  test('a server without the endpoint is asked once a run', () async {
    final prefs = cubit();
    account.failWith = 404;
    prefs.remember('gantt:zoom', 'month');
    await _settled();
    prefs.remember('issues:sort', 'priority');
    prefs.adopt(const {});
    await _settled();

    expect(account.writes, hasLength(1));
    expect(prefs.state.pending, {
      'gantt:zoom': 'month',
      'issues:sort': 'priority',
    });
    account.failWith = null;
    await prefs.close();
  });

  test('a choice made while nobody is signed in is never written', () async {
    String? scope;
    final prefs = cubit(scope: () => scope);
    prefs.remember('gantt:zoom', 'month');
    scope = 'https://a.example#u1';
    await _settled();

    expect(account.writes, isEmpty);
    expect(prefs.state.pending, isEmpty);
    await prefs.close();
  });

  test('pending choices carry their account across runs', () async {
    storage.values['ViewPreferencesCubit'] = {
      'values': {'gantt:zoom': 'month'},
      'pending': {'gantt:zoom': 'month'},
      'scope': 'https://a.example#u1',
    };
    final other = cubit(scope: () => 'https://b.example#u2');
    other.adopt(const {});
    await _settled();
    expect(account.writes, isEmpty);
    await other.close();

    storage.values['ViewPreferencesCubit'] = {
      'values': {'gantt:zoom': 'month'},
      'pending': {'gantt:zoom': 'month'},
      'scope': 'https://a.example#u1',
    };
    final same = cubit(scope: () => 'https://a.example#u1');
    same.adopt(const {});
    await _settled();
    expect(account.writes.single, {'gantt:zoom': 'month'});
    await same.close();
  });

  test(
    'a choice made while a write is out follows it, never beside it',
    () async {
      {
        final prefs = cubit();
        final gate = Completer<void>();
        account.gate = gate.future;
        prefs.remember('gantt:zoom', 'month');
        await _settled();
        prefs.remember('gantt:zoom', 'week');
        await _settled();
        expect(account.writes, hasLength(1));

        account.gate = null;
        gate.complete();
        await _settled();

        expect(account.writes, [
          {'gantt:zoom': 'month'},
          {'gantt:zoom': 'week'},
        ]);
        expect(prefs.state['gantt:zoom'], 'week');
        expect(prefs.state.pending, isEmpty);
        await prefs.close();
      }
    },
  );

  test('what a run could not write is kept on the device and sent after the '
      'next account read', () async {
    storage.values['ViewPreferencesCubit'] = {
      'values': {'gantt:zoom': 'month'},
      'pending': {'gantt:zoom': 'month'},
    };
    final prefs = cubit();
    prefs.adopt(const {});
    await Future<void>.delayed(Duration.zero);

    expect(account.writes.single, {'gantt:zoom': 'month'});
    expect(prefs.state['gantt:zoom'], 'month');
    await prefs.close();
  });

  test(
    'reset leaves nothing of the person and ignores the answer still out',
    () async {
      {
        final prefs = cubit();
        final gate = Completer<void>();
        account.gate = gate.future;
        prefs.remember('gantt:zoom', 'month');
        await _settled();

        prefs.reset();
        gate.complete();
        await _settled();

        expect(prefs.state, ViewPreferences.empty);
        expect(storage.values['ViewPreferencesCubit'], {'values': const {}});
        await prefs.close();
      }
    },
  );

  test('the account read parses only string choices', () {
    expect(viewPreferencesFromJson({'a': 'x', 'b': 1, 'c': null, 'd': 'y'}), {
      'a': 'x',
      'd': 'y',
    });
    expect(viewPreferencesFromJson(null), isEmpty);
  });
}

/// Longer than the cubit's collecting, and every answer in.
Future<void> _settled() =>
    Future<void>.delayed(const Duration(milliseconds: 60));

enum _Span { week, month }
