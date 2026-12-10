/// The watch submenu of an issue on a device, photographed for a visual
/// check (HP-27: its hint and its empty roster were cut off after two lines).
///
/// Signs in to a local server with the demo seed, opens the issue named by
/// ISSUE, then its "…" menu and the watch card. Each picture is the app's own
/// frame, sent as PNG to a receiver on 127.0.0.1:5602 (`PUT /name.png`) that
/// saves it; without one the assertions still decide the test.
///
/// Simulator only: it wipes the app's settings and keychain on the device.
///
/// ```sh
/// flutter test integration_test/issue_watch_menu_shots_test.dart -d DEVICE \
///   --dart-define=SCREENSHOT_MODE=true --dart-define=ISSUE=INF-8 \
///   --dart-define=SHOT_PREFIX=ios-dark
/// ```
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hinata/core/i18n/i18n.dart';
import 'package:hinata/core/router/app_router.dart' show rootNavigatorKey;
import 'package:hinata/core/widgets/glass_popup_menu.dart';
import 'package:hinata/features/auth/login_screen.dart';
import 'package:hinata/main.dart' as app;
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _prefix = String.fromEnvironment('SHOT_PREFIX', defaultValue: 'shot');
const _issue = String.fromEnvironment('ISSUE', defaultValue: 'INF-8');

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

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the watch card shows every line of its notes', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    await const FlutterSecureStorage().deleteAll();
    await prefs.setString('server_url', 'http://localhost:8080');
    await prefs.setBool('onboarding_done', true);
    await prefs.setBool('app_terms_accepted.v1', true);
    // The one-time Connect hint would sit over the issue as a sheet.
    await prefs.setBool('connect_hint_seen::http://localhost:8080', true);
    // Skips the notification permission prompt (FCM is not started).
    await prefs.setString('screenshot_route', '/login');

    unawaited(
      runZonedGuarded(() => app.main(const []), (error, _) {
        debugPrint('app error: $error');
      }),
    );

    final fields = find.byType(EditableText);
    await _pumpUntil(
      tester,
      () => fields.evaluate().length >= 2,
      'the sign-in form',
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

    GoRouter.of(rootNavigatorKey.currentContext!).go('/issues/$_issue');
    final menu = find.byWidgetPredicate((w) => w is GlassPopupMenu<Object?>);
    await _pumpUntil(tester, () => menu.evaluate().isNotEmpty, 'the issue');
    await _settle(tester);

    await _shot(tester, 'issue');
    // The issue's "…" menu: the last popup menu that takes a tap, in the
    // page's top bar on a phone and over the detail pane on a wide screen.
    await tester.tap(menu.hitTestable().last);
    await _settle(tester);
    await _shot(tester, 'menu');
    final context = rootNavigatorKey.currentContext!;
    await tester.tap(find.text(context.t('issues.watch.title')).last);
    await _settle(tester);
    await _settle(tester);
    await _shot(tester, 'watch_card');

    // INF-8 of the demo seed: admin is its assignee and nobody watches it,
    // so the card carries the hint and the empty roster.
    final notes = [
      context.t('issues.watch.implicitAssignee'),
      context.t('issues.watch.watchersTitle'),
      context.t('issues.watch.noWatchers'),
    ];
    for (final label in notes) {
      final found = find.text(label);
      expect(found, findsWidgets, reason: '"$label" is missing');
      final paragraph = tester.renderObject<RenderParagraph>(found.last);
      expect(
        paragraph.size.height,
        moreOrLessEquals(
          paragraph.getMinIntrinsicHeight(paragraph.size.width),
          epsilon: 0.5,
        ),
        reason: '"$label" is cut off',
      );
      expect(
        paragraph.didExceedMaxLines,
        isFalse,
        reason: '"$label" ends in an ellipsis',
      );
    }
  });
}
