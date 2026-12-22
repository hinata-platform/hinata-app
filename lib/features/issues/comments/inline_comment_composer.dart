import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:lexical_editor_flutter/lexical_editor_flutter.dart'
    show CommandPriority, keyDownCommand;
import 'package:lexical_markdown/lexical_markdown.dart' show $convertToMarkdown;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/i18n/i18n.dart';
import '../../../core/lexical/hinata_editor.dart';
import '../../../core/lexical/hinata_editor_card.dart';
import '../../../core/lexical/hinata_editor_controller.dart';
import '../../../core/lexical/hinata_editor_tools.dart';
import '../../../core/lexical/hinata_markdown_preview.dart'
    show hinataMarkdownTransformers, markdownToDocument;
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_type.dart';
import '../../../core/widgets/hive_widgets.dart';

/// What the inline composer hands its host on save.
///
/// [doc] is the Lexical document, the form a new comment is posted in;
/// [markdown] is the same text as markdown, the form an edit is saved in;
/// [plain] is its plain reading, which the host mirrors for mention hints.
typedef InlineCommentSubmit =
    Future<bool> Function({
      required String doc,
      required String markdown,
      required String plain,
    });

/// The comment composer of the wide issue view (HP-79).
///
/// On a phone the composer docks at the bottom like a chat. From tablet width
/// up the conversation reads like a document, so the composer sits where a
/// reader starts: right under the activity switcher, above the comments.
///
/// It rests as one quiet line, so every comment below stays readable. A click,
/// a tap or the M key opens it into the same rich editor the description uses,
/// with its toolbar, and Save and Cancel underneath. Replies and edits open it
/// too, with a banner that says what it is doing.
class InlineCommentComposer extends StatefulWidget {
  const InlineCommentComposer({
    required this.meName,
    required this.onSubmit,
    super.key,
    this.meAvatar,
    this.onAttachFile,
    this.replyingToName,
    this.replyingToPreview,
    this.onCancelReply,
    this.replySeed,
    this.editingText,
    this.onCancelEdit,
    this.notice,
    this.enabled = true,
  });

  final String meName;
  final String? meAvatar;
  final InlineCommentSubmit onSubmit;

  /// Uploads a file as an issue attachment, from the toolbar's paperclip.
  final VoidCallback? onAttachFile;

  /// Set while answering a comment: the banner names its author.
  final String? replyingToName;
  final String? replyingToPreview;
  final VoidCallback? onCancelReply;

  /// What a reply starts with, such as the @mention of the person a reply to
  /// a reply answers. Without it a reply picks up the put-aside draft.
  final String? replySeed;

  /// Set while editing one of the reader's own comments: its markdown.
  final String? editingText;
  final VoidCallback? onCancelEdit;

  /// Shown above the editor, such as the house-rules refusal of a post.
  final Widget? notice;

  final bool enabled;

  @override
  State<InlineCommentComposer> createState() => InlineCommentComposerState();
}

/// What the open editor is for: a new comment, a reply, or an edit.
enum _Session { compose, reply, edit }

class InlineCommentComposerState extends State<InlineCommentComposer> {
  HinataEditorController? _doc;

  /// A new key per editor, so a swapped-in editor (an edit or a reply started
  /// while the composer is open) gets a fresh field: its own undo stack and
  /// its own @ typeahead, nothing bound to the editor it replaces.
  GlobalKey<HinataEditorState> _editorKey = GlobalKey<HinataEditorState>();
  bool _saving = false;

  /// A draft that was put aside with Cancel, kept so nothing written is lost.
  String? _draft;

  /// What the open editor is for.
  _Session _session = _Session.compose;

  /// Whether the open editor carries the draft, so closing it decides what the
  /// draft becomes. An edit never does; a reply does unless it was seeded.
  bool _holdsDraft = false;

  /// What the open editor started with, so a seeded reply left untouched is
  /// not kept as a draft.
  String? _seed;

  bool get isOpen => _doc != null;

  @override
  void didUpdateWidget(InlineCommentComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget;
    // A reply or an edit started elsewhere (a comment's menu) opens the
    // composer; an edit brings its text along, a reply to a reply its
    // @mention.
    final startedEdit =
        widget.editingText != null && widget.editingText != old.editingText;
    final startedReply =
        widget.replyingToName != null &&
        (widget.replyingToName != old.replyingToName ||
            widget.replySeed != old.replySeed);
    if (startedEdit) {
      _start(_Session.edit, seed: widget.editingText);
    } else if (startedReply) {
      _start(_Session.reply, seed: widget.replySeed);
    }
  }

  @override
  void dispose() {
    _doc?.dispose();
    super.dispose();
  }

  /// Opens the editor for a new comment and puts the caret in it. [markdown]
  /// seeds it; otherwise a draft put aside earlier comes back.
  void open({String? markdown}) => _start(_Session.compose, seed: markdown);

  void _start(_Session session, {String? seed}) {
    if (!widget.enabled) return;
    setState(() {
      final current = _doc;
      // Already open: a plain open (a tap, the M key, the host bringing the
      // composer into view after a reply started) keeps what is there.
      if (current != null &&
          seed == null &&
          (session == _session || session == _Session.compose)) {
        return;
      }
      // Whatever is open goes aside first: starting an edit or a reply must
      // not take the text someone was writing with it.
      if (current != null) {
        _putAside(current);
        current.dispose();
      }
      _session = session;
      _holdsDraft =
          session == _Session.compose ||
          (session == _Session.reply && seed == null);
      _seed = seed;
      _doc = _newDoc(seed ?? (_holdsDraft ? _draft : null));
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _editorKey.currentState?.focus();
    });
  }

  /// Keeps what [doc] holds as the draft. An edit's text belongs to its
  /// comment and is never kept; a seeded reply is kept only once something
  /// was written into it, and only when no draft is waiting already.
  void _putAside(HinataEditorController doc) {
    if (_session == _Session.edit) return;
    if (_holdsDraft) {
      _draft = doc.hasContent ? _markdownOf(doc) : null;
      return;
    }
    if (_draft != null || !doc.hasContent) return;
    final text = _markdownOf(doc);
    if (text.trim() != (_seed ?? '').trim()) _draft = text;
  }

  /// A fresh editor whose ⌘↩ / Ctrl+↩ saves. The editor claims every Enter
  /// itself, modifiers or not, before a shortcut further up the tree is asked,
  /// so the save has to be one of its own key commands. The registration goes
  /// with the controller when it is disposed.
  HinataEditorController _newDoc(String? seed) {
    _editorKey = GlobalKey<HinataEditorState>();
    final doc = HinataEditorController(
      doc: seed == null ? null : markdownToDocument(seed),
    );
    doc.editor.registerCommand<KeyEvent>(keyDownCommand, (event) {
      final enter =
          event.logicalKey == LogicalKeyboardKey.enter ||
          event.logicalKey == LogicalKeyboardKey.numpadEnter;
      if (!enter) return false;
      final keys = HardwareKeyboard.instance;
      if (!keys.isMetaPressed && !keys.isControlPressed) return false;
      unawaited(_save());
      return true;
    }, CommandPriority.high);
    return doc;
  }

  String _markdownOf(HinataEditorController doc) => doc.editor.editorState.read(
    () => $convertToMarkdown(transformers: hinataMarkdownTransformers),
  );

  /// Closes the editor. What was written stays as a draft, unless it was
  /// just saved: closing must never throw away text.
  void _close({required bool keepDraft}) {
    final doc = _doc;
    setState(() {
      if (doc != null) {
        if (keepDraft) {
          _putAside(doc);
        } else if (_holdsDraft) {
          // Saved: the draft went out with it.
          _draft = null;
        }
      }
      _doc = null;
    });
    doc?.dispose();
  }

  void _cancel() {
    if (widget.editingText != null) widget.onCancelEdit?.call();
    if (widget.replyingToName != null) widget.onCancelReply?.call();
    _close(keepDraft: true);
  }

  Future<void> _save() async {
    final doc = _doc;
    if (doc == null || !doc.hasContent || _saving) return;
    setState(() => _saving = true);
    final ok = await widget.onSubmit(
      doc: doc.doc,
      markdown: _markdownOf(doc),
      plain: doc.plainText.trim(),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) _close(keepDraft: false);
  }

  bool get _apple =>
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Widget build(BuildContext context) {
    final avatar = Padding(
      padding: const EdgeInsets.only(top: 6),
      child: HiveAvatar(
        name: widget.meName,
        imageUrl: widget.meAvatar,
        size: 32,
      ),
    );
    // One semantics node for the whole composer. Without it the composer's
    // nodes sat loose among the issue page's, sorted with them by position,
    // and the reveal scroll after Reply or Edit reordered them. On the web the
    // engine then moved the editor's element in the page, the browser dropped
    // focus from the field the keys go to, and the writer typed into nothing.
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(child: avatar),
          const SizedBox(width: 12),
          Expanded(
            child: AnimatedSize(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: isOpen ? _openComposer(context) : _resting(context),
            ),
          ),
        ],
      ),
    );
  }

  /// The quiet line: a field that reads as one, and the shortcut under it.
  Widget _resting(BuildContext context) {
    final draft = _draft;
    final label = draft == null
        ? context.t('comments.addPlaceholder')
        : draft.replaceAll(RegExp(r'\s+'), ' ').trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // A button, not a text field: it opens the editor, it takes no text.
        // Marked as a text field, the web gave it an input of its own, and
        // keys typed there after tabbing to it went nowhere.
        Semantics(
          button: true,
          label: context.t('comments.addPlaceholder'),
          value: draft,
          child: MouseRegion(
            cursor: SystemMouseCursors.text,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.enabled ? open : null,
              child: HinataEditorCard(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 13,
                    ),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppType.body,
                        color: draft == null
                            ? AppColors.inkFaint
                            : AppColors.inkSoft,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        _ShortcutTip(
          text: context.t(
            'comments.shortcutTip',
            variables: {'key': _ShortcutTip.mark},
          ),
        ),
      ],
    );
  }

  Widget _openComposer(BuildContext context) {
    final doc = _doc!;
    final editing = widget.editingText != null;
    final replyTo = widget.replyingToName;
    final saveKeys = _apple ? '⌘↩' : 'Ctrl+↩';
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): _save,
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.escape): _cancel,
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.notice case final notice?) ...[
            notice,
            const SizedBox(height: 8),
          ],
          if (editing || replyTo != null) ...[
            _ContextBanner(
              icon: editing ? LucideIcons.pencil : LucideIcons.reply,
              title: editing
                  ? context.t('comments.editingComment')
                  : context.t(
                      'comments.replyingTo',
                      variables: {'name': replyTo!},
                    ),
              preview: editing ? null : widget.replyingToPreview,
              onClose: _cancel,
            ),
            const SizedBox(height: 8),
          ],
          HinataEditor(
            key: _editorKey,
            controller: doc,
            fontSize: AppType.body,
            minHeight: 120,
            autofocus: true,
            placeholderKey: 'comments.editorPlaceholder',
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _actions(context, doc, saveKeys)),
              const SizedBox(width: 8),
              // Image, mention and file sit here rather than at the end of the
              // toolbar: in the comment column the toolbar overflows, and a
              // mouse cannot scroll it sideways to reach them.
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ...hinataEditorTools(context, doc),
                  if (widget.onAttachFile case final attach?)
                    HinataToolButton(
                      icon: LucideIcons.paperclip,
                      tooltipKey: 'comments.actionFile',
                      onTap: attach,
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Save, cancel and the keyboard hint, wrapping when the column is narrow.
  Widget _actions(
    BuildContext context,
    HinataEditorController doc,
    String saveKeys,
  ) => Wrap(
    spacing: 8,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      ListenableBuilder(
        listenable: doc,
        builder: (context, _) => FilledButton(
          onPressed: doc.hasContent && !_saving ? _save : null,
          child: Text(context.t('common.save')),
        ),
      ),
      TextButton(
        onPressed: _saving ? null : _cancel,
        child: Text(
          context.t('common.cancel'),
          style: TextStyle(color: AppColors.inkSoft),
        ),
      ),
      Padding(
        padding: const EdgeInsetsDirectional.only(start: 6),
        child: Text(
          context.t('comments.saveHint', variables: {'save': saveKeys}),
          style: TextStyle(
            fontSize: AppType.caption,
            color: AppColors.inkFaint,
          ),
        ),
      ),
    ],
  );
}

/// "Tip: press M to comment", with the key drawn as a key cap.
class _ShortcutTip extends StatelessWidget {
  const _ShortcutTip({required this.text});

  /// Stands in for the key in the translated tip, where the key cap goes.
  static const String mark = '\u0001';

  final String text;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: AppType.caption,
      color: AppColors.inkFaint,
    );
    final parts = text.split(mark);
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(text: parts.first),
          if (parts.length > 1) ...[
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 3),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: AppColors.hairline2),
                  color: AppColors.surfaceMuted,
                ),
                child: Text(
                  'M',
                  style: style.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.inkSoft,
                  ),
                ),
              ),
            ),
            TextSpan(text: parts.sublist(1).join()),
          ],
        ],
      ),
    );
  }
}

/// What an open composer is doing besides a new comment: answering someone,
/// or changing a comment already posted.
class _ContextBanner extends StatelessWidget {
  const _ContextBanner({
    required this.icon,
    required this.title,
    required this.onClose,
    this.preview,
  });

  final IconData icon;
  final String title;
  final String? preview;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 4, 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: AppColors.accent.withValues(alpha: .12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: AppColors.accentText),
          const SizedBox(width: 8),
          Text(
            title,
            style: TextStyle(
              fontSize: AppType.label,
              fontWeight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
          if (preview case final p?) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                p,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppType.label,
                  color: AppColors.inkSoft,
                ),
              ),
            ),
          ] else
            const Spacer(),
          IconButton(
            tooltip: context.t('common.cancel'),
            icon: const Icon(LucideIcons.x, size: 16),
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}
