import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/blocs/app_config_bloc.dart';
import 'package:hinata/core/models/oauth_consent.dart';
import 'package:hinata/core/models/personal_access_token.dart';
import 'package:hinata/core/repositories/auth_repository.dart';
import 'package:hinata/features/oauth/oauth_consent_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fixed_app_config.dart';
import '../../support/recording_fake.dart';

/// The consent page with every scope a connector can ask for: the card keeps
/// to the window, only the scope list scrolls, and the decision stays in view.
///
/// Nothing here asserts on translated copy: widget tests render raw i18n keys.
void main() {
  late FakeAuthRepository auth;

  setUp(() {
    auth = FakeAuthRepository();
    auth.answer<OAuthConsentInfo>(
      #oauthConsentInfo,
      const OAuthConsentInfo(
        requestId: 'r1',
        clientName: 'Claude',
        redirectHost: 'claude.ai',
        scopes: kPatScopes,
      ),
    );
  });

  Future<void> pumpAt(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryProvider<AuthRepository>.value(
          value: auth,
          child: BlocProvider<AppConfigBloc>.value(
            value: FixedAppConfig(organizationName: 'Org'),
            child: const OAuthConsentScreen(requestId: 'r1'),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('on a phone the decision is in view and the list scrolls', (
    tester,
  ) async {
    await pumpAt(tester, const Size(390, 844));

    final allow = find.text('oauthConsent.allow');
    final deny = find.text('oauthConsent.deny');
    expect(allow, findsOneWidget);
    expect(tester.getBottomLeft(deny).dy, lessThanOrEqualTo(844));
    expect(tester.getRect(allow).top, greaterThan(0));

    final list = find.byKey(const ValueKey('oauthConsent.scopeList'));
    final scrollable = find.descendant(
      of: list,
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(position.maxScrollExtent, greaterThan(0));
    expect(tester.takeException(), isNull);

    // The scope id sits under its label, so it never breaks mid-word.
    // (Untranslated in tests, the label shows the id as well.)
    final texts = find.text('issues:read');
    expect(texts, findsNWidgets(2));
    final label = tester.getRect(texts.at(0));
    final id = tester.getRect(texts.at(1));
    expect(id.left, closeTo(label.left, 1));
    expect(id.top, greaterThanOrEqualTo(label.bottom));
  });

  testWidgets('a tall window keeps the card compact', (tester) async {
    await pumpAt(tester, const Size(1280, 1600));

    final list = find.byKey(const ValueKey('oauthConsent.scopeList'));
    expect(tester.getSize(list).height, lessThanOrEqualTo(340));
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)),
        )
        .position;
    expect(position.maxScrollExtent, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('reads and changes are listed in their own sections', (
    tester,
  ) async {
    await pumpAt(tester, const Size(1280, 1000));

    expect(find.text('oauthConsent.groupRead'), findsOneWidget);
    expect(find.text('oauthConsent.groupChange'), findsOneWidget);
    final readTop = tester.getTopLeft(find.text('oauthConsent.groupRead')).dy;
    final changeTop = tester
        .getTopLeft(find.text('oauthConsent.groupChange'))
        .dy;
    expect(readTop, lessThan(changeTop));
  });

  testWidgets('on a very short window the whole card scrolls instead', (
    tester,
  ) async {
    await pumpAt(tester, const Size(800, 400));

    expect(find.text('oauthConsent.allow'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
