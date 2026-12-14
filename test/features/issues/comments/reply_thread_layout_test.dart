import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/lexical/hinata_document.dart';
import 'package:hinata/core/models/work_models.dart';
import 'package:hinata/core/theme/app_colors.dart';
import 'package:hinata/features/issues/comments/comment_thread.dart';

/// An open reply thread stacks its replies and then the "hide replies" control,
/// and nothing of a reply reaches into that control: neither its words nor its
/// own row of actions.
///
/// Widget tests render raw i18n keys, so the finders look for keys.
void main() {
  setUp(() => AppColors.brightness = Brightness.dark);

  const root = IssueComment(
    id: 'root',
    authorId: 'rebar',
    text: 'Test 123!',
    textDoc: _doc,
    replyCount: 1,
  );
  for (final width in [390.0, 820.0]) {
    testWidgets('the hide control sits below the last reply at $width wide', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: CommentThread(
                comments: [root],
                interactions: _interactions,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final hide = tester.getRect(find.text('comments.hideReplies'));
      final replyText = tester.getRect(find.byType(HinataDocument).last);
      final replyActions = tester.getRect(find.text('comments.reply').last);

      expect(replyText.bottom, lessThanOrEqualTo(replyActions.top));
      expect(replyActions.bottom, lessThanOrEqualTo(hide.top));
    });
  }
}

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
