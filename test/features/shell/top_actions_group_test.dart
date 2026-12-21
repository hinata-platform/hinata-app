/// The compact top bar's persistent actions: notifications and settings share
/// one glass capsule on every page, on native glass and on the web's frosted
/// surface alike.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hinata/core/models/content_models.dart';
import 'package:hinata/core/repositories/notification_repository.dart';
import 'package:hinata/features/shell/app_shell.dart';
import 'package:hinata/features/shell/page_chrome.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/recording_fake.dart';

void main() {
  late FakeNotificationRepository notifications;

  setUp(() {
    notifications = FakeNotificationRepository();
    notifications.answer<({List<AppNotification> items, int total})>(
      #notificationsPage,
      (items: const <AppNotification>[], total: 0),
    );
  });

  Future<void> pump(WidgetTester tester, {String location = '/'}) async {
    final router = GoRouter(
      initialLocation: location,
      routes: [
        for (final path in ['/', '/settings'])
          GoRoute(
            path: path,
            builder: (context, state) => Scaffold(
              body: Align(
                alignment: Alignment.topRight,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ShellTopActions(location: state.uri.path, dark: false),
                    Text('at ${state.uri.path}'),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
    addTearDown(router.dispose);
    final chrome = PageChromeController();
    addTearDown(chrome.dispose);
    await tester.pumpWidget(
      RepositoryProvider<NotificationRepository>.value(
        value: notifications,
        child: PageChromeScope(
          controller: chrome,
          child: MaterialApp.router(routerConfig: router),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('native: bell and settings are one glass group', (tester) async {
    await pump(tester);

    final group = find.byKey(const ValueKey('shell.topActions.group'));
    expect(group, findsOneWidget);
    expect(tester.widget(group), isA<GlassButtonGroup>());
    final items = tester.widget<GlassButtonGroup>(group).items!;
    expect(items.map((i) => i.label), ['nav.notifications', 'nav.settings']);
    // The group's own glass shell is the only glass button: no second,
    // separate settings circle next to it.
    expect(find.byType(GlassButton), findsOneWidget);
    expect(
      find.descendant(of: group, matching: find.byType(GlassButton)),
      findsOneWidget,
    );
  });

  testWidgets('native: the settings slot opens the settings page', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(find.byTooltip('nav.settings'));
    await tester.pumpAndSettle();

    expect(find.text('at /settings'), findsOneWidget);
  });

  testWidgets('web: one frosted capsule with both slots', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await pump(tester, location: '/settings');

    final group = find.byKey(const ValueKey('shell.topActions.group'));
    expect(group, findsOneWidget);
    expect(
      find.descendant(of: group, matching: find.byTooltip('nav.notifications')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: group, matching: find.byTooltip('nav.settings')),
      findsOneWidget,
    );
    debugDefaultTargetPlatformOverride = null;
  });
}
