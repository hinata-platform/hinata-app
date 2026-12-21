import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/models/git_dev_info.dart';
import 'package:hinata/core/models/work_models.dart';
import 'package:hinata/core/repositories/git_repository.dart';
import 'package:hinata/features/git/settings/connect_repo_wizard.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/recording_fake.dart';

/// The connect wizard picks several repositories at once, keeps its list to a
/// fixed height, and leaves out what is connected already.
///
/// Nothing here asserts on translated copy: widget tests render raw i18n keys.
void main() {
  late FakeGitRepository git;

  final project = Project.fromJson(const {
    'id': 'p1',
    'key': 'HP',
    'name': 'hinata-platform',
    'git': {'provider': 'github', 'owner': 'acme', 'repo': 'deploy'},
  });
  final repos = [
    for (final name in [
      'deploy',
      'helm-charts',
      'hinata-app',
      'hinata-server',
      'hinata-portal',
      'windows_push',
      'lexical-editor',
      'alarm_kit',
      'system_hotkeys',
      'widgetkit_macos',
    ])
      GitRepo(name: name, lang: 'Dart', updated: '2h'),
  ];

  setUp(() {
    git = FakeGitRepository();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/url_launcher'),
          (call) async => true,
        );
    git.answer<GitOAuthStart>(
      #gitOAuthStart,
      const GitOAuthStart(
        available: true,
        state: 's1',
        authorizeUrl: 'https://github.com/login/oauth/authorize',
      ),
    );
    git.answer<GitOAuthSessionStatus>(
      #gitOAuthSession,
      const GitOAuthSessionStatus(status: 'AUTHORIZED'),
    );
    git.answer<List<GitOwner>>(#gitOwners, const [
      GitOwner(id: 'acme', name: 'acme', kind: 'org'),
    ]);
    git.answer<List<GitRepo>>(#gitRepos, repos);
    git.answer<Project>(#gitConnect, project);
    git.answer<Project>(#gitConnectToken, project);
  });

  Future<void> open(
    WidgetTester tester, {
    bool startToken = false,
    Size size = const Size(1280, 1000),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Above the app, as in the real tree: the wizard is its own route.
    await tester.pumpWidget(
      RepositoryProvider<GitRepository>.value(
        value: git,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showConnectRepoWizard(
                    context,
                    project: project,
                    startToken: startToken,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> reachRepoStep(WidgetTester tester) async {
    await open(tester);
    await tester.tap(find.text('GitHub'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('git.connect.authorizeInstall'));
    // One poll of the OAuth session, then owners and repos load.
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pumpAndSettle();
  }

  testWidgets('the repo list keeps a fixed height and scrolls inside', (
    tester,
  ) async {
    await reachRepoStep(tester);

    final list = find.byKey(const ValueKey('git.connect.repoList'));
    expect(list, findsOneWidget);
    expect(tester.getSize(list).height, lessThanOrEqualTo(6 * 53.0 + 2));
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: list, matching: find.byType(Scrollable)),
        )
        .position;
    expect(position.maxScrollExtent, greaterThan(0));
  });

  testWidgets('the search field has no box of its own; the pill shows focus', (
    tester,
  ) async {
    await reachRepoStep(tester);

    final pill = find.byKey(const ValueKey('git.connect.search'));
    final decorator = tester.widget<InputDecorator>(
      find.descendant(of: pill, matching: find.byType(InputDecorator)),
    );
    final d = decorator.decoration;
    expect(d.filled, isFalse);
    for (final border in [d.border, d.enabledBorder, d.focusedBorder]) {
      expect(border, InputBorder.none);
    }
    // The field is autofocused: the pill carries the focus ring.
    final box =
        tester.widget<AnimatedContainer>(pill).decoration! as BoxDecoration;
    expect((box.border! as Border).top.width, 1.5);
  });

  testWidgets('several repos are connected in one call, in list order', (
    tester,
  ) async {
    await reachRepoStep(tester);

    await tester.tap(find.byKey(const ValueKey('git.connect.repo.hinata-app')));
    await tester.tap(
      find.byKey(const ValueKey('git.connect.repo.helm-charts')),
    );
    // Connected already: the row does not take a pick.
    await tester.tap(find.byKey(const ValueKey('git.connect.repo.deploy')));
    await tester.pump();
    expect(find.text('git.connect.connectCount'), findsOneWidget);
    expect(find.text('git.connect.alreadyConnected'), findsOneWidget);

    await tester.tap(find.text('git.connect.connectCount'));
    await tester.pumpAndSettle();

    final connect = git.calls.singleWhere((c) => c.memberName == #gitConnect);
    expect(connect.namedArguments[#owner], 'acme');
    expect(connect.namedArguments[#repos], ['helm-charts', 'hinata-app']);
    expect(connect.namedArguments[#state], 's1');
  });

  testWidgets('the token step connects every URL typed, one per line', (
    tester,
  ) async {
    await open(tester, startToken: true);

    final fields = find.byType(TextField);
    await tester.enterText(
      fields.at(0),
      'https://gitlab.example.com/team/api\nhttps://gitlab.example.com/team/web\n',
    );
    await tester.enterText(fields.at(1), 'glpat-x');
    await tester.pump();
    await tester.tap(find.text('git.connect.connectCount'));
    await tester.pumpAndSettle();

    final call = git.calls.singleWhere((c) => c.memberName == #gitConnectToken);
    expect(call.namedArguments[#repoUrls], [
      'https://gitlab.example.com/team/api',
      'https://gitlab.example.com/team/web',
    ]);
    expect(call.namedArguments[#token], 'glpat-x');
  });

  testWidgets('on a phone the primary action gets its own row', (tester) async {
    await open(tester, size: const Size(390, 844));
    await tester.tap(find.text('GitHub'));
    await tester.pumpAndSettle();

    final primary = find.ancestor(
      of: find.text('git.connect.authorizeInstall'),
      matching: find.byType(FilledButton),
    );
    final primaryBox = tester.getRect(primary);
    final back = tester.getRect(find.byKey(const ValueKey('git.connect.back')));
    final cancel = tester.getRect(
      find.byKey(const ValueKey('git.connect.cancel')),
    );
    expect(primaryBox.left, greaterThanOrEqualTo(0));
    expect(primaryBox.right, lessThanOrEqualTo(390));
    // Full width of the footer, with back and cancel underneath.
    expect(primaryBox.width, greaterThan(300));
    expect(back.top, greaterThanOrEqualTo(primaryBox.bottom));
    expect(cancel.top, greaterThanOrEqualTo(primaryBox.bottom));
    expect(cancel.right, lessThanOrEqualTo(390));

    // The step rail names only the current step; the others keep a label
    // for screen readers.
    expect(find.text('git.connect.stepAuthorize'), findsOneWidget);
    expect(find.text('git.connect.stepProvider'), findsNothing);
    expect(
      find.bySemanticsLabel('1. git.connect.stepProvider'),
      findsOneWidget,
    );
  });

  testWidgets('on a wide window the actions share one row', (tester) async {
    await open(tester);
    await tester.tap(find.text('GitHub'));
    await tester.pumpAndSettle();

    final primary = tester.getRect(
      find.ancestor(
        of: find.text('git.connect.authorizeInstall'),
        matching: find.byType(FilledButton),
      ),
    );
    final cancel = tester.getRect(
      find.byKey(const ValueKey('git.connect.cancel')),
    );
    expect(cancel.center.dy, closeTo(primary.center.dy, 4));
    expect(cancel.right, lessThan(primary.left));
    expect(find.text('git.connect.stepProvider'), findsOneWidget);
    // Cancel keeps its whole label next to back and the primary action.
    final cancelLabel = tester.renderObject<RenderParagraph>(
      find.text('common.cancel'),
    );
    expect(cancelLabel.didExceedMaxLines, isFalse);
  });
}
