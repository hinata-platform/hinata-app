import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hinata/core/router/app_router.dart';

/// A server switch sends a signed-in reader from a page in the shell to the
/// connecting splash and, once the new server answers, straight back. When the
/// answer is quick, the shell left behind is still on its way out under the
/// splash's entrance while the next one comes in: two shells, one navigator
/// key, "Duplicate GlobalKey", and the web app turned red.
void main() {
  GoRouter routerWith(Page<void> Function(GoRouterState) connecting) =>
      GoRouter(
        initialLocation: '/settings',
        routes: [
          GoRoute(
            path: '/connecting',
            pageBuilder: (_, state) => connecting(state),
          ),
          ShellRoute(
            builder: (_, _, child) =>
                LayoutBuilder(builder: (_, _) => Material(child: child)),
            routes: [
              GoRoute(
                path: '/settings',
                pageBuilder: (_, state) => CustomTransitionPage<void>(
                  key: state.pageKey,
                  transitionDuration: const Duration(milliseconds: 280),
                  child: const Text('settings'),
                  transitionsBuilder: (_, animation, _, child) =>
                      FadeTransition(opacity: animation, child: child),
                ),
              ),
            ],
          ),
        ],
      );

  Future<void> switchServer(WidgetTester tester, GoRouter router) async {
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    router.go('/connecting');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    router.go('/settings');
    await tester.pump();
    await tester.pumpAndSettle();
  }

  testWidgets('the connecting splash lets the shell go at once', (
    tester,
  ) async {
    final router = routerWith(
      (state) => gatePage(state, const Text('connecting')),
    );
    await switchServer(tester, router);
    expect(tester.takeException(), isNull);
    expect(find.text('settings'), findsOneWidget);
  });
}
