import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/models/moderation_models.dart';
import 'package:hinata/features/admin/admin_form_helpers.dart';
import 'package:hinata/features/admin/sections/admin_moderation_entry.dart';
import 'package:hinata/features/admin/sections/admin_social_section.dart';
import 'package:material_ui/material_ui.dart';

/// Admin → App → Sign-in with Apple and Google (HP-25, SPEC 6.5).
///
/// Nothing here asserts on translated copy: widget tests render raw i18n keys.
void main() {
  Map<String, dynamic> settings({
    bool apple = false,
    bool google = false,
    List<String> connect = const ['apple', 'google'],
    bool gate = false,
    List<String>? domains,
  }) => {
    'app': {
      'socialAppleEnabled': apple,
      'socialGoogleEnabled': google,
      'socialConnectProviders': connect,
      'requireAdminApproval': gate,
      'socialAllowedDomains': ?domains,
    },
  };

  Map<String, dynamic> app(Map<String, dynamic> s) =>
      s['app'] as Map<String, dynamic>;

  var openedConnect = 0;
  var changes = 0;

  Future<void> pump(
    WidgetTester tester,
    Map<String, dynamic> settings, {
    bool withConnectLink = true,
  }) async {
    openedConnect = 0;
    changes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AdminSocialCard(
              settings: settings,
              onChanged: () => changes++,
              onOpenConnect: withConnectLink ? () => openedConnect++ : null,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  AdminToggle toggle(WidgetTester tester, String label) =>
      tester.widget<AdminToggle>(
        find.byWidgetPredicate((w) => w is AdminToggle && w.label == label),
      );

  const apple = 'admin.social.apple';
  const google = 'admin.social.google';

  Future<void> letToastsGo(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  }

  testWidgets('both switches start off and nothing else is said', (
    tester,
  ) async {
    await pump(tester, settings());

    expect(toggle(tester, apple).value, isFalse);
    expect(toggle(tester, google).value, isFalse);
    expect(toggle(tester, apple).onChanged, isNotNull);
    expect(toggle(tester, google).onChanged, isNotNull);
    expect(find.text('admin.social.domains'), findsNothing);
    expect(find.byType(OpenWayLine), findsNothing);
    expect(find.text('admin.social.connectRequired'), findsNothing);
  });

  testWidgets('Google on while Apple is off turns Apple on too, with a toast '
      'and a sentence that stays', (tester) async {
    final s = settings();
    await pump(tester, s);

    await tester.tap(find.text(google));
    await tester.pump();

    expect(app(s)['socialGoogleEnabled'], isTrue);
    expect(app(s)['socialAppleEnabled'], isTrue);
    expect(changes, greaterThan(0));
    expect(find.text('admin.social.appleEnabledToast'), findsOneWidget);

    await letToastsGo(tester);
    expect(find.text('admin.social.appleEnabledToast'), findsNothing);
    expect(find.text('admin.social.appleWithGoogle'), findsOneWidget);
  });

  testWidgets('Apple cannot be switched off while Google is on', (
    tester,
  ) async {
    await pump(tester, settings(apple: true, google: true));

    expect(toggle(tester, apple).onChanged, isNull);
    expect(toggle(tester, apple).subtitle, 'admin.social.appleLocked');
    expect(toggle(tester, google).onChanged, isNotNull);
  });

  testWidgets('the sentence comes from the server answer too', (tester) async {
    final s = settings(apple: true, google: true)
      ..['appleEnabledForGoogle'] = true;
    await pump(tester, s);

    expect(find.text('admin.social.appleWithGoogle'), findsOneWidget);
  });

  testWidgets('without Connect a switch cannot come on, and the card leads '
      'to Connect', (tester) async {
    await pump(tester, settings(connect: const []));

    expect(toggle(tester, apple).onChanged, isNull);
    expect(toggle(tester, google).onChanged, isNull);
    expect(find.text('admin.social.connectRequired'), findsOneWidget);

    await tester.tap(find.text('admin.social.openConnect'));
    expect(openedConnect, 1);
  });

  testWidgets('a switch that is on stays switchable off when Connect has gone '
      'away', (tester) async {
    final s = settings(apple: true, connect: const []);
    await pump(tester, s);

    expect(toggle(tester, apple).onChanged, isNotNull);
    await tester.tap(find.text(apple));
    await tester.pump();
    expect(app(s)['socialAppleEnabled'], isFalse);
  });

  testWidgets('Google alone missing at Connect keeps Apple switchable', (
    tester,
  ) async {
    await pump(tester, settings(connect: const ['apple']));

    expect(toggle(tester, apple).onChanged, isNotNull);
    expect(toggle(tester, google).onChanged, isNull);
    expect(find.text('admin.social.googleNotOffered'), findsOneWidget);
  });

  testWidgets('without somewhere to go, the Connect sentence has no link', (
    tester,
  ) async {
    await pump(tester, settings(connect: const []), withConnectLink: false);

    expect(find.text('admin.social.connectRequired'), findsOneWidget);
    expect(find.text('admin.social.openConnect'), findsNothing);
  });

  testWidgets('with approval off and no domains, Apple on is an open way', (
    tester,
  ) async {
    await pump(tester, settings(apple: true));

    expect(find.text('admin.social.domains'), findsOneWidget);
    final line = tester.widget<OpenWayLine>(find.byType(OpenWayLine));
    expect(line.way.way, 'social');
  });

  testWidgets('named domains close the open way and are stored plainly', (
    tester,
  ) async {
    final s = settings(apple: true);
    await pump(tester, s);

    await tester.enterText(
      find.byType(TextFormField),
      '@Example.org, uni.example  max@mail.example',
    );
    await tester.pump();

    // Only a leading @ goes; an address stays as typed, for the server to
    // refuse, rather than turning silently into another domain.
    expect(app(s)['socialAllowedDomains'], [
      'example.org',
      'uni.example',
      'max@mail.example',
    ]);
    expect(find.byType(OpenWayLine), findsNothing);
  });

  testWidgets('with approval on for the instance there are no domains, only '
      'the sentence that every first sign-in waits', (tester) async {
    await pump(tester, settings(apple: true, gate: true));

    expect(find.text('admin.social.domains'), findsNothing);
    expect(find.text('admin.social.instanceGate'), findsOneWidget);
    expect(find.byType(OpenWayLine), findsNothing);
  });

  test('closing every open way puts approval on for the instance', () {
    final s = settings(apple: true);
    requireApprovalIn(s, const [OpenWay(way: 'social')]);

    expect(app(s)['requireAdminApproval'], isTrue);
    expect(s.containsKey('social'), isFalse);
  });
}
