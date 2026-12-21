import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hinata/features/auth/auth_shell.dart';
import 'package:material_ui/material_ui.dart';

/// Moving between the screens on the way in keeps one stage: the backdrop and
/// the hero stay, only the pane changes, and the system back on a screen with
/// a step before it goes back to that step instead of leaving the app.
void main() {
  Future<GoRouter> pump(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: '/login',
      routes: [
        ShellRoute(
          builder: (context, state, child) => AuthStage(
            location: state.matchedLocation,
            onBack: GoRouter.of(context).go,
            child: child,
          ),
          routes: [
            for (final path in const ['/login', '/register'])
              GoRoute(
                path: path,
                pageBuilder: (_, state) => authPage(
                  state.pageKey,
                  AuthShell(child: Text('screen $path')),
                ),
              ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('the stage stays while the pane moves', (tester) async {
    final router = await pump(tester);
    final stage = tester.state(find.byType(AuthStage));

    router.go('/register');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    // Mid-move both panes are up, on one stage, under one scaffold.
    expect(find.text('screen /login'), findsOneWidget);
    expect(find.text('screen /register'), findsOneWidget);
    expect(find.byType(Scaffold), findsOneWidget);
    await tester.pumpAndSettle();

    router.go('/login');
    await tester.pumpAndSettle();
    expect(find.text('screen /login'), findsOneWidget);
    expect(find.text('screen /register'), findsNothing);
    expect(tester.state(find.byType(AuthStage)), same(stage));
    expect(tester.takeException(), isNull);
  });

  testWidgets('back from registration goes to sign-in', (tester) async {
    final router = await pump(tester);
    router.go('/register');
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(router.routerDelegate.currentConfiguration.uri.toString(), '/login');
    expect(find.text('screen /login'), findsOneWidget);
  });
}
