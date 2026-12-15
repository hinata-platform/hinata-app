import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/features/admin/admin_form_helpers.dart';
import 'package:hinata/features/admin/admin_sso_section.dart';
import 'package:hinata/features/admin/sections/admin_moderation_entry.dart';
import 'package:material_ui/material_ui.dart';

/// Admin → Authentication (HP-23): while approval is on for the whole
/// instance, every first sign-in through a provider waits, so a provider's
/// own settings let nobody in; its card says so instead of warning about an
/// open way.
///
/// Nothing here asserts on translated copy: widget tests render raw i18n keys.
void main() {
  Map<String, dynamic> settings({required bool gate}) => {
    'app': {'requireAdminApproval': gate},
    'oidc': {'enabled': true, 'displayName': 'Firmen-SSO'},
  };

  Future<void> pump(WidgetTester tester, Map<String, dynamic> settings) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AdminSsoSection(settings: settings),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('with approval on for the instance, an open provider is not '
      'an open way and its card names the instance setting', (tester) async {
    await pump(tester, settings(gate: true));

    expect(find.text('admin.ssoApproval.instanceGate'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is AdminNote && w.tone == AdminNoteTone.warning,
      ),
      findsNothing,
    );
  });

  testWidgets('a provider that is switched off says nothing about the '
      'instance approval', (tester) async {
    await pump(tester, {
      'app': {'requireAdminApproval': true},
      'oidc': {'enabled': false},
    });
    await tester.tap(find.text('OpenID Connect'));
    await tester.pumpAndSettle();

    expect(find.text('admin.ssoApproval.domains'), findsOneWidget);
    expect(find.text('admin.ssoApproval.instanceGate'), findsNothing);
  });

  testWidgets('with approval off, an open provider is still named as an '
      'open way', (tester) async {
    await pump(tester, settings(gate: false));

    expect(find.text('admin.ssoApproval.instanceGate'), findsNothing);
    expect(find.byType(OpenWayLine), findsOneWidget);
  });

  test('providerIsOpen follows the instance approval first', () {
    final open = {'enabled': true};
    expect(providerIsOpen(open, const {}), isTrue);
    expect(providerIsOpen(open, const {'requireAdminApproval': false}), isTrue);
    expect(providerIsOpen(open, const {'requireAdminApproval': true}), isFalse);
    expect(
      providerIsOpen(const {
        'enabled': true,
        'allowedDomains': ['example.org'],
      }, const {}),
      isFalse,
    );
    expect(
      providerIsOpen(const {
        'enabled': true,
        'requireApproval': true,
      }, const {}),
      isFalse,
    );
  });
}
