import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/blocs/app_config_bloc.dart';
import 'package:hinata/core/storage/app_storage.dart';
import 'package:hinata/features/connect/connect_screen.dart';
import 'package:hinata/features/connect/hinata_cloud.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// "Try hinata" on the connect screen: only the official store build offers
/// the public test instance, and pressing it connects there in one step, on a
/// phone at twice the text size.
///
/// Nothing here asserts on translated copy: widget tests render raw i18n keys.
void main() {
  Future<_RecordingConfig> pump(
    WidgetTester tester, {
    required bool officialBuild,
  }) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final storage = AppStorage(
      await SharedPreferences.getInstance(),
      const FlutterSecureStorage(),
    );
    final config = _RecordingConfig(officialBuild: officialBuild);
    addTearDown(config.close);
    await tester.pumpWidget(
      RepositoryProvider<AppStorage>.value(
        value: storage,
        child: BlocProvider<AppConfigBloc>.value(
          value: config,
          child: MaterialApp(
            builder: (context, app) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: app!,
            ),
            home: const ConnectScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return config;
  }

  testWidgets('a build from source does not offer the test instance', (
    tester,
  ) async {
    await pump(tester, officialBuild: false);

    expect(find.text('connect.action'), findsOneWidget);
    expect(find.text('connect.tryAction'), findsNothing);
    expect(find.text('connect.tryPrivacy'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the official build connects to the test instance', (
    tester,
  ) async {
    final config = await pump(tester, officialBuild: true);

    final tryButton = find.text('connect.tryAction');
    await tester.ensureVisible(tryButton);
    await tester.pumpAndSettle();
    expect(find.text('connect.tryPrivacy'), findsOneWidget);

    await tester.tap(tryButton);
    await tester.pump();

    expect(config.events, [const ServerUrlSubmitted(HinataCloud.serverUrl)]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a typed address still connects there', (tester) async {
    final config = await pump(tester, officialBuild: true);

    await tester.enterText(
      find.byType(TextFormField),
      'https://hinata.example.org',
    );
    final connect = find.text('connect.action');
    await tester.ensureVisible(connect);
    await tester.pumpAndSettle();
    await tester.tap(connect);
    await tester.pump();

    expect(config.events, [
      const ServerUrlSubmitted('https://hinata.example.org'),
    ]);
  });
}

class _RecordingConfig extends Bloc<AppConfigEvent, AppConfigState>
    implements AppConfigBloc {
  _RecordingConfig({required bool officialBuild})
    : super(AppConfigState(officialBuild: officialBuild)) {
    on<AppConfigEvent>((event, _) => events.add(event));
  }

  final List<AppConfigEvent> events = [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not faked');
}
