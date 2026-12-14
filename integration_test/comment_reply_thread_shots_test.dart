/// An open reply thread on a device, photographed for a visual check: the
/// "hide replies" control sat inside the last reply's row of actions in a
/// release build, because the row was measured up front and the comment's
/// document reports no intrinsic height.
///
/// Renders the thread alone with the app's theme and German text, no server.
/// Each picture is the app's own frame, sent as PNG to a receiver on
/// 127.0.0.1:5602 (`PUT /name.png`) that saves it; without one the assertions
/// still decide the test.
///
/// ```sh
/// flutter test integration_test/comment_reply_thread_shots_test.dart \
///   -d DEVICE --dart-define=SHOT_PREFIX=ios-dark
/// ```
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/i18n/i18n.dart';
import 'package:hinata/core/lexical/hinata_document.dart';
import 'package:hinata/core/models/work_models.dart';
import 'package:hinata/core/theme/app_colors.dart';
import 'package:hinata/core/theme/app_theme.dart';
import 'package:hinata/features/issues/comments/comment_thread.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

const _prefix = String.fromEnvironment('SHOT_PREFIX', defaultValue: 'shot');

Future<void> _shot(WidgetTester tester, String name) async {
  try {
    final view = tester.binding.renderViews.first;
    final layer = view.debugLayer! as OffsetLayer;
    final image = await layer.toImage(
      Offset.zero & (view.size * view.flutterView.devicePixelRatio),
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final client = HttpClient();
    try {
      final request = await client.putUrl(
        Uri.parse('http://127.0.0.1:5602/${_prefix}_$name.png'),
      );
      final data = bytes!.buffer.asUint8List();
      request.contentLength = data.length;
      request.add(data);
      await (await request.close()).drain<void>();
    } finally {
      client.close();
    }
  } catch (e) {
    debugPrint('SHOT $name skipped: $e');
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final (dark, rtl) in [(true, false), (false, false), (true, true)]) {
    final mode = '${dark ? 'dark' : 'light'}${rtl ? '_rtl' : ''}';
    testWidgets('the hide control sits below the last reply ($mode)', (
      tester,
    ) async {
      AppColors.brightness = dark ? Brightness.dark : Brightness.light;
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? AppTheme.dark() : AppTheme.light(),
          locale: const Locale('de'),
          supportedLocales: I18n.supportedLocales,
          localizationsDelegates: I18n.delegates(),
          builder: (context, child) => Directionality(
            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
            child: child!,
          ),
          home: const Scaffold(
            body: SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(24, 80, 24, 24),
                child: CommentThread(
                  comments: [_root],
                  interactions: _interactions,
                ),
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      final hide = find.text('Antworten verbergen');
      expect(hide, findsOneWidget);
      final replyText = tester.getRect(find.byType(HinataDocument).last);
      final replyActions = tester.getRect(find.text('Antworten').last);
      expect(replyText.bottom, lessThanOrEqualTo(replyActions.top));
      expect(replyActions.bottom, lessThanOrEqualTo(tester.getRect(hide).top));

      await _shot(tester, 'reply_thread_$mode');
    });
  }
}

const _root = IssueComment(
  id: 'root',
  authorId: 'rebar',
  text: 'Test 123!',
  textDoc: _doc,
  replyCount: 1,
);

const _doc =
    '{"root":{"children":[{"children":[{"detail":0,"format":0,"mode":"normal",'
    '"style":"","text":"Test 123!","type":"text","version":1}],'
    '"direction":"ltr","format":"","indent":0,"type":"paragraph","version":1}],'
    '"direction":"ltr","format":"","indent":0,"type":"root","version":1}}';

const _replyDoc =
    '{"root":{"children":[{"children":[{"detail":0,"format":0,"mode":"normal",'
    '"style":"","text":"test 234","type":"text","version":1}],'
    '"direction":"ltr","format":"","indent":0,"type":"paragraph","version":1}],'
    '"direction":"ltr","format":"","indent":0,"type":"root","version":1}}';

const _interactions = CommentInteractions(
  meId: 'rebar',
  nameFor: _name,
  avatarFor: _none,
  pronounsFor: _none,
  loadVoice: _voice,
  canManage: _mine,
  onEdit: _ignore,
  onDelete: _ignore,
  onReply: _ignore,
  onReact: _react,
  onCopy: _ignore,
  onCopyLink: _ignore,
  onTogglePin: _ignore,
  onEnterSelection: _ignore,
  onJumpToComment: _jump,
  threadOf: _thread,
  onToggleReplies: _ignore,
  onLoadMoreReplies: _ignore,
);

String _name(String _) => 'Rebar Ahmad';
String? _none(String _) => null;
bool _mine(IssueComment _) => true;
void _ignore(IssueComment _) {}
void _react(IssueComment _, String _) {}
void _jump(String _) {}
ReplyThread _thread(String id) => id == 'root'
    ? const ReplyThread(
        expanded: true,
        total: 1,
        replies: [
          IssueComment(
            id: 'reply',
            authorId: 'rebar',
            text: 'test 234',
            textDoc: _replyDoc,
            replyToId: 'root',
          ),
        ],
      )
    : const ReplyThread();
Future<Never> Function() _voice(IssueComment _) =>
    () => throw UnimplementedError();
