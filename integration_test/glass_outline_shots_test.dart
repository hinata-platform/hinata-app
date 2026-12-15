/// The glass chrome of the projects, issues and time screens, photographed
/// for a visual check of the hairline outline (HP-68: on macOS it came out
/// dashed, and dotted on 1x and 2x displays).
///
/// Signs in to a local server with the demo seed and visits each screen. Each
/// picture is the app's own frame, sent as PNG to a receiver on
/// 127.0.0.1:5602 (`PUT /name.png`) that saves it; without one the test only
/// checks that every screen opens.
///
/// After each frame the test prints `GLASS_SHOT_READY <name>` and holds the
/// screen still for four seconds, so that a watcher can capture the window as
/// it is on screen (the offscreen frame does not go through the display path).
///
/// Unlike the simulator shot tests it does not wipe the app's settings or
/// keychain: it sets the server, the onboarding flags, the screenshot route
/// (which keeps push and its permission prompt off) and the theme, and signs
/// in to localhost. A sandboxed debug build still shares its settings with an
/// installed Hinata, so run it with the sandbox off in
/// DebugProfile.entitlements and with CFFIXED_USER_HOME pointing at a
/// separate home, and do not commit the entitlements change. Without
/// CFFIXED_USER_HOME the test skips itself. The demo admin
/// has to have accepted the house rules beforehand
/// (`POST /api/v1/me/rules/acceptance`), or the app stops at /rules, and the
/// time privacy notice (`POST /api/v1/time/privacy/acknowledge`), or it covers
/// /time. The server needs HINATA_TIME_TRACKING_ADVANCED_ENABLED=true for
/// /time.
///
/// ```sh
/// flutter test integration_test/glass_outline_shots_test.dart -d macos \
///   --dart-define=SHOT_PREFIX=macos-after --dart-define=THEME=light
/// ```
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hinata/core/blocs/theme_cubit.dart';
import 'package:hinata/core/router/app_router.dart' show rootNavigatorKey;
import 'package:hinata/features/auth/login_screen.dart';
import 'package:hinata/features/shell/not_found_screen.dart';
import 'package:hinata/main.dart' as app;
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Set only in the isolated run described above.
final _isolated = Platform.environment.containsKey('CFFIXED_USER_HOME');

const _prefix = String.fromEnvironment('SHOT_PREFIX', defaultValue: 'shot');
const _server = 'http://localhost:8080';
const _theme = String.fromEnvironment('THEME', defaultValue: 'light');

Future<void> _shot(WidgetTester tester, String name) async {
  try {
    final view = tester.binding.renderViews.first;
    final layer = view.debugLayer! as OffsetLayer;
    // The root layer already scales by the device pixel ratio.
    final image = await layer.toImage(
      Offset.zero & (view.size * view.flutterView.devicePixelRatio),
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final client = HttpClient();
    final request = await client.putUrl(
      Uri.parse('http://127.0.0.1:5602/${_prefix}_$name.png'),
    );
    final data = bytes!.buffer.asUint8List();
    request.contentLength = data.length;
    request.add(data);
    await (await request.close()).drain<void>();
    client.close();
  } catch (e) {
    debugPrint('SHOT $name skipped: $e');
  }
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() done,
  String what, {
  int seconds = 30,
}) async {
  for (var i = 0; i < seconds * 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (done()) return;
  }
  throw TestFailure('Timed out waiting for $what');
}

/// Lets the screen load its data and every glass surface come to rest.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('projects, issues and time open with their glass chrome', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('server_url', _server);
    await prefs.setBool('onboarding_done', true);
    await prefs.setBool('app_terms_accepted.v1', true);
    await prefs.setBool('connect_hint_seen::$_server', true);
    // Skips the notification permission prompt (FCM is not started).
    await prefs.setString('screenshot_route', '/login');
    addTearDown(() => prefs.remove('screenshot_route'));

    unawaited(
      runZonedGuarded(() => app.main(const []), (error, _) {
        debugPrint('app error: $error');
      }),
    );

    // A session for localhost may be left over from an earlier run. While it
    // is being restored the sign-in form shows disabled; filling it in then
    // does no harm, the wait below ends once the form is gone either way.
    await _pumpUntil(
      tester,
      () =>
          find.byType(LoginScreen).evaluate().isNotEmpty ||
          (rootNavigatorKey.currentContext != null &&
              GoRouter.of(
                rootNavigatorKey.currentContext!,
              ).state.matchedLocation.startsWith('/dashboard')),
      'the sign-in form or the dashboard',
    );
    if (find.byType(LoginScreen).evaluate().isNotEmpty) {
      final fields = find.byType(EditableText);
      await _pumpUntil(
        tester,
        () => fields.evaluate().length >= 2,
        'the sign-in fields',
      );
      final editables = tester.widgetList<EditableText>(fields).toList();
      editables[0].controller.text = 'admin';
      editables[1].controller.text = 'hinata-demo-2026';
      await tester.pump();
      await tester.tap(find.byType(FilledButton).first);
      await _pumpUntil(
        tester,
        () => find.byType(LoginScreen).evaluate().isEmpty,
        'the sign-in',
      );
    }

    // The iOS 27 outline (rimShade) is drawn on light backdrops.
    rootNavigatorKey.currentContext!.read<ThemeCubit>().setMode(
      _theme == 'dark' ? ThemeMode.dark : ThemeMode.light,
    );
    // Outlasts any notice the sign-in raised (they stay up to 12 s), so it
    // does not cover the chrome in the pictures.
    for (var i = 0; i < 130; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    for (final (name, route) in [
      ('projects', '/projects'),
      ('issues', '/issues'),
      ('time', '/time'),
    ]) {
      GoRouter.of(rootNavigatorKey.currentContext!).go(route);
      await _settle(tester);
      expect(
        GoRouter.of(rootNavigatorKey.currentContext!).state.matchedLocation,
        route,
      );
      // The route alone also matches when the server has the module off.
      expect(find.byType(NotFoundScreen), findsNothing);
      expect(tester.takeException(), isNull);
      await _shot(tester, name);
      // The frame above is rendered offscreen. For a picture of the window as
      // it is on screen, a watcher on the test's output captures it while
      // the screen holds still.
      debugPrint('GLASS_SHOT_READY ${_prefix}_$name');
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
  }, skip: !_isolated);
}
