import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/blocs/view_preferences_cubit.dart';
import 'package:hinata/core/view_preferences/view_choice.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';

import '../../support/timer_surface_fakes.dart';
import '../../support/view_preferences_fakes.dart';

/// One page's choice (HP-39): read from the account, written as "nothing" when
/// it is the default, and told about a choice the page did not make itself.
void main() {
  late ViewPreferencesCubit prefs;

  setUp(() {
    HydratedBloc.storage = MemoryStorage();
    prefs = ViewPreferencesCubit(
      FakeViewPreferencesRepository(),
      settle: const Duration(milliseconds: 5),
    );
  });

  tearDown(() => prefs.close());

  ViewChoice<_Zoom> choice({void Function(_Zoom)? onChanged}) => ViewChoice(
    prefs,
    key: 'gantt:zoom',
    options: _Zoom.values,
    fallback: _Zoom.week,
    onChanged: onChanged,
  );

  test('reads the account, and the fallback when it holds nothing', () {
    expect(choice().value, _Zoom.week);
    prefs.adopt({'gantt:zoom': 'month'});
    expect(choice().value, _Zoom.month);
  });

  test('a choice is stored by name, and the default as nothing', () {
    final zoom = choice();
    zoom.choose(_Zoom.month);
    expect(prefs.state['gantt:zoom'], 'month');
    zoom.choose(_Zoom.week);
    expect(prefs.state.values.containsKey('gantt:zoom'), isFalse);
    zoom.dispose();
  });

  test('hears of a choice made elsewhere, not of its own', () async {
    final heard = <_Zoom>[];
    final zoom = choice(onChanged: heard.add);
    zoom.choose(_Zoom.month);
    await Future<void>.delayed(Duration.zero);
    expect(heard, isEmpty);

    prefs.adopt({'gantt:zoom': 'week'});
    await Future<void>.delayed(Duration.zero);
    // The account read keeps what this device has not written yet.
    expect(heard, isEmpty);

    // Written, the next read from another device moves it.
    await prefs.flush();
    prefs.adopt({'gantt:zoom': 'week'});
    await Future<void>.delayed(Duration.zero);
    expect(heard, [_Zoom.week]);
    zoom.dispose();
  });

  test('without the cubit the choice lives on the page', () {
    final zoom = ViewChoice<_Zoom>(
      null,
      key: 'gantt:zoom',
      options: _Zoom.values,
      fallback: _Zoom.week,
    );
    zoom.choose(_Zoom.month);
    expect(zoom.value, _Zoom.month);
    zoom.dispose();
  });

  test('a flag reads as on and off', () {
    expect(ViewFlag.of(true), ViewFlag.on);
    expect(ViewFlag.off.isOn, isFalse);
  });
}

enum _Zoom { week, month }
