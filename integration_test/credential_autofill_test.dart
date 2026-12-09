/// The whole app on iOS, with the root's lifecycle handler in place: focus the
/// sign-in form, let the app go inactive as it does under Face ID for a
/// keychain entry, deliver the credential as the iOS engine's autofill message
/// (both the prompt and that message are simulated here), and sign in.
///
/// Simulator only: it wipes the app's settings and keychain on the device.
/// Needs a local server on http://localhost:8080 with the demo seed, and
/// optionally a screenshot helper on 127.0.0.1:5601 that saves
/// `xcrun simctl io` shots:
///   flutter test integration_test/credential_autofill_test.dart -d `udid` \
///     --dart-define=SCREENSHOT_MODE=true --dart-define=SHOT_PREFIX=after
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/features/auth/login_screen.dart';
import 'package:hinata/main.dart' as app;
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _prefix = String.fromEnvironment('SHOT_PREFIX', defaultValue: 'shot');

Future<void> _shot(String name) async {
  try {
    final client = HttpClient();
    final request = await client.getUrl(
      Uri.parse('http://127.0.0.1:5601/shot?name=${_prefix}_$name'),
    );
    await (await request.close()).drain<void>();
    client.close();
  } catch (_) {
    // No helper running: the assertions still decide the test.
  }
}

/// Pumps until [done] holds, failing with [what] after [seconds].
Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() done,
  String what, {
  int seconds = 30,
  List<Object> appErrors = const [],
}) async {
  for (var i = 0; i < seconds * 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (done()) return;
  }
  await _shot('timeout');
  throw TestFailure(
    'Timed out waiting for $what'
    '${appErrors.isEmpty ? '' : '; the app threw: ${appErrors.join(' | ')}'}',
  );
}

/// Lets animations finish before a screenshot; skipped without one.
Future<void> _settleForShot(WidgetTester tester) async {
  if (_prefix != 'shot') await tester.pump(const Duration(seconds: 1));
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a keychain credential fills the form and signs in', (
    tester,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    // A session from an earlier run would skip the sign-in form.
    await const FlutterSecureStorage().deleteAll();
    await prefs.setString('server_url', 'http://localhost:8080');
    await prefs.setBool('onboarding_done', true);
    await prefs.setBool('app_terms_accepted.v1', true);
    // Skips the notification permission prompt (FCM is not started).
    await prefs.setString('screenshot_route', '/login');

    // Errors the app throws are collected and fail the test at the end,
    // instead of surfacing only as a later timeout.
    final appErrors = <Object>[];
    unawaited(
      runZonedGuarded(() => app.main(const []), (error, _) {
        // Firebase is skipped in SCREENSHOT_MODE; its absence is expected.
        if (!'$error'.contains('core/no-app')) appErrors.add(error);
      }),
    );
    final fields = find.byType(EditableText);
    await _pumpUntil(
      tester,
      () => fields.evaluate().length >= 2,
      'the sign-in form',
      appErrors: appErrors,
    );
    await _settleForShot(tester);
    await _shot('1_login');

    await tester.tap(fields.first);
    await _pumpUntil(
      tester,
      () => tester
          .state<EditableTextState>(fields.first)
          .widget
          .focusNode
          .hasFocus,
      'focus in the identifier field',
      appErrors: appErrors,
    );
    await _settleForShot(tester);
    await _shot('2_focused');

    final states = tester.stateList<EditableTextState>(fields).toList();
    final username = states[0].autofillId;
    final password = states[1].autofillId;

    // The keychain's Face ID prompt: the app goes inactive.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();

    // What the iOS engine sends once Face ID succeeded. It ignores the client
    // id for this method, hence 0.
    Map<String, Object> value(String text) => {
      'text': text,
      'selectionBase': text.length,
      'selectionExtent': text.length,
      'composingBase': -1,
      'composingExtent': -1,
    };
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.textInput.name,
      SystemChannels.textInput.codec.encodeMethodCall(
        MethodCall('TextInputClient.updateEditingStateWithTag', [
          0,
          {username: value('admin'), password: value('hinata-demo-2026')},
        ]),
      ),
      (_) {},
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    List<String> texts() => tester
        .widgetList<EditableText>(fields)
        .take(2)
        .map((e) => e.controller.text)
        .toList();
    List<bool> empty() => tester
        .widgetList<InputDecorator>(find.byType(InputDecorator))
        .take(2)
        .map((d) => d.isEmpty)
        .toList();
    await _pumpUntil(
      tester,
      () => texts().every((t) => t.isNotEmpty),
      'the credential in both fields',
      appErrors: appErrors,
      seconds: 5,
    );
    await _settleForShot(tester);
    await _shot('3_after_face_id');
    expect(texts(), ['admin', 'hinata-demo-2026']);
    // A filled field never shows its label over its own text.
    expect(empty(), [false, false]);

    // Signs in against the local server with what was filled.
    await tester.tap(find.byType(FilledButton).first);
    final login = find.byType(LoginScreen);
    await _pumpUntil(
      tester,
      () => login.evaluate().isEmpty,
      'the sign-in',
      appErrors: appErrors,
    );
    await _settleForShot(tester);
    await _shot('4_signed_in');
    expect(appErrors, isEmpty);
  });
}
