import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show
        GlassAccessibilityData,
        GlassBackdropGroup,
        GlassButton,
        GlassContainer,
        GlassMaterialize,
        GlassMenu,
        GlassMenuAlignment,
        GlassMenuItem,
        GlassQuality,
        LiquidGlassSettings,
        LiquidRoundedSuperellipse;
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/i18n/i18n.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/glass_chrome.dart' show glassMorphSpeed, ios27Glass;
import '../../../core/theme/app_theme.dart';
import 'package:lexical_editor_flutter/lexical_editor_flutter.dart'
    show TextFormat;

import '../../../core/lexical/hinata_editor.dart';
import '../../../core/lexical/hinata_editor_controller.dart';
import '../../../core/lexical/hinata_editing.dart';
import '../../../core/lexical/hinata_markdown_preview.dart'
    show markdownToDocument;
import '../../knowledge/markdown/mention_field.dart';
import '../../sprint/modals/glass_modal.dart' show showGlassErrorToast;
import '../../../core/widgets/glass_panel.dart';
import '../../search/search_tokens.dart';
import 'voice/voice_player.dart';
import 'voice/voice_recorder.dart';
import '../../../core/theme/app_type.dart';

part 'glass_comment_composer.widgets.dart';

/// The composer's glass: the iOS 27 material in its neutral tint, with a blur
/// of its own.
///
/// It floats over scrolling comments, so what is behind it has to dissolve far
/// enough that the text in front stays readable, and no further: the feed's
/// colours and movement still show through. The standard tier draws no frost,
/// so the blur does that work (see [ios27Glass]).
LiquidGlassSettings composerGlass(bool dark) =>
    dark ? _composerGlassDark : _composerGlassLight;

// Built once, so the renderer's `identical` short cut holds across frames.
final _composerGlassDark = ios27Glass(
  dark: true,
  glassColor: const Color(0x8C1C1C24),
).copyWith(blur: 14);
final _composerGlassLight = ios27Glass(
  dark: false,
  glassColor: const Color(0x99FFFFFF),
).copyWith(blur: 14);

/// The height of the bar at rest, and the size of every target in it.
const double _kBar = 48;

/// The visible circle inside a [_kBar] target in the capsule.
const double _kInset = 36;

const Duration _kMorph = Duration(milliseconds: 260);

/// Attachment sources offered by the composer's "+" menu.
enum ComposerAttach { camera, gallery, file }

/// The comment composer: one round glass button and one glass capsule.
///
/// The capsule holds whatever the moment needs:
///   * the field, with the microphone in it; the first character swaps the
///     microphone for the honey send button
///   * a recording in progress, to stop, send or discard
///   * the finished recording, to listen to before it goes out, and to send
///     again when it did not
///   * the rich editor, opened from the "+" menu. The composer is anchored to
///     the bottom, so the capsule grows upward and its tools stay put.
///
/// Who is being answered, and that a comment is being edited, is a line at the
/// top of the same capsule.
///
/// The field is a [MentionField], so `@`-mentions and smart links work in a
/// one-line remark. The rich editor is a [HinataEditor] without its own
/// toolbar; the tools here drive its document through editor commands. The
/// parent owns the [controller] and handles attachments and sending through the
/// callbacks.
class GlassCommentComposer extends StatefulWidget {
  const GlassCommentComposer({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onSubmitText,
    required this.onSendVoice,
    required this.onAttach,
    this.onVoiceActive,
    this.editing = false,
    this.onCancelEdit,
    this.replyingToName,
    this.replyingToPreview,
    this.onCancelReply,
    this.enabled = true,
    this.recorder = VoiceRecorder.new,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  /// Posts the draft. Carries the Lexical document when format mode wrote one,
  /// and null from the single-line field, which has none. True once it went
  /// out: the rich editor stays open with its document until then.
  final Future<bool> Function(String? doc) onSubmitText;

  /// Sends a voice message; true once it went out. A recording that did not is
  /// kept in the composer to send again, never thrown away with the upload.
  final Future<bool> Function(VoiceRecording recording) onSendVoice;
  final void Function(ComposerAttach kind) onAttach;

  /// Told when the composer starts or stops holding a voice message.
  final ValueChanged<bool>? onVoiceActive;

  /// True while an existing comment is being edited; submitting saves it.
  final bool editing;
  final VoidCallback? onCancelEdit;

  /// Who is being answered, shown above the field; the parent's submit attaches
  /// the reply.
  final String? replyingToName;
  final String? replyingToPreview;
  final VoidCallback? onCancelReply;

  final bool enabled;

  /// Makes the recorder for a voice message; the microphone by default.
  final VoiceRecorder Function() recorder;

  @override
  State<GlassCommentComposer> createState() => _GlassCommentComposerState();
}

/// What the capsule shows: the field, a recording in progress, a finished
/// recording to listen to and send, or the format editor.
enum _Mode { idle, recording, review, format }

class _GlassCommentComposerState extends State<GlassCommentComposer> {
  _Mode _mode = _Mode.idle;

  // Format mode: the drag-resizable field height.
  double _formatHeight = 200;

  /// The document behind format mode.
  ///
  /// Created on entry from whatever is in the single-line field, and read back
  /// out as markdown on the way out — the wire format for a comment is still a
  /// markdown string, and this is a change of editor, not of API.
  HinataEditorController? _doc;

  /// Reaches the editor so this composer's own button row can drive it.
  ///
  /// New each time the editor opens: the last one may still be fading out.
  GlobalKey<HinataEditorState> _docKey = GlobalKey();

  /// The format tools along the bottom, as commands on the document.
  List<(IconData, String, VoidCallback)> get _docTools {
    void format(TextFormat f) => _docKey.currentState?.format(f);
    void block(BlockKind kind) => _docKey.currentState?.block(kind);
    return [
      (LucideIcons.bold, context.t('md.bold'), () => format(TextFormat.bold)),
      (
        LucideIcons.italic,
        context.t('md.italic'),
        () => format(TextFormat.italic),
      ),
      (
        LucideIcons.strikethrough,
        context.t('md.strikethrough'),
        () => format(TextFormat.strikethrough),
      ),
      (
        LucideIcons.link,
        context.t('md.link'),
        () => _docKey.currentState?.editLink(),
      ),
      (
        LucideIcons.code,
        context.t('md.inlineCode'),
        () => format(TextFormat.code),
      ),
      (
        LucideIcons.list,
        context.t('md.bulletList'),
        () => block(BlockKind.bulletList),
      ),
      (
        LucideIcons.listOrdered,
        context.t('md.numberedList'),
        () => block(BlockKind.numberList),
      ),
    ];
  }

  VoiceRecorder? _recorder;
  Timer? _recTimer;
  bool _starting = false;

  /// Counts up when a recording is discarded, so one that was still being
  /// finished at that moment is not sent after all.
  int _discarded = 0;

  /// The running time. A notifier, so a tick redraws the digits and not the
  /// glass around them.
  final ValueNotifier<Duration> _elapsed = ValueNotifier(Duration.zero);

  /// The finished recording, until it is sent or discarded.
  VoiceRecording? _voice;
  VoicePlaybackController? _playback;

  /// Its upload failed; it stays here to be sent again (HIN-173).
  bool _voiceFailed = false;
  bool _sendingVoice = false;
  bool _sendingDoc = false;

  bool get _canSend => widget.controller.text.trim().isNotEmpty;

  // Last computed send-ability, so a keystroke only rebuilds this composer (which
  // hosts liquid-glass buttons) when the mic↔send affordance actually flips —
  // not on every character. Typing rebuilt the glass buttons per keystroke
  // before, a measurable source of input lag in the comment field.
  bool _sendable = false;

  @override
  void initState() {
    super.initState();
    _sendable = _canSend;
    widget.controller.addListener(_onTextChanged);
    // A composer that went away with a recording could not say so.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reportVoice();
    });
  }

  @override
  void didUpdateWidget(GlassCommentComposer old) {
    super.didUpdateWidget(old);
    // The field now holds the comment to edit. The editor still has the draft
    // of another one, and sending that would overwrite the comment.
    if (widget.editing && !old.editing && _mode == _Mode.format) _leaveFormat();
  }

  bool get _voiceMode => _mode == _Mode.recording || _mode == _Mode.review;

  void _reportVoice() => widget.onVoiceActive?.call(_voiceMode);

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    _recTimer?.cancel();
    // Cancelled first, which also deletes the audio it was writing.
    final recorder = _recorder;
    if (recorder != null) {
      unawaited(recorder.cancel().whenComplete(recorder.dispose));
    }
    _playback?.dispose();
    _elapsed.dispose();
    _doc?.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    // Rebuild only when the mic↔send swap actually changes (empty ↔ non-empty),
    // not on every keystroke.
    final sendable = _canSend;
    if (sendable == _sendable) return;
    _sendable = sendable;
    if (mounted) setState(() {});
  }

  // ── recording ──────────────────────────────────────────────────────────
  Future<void> _startRecording() async {
    if (_starting) return;
    _starting = true;
    final recorder = widget.recorder();
    bool ok;
    // The message matters as much as the failure: a denied microphone and a
    // desktop missing `parecord`/`ffmpeg` both stop the recording, and only one
    // of them is about permissions.
    String message = 'comments.micDenied';
    Map<String, Object>? variables;
    try {
      ok = await recorder.start();
    } on MissingRecorderTool catch (e) {
      ok = false;
      message = 'comments.recorderToolMissing';
      variables = {'tool': e.executable};
    } catch (_) {
      // Some platforms throw instead of returning false when the mic is
      // unavailable (e.g. no device / permission race) — treat as denied.
      ok = false;
    }
    _starting = false;
    if (!ok) {
      await recorder.dispose();
      if (mounted) {
        showGlassErrorToast(context, context.t(message, variables: variables));
      }
      return;
    }
    // The composer may have been disposed while the permission prompt / native
    // start was in flight (issue sheet closed, navigated away). dispose() ran
    // with _recorder still null, so committing here would leak an open mic
    // session + a forever-firing timer. Release it instead.
    if (!mounted) {
      await recorder.cancel();
      await recorder.dispose();
      return;
    }
    _recorder = recorder;
    _elapsed.value = Duration.zero;
    final clock = Stopwatch()..start();
    _recTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      _elapsed.value = clock.elapsed;
    });
    setState(() => _mode = _Mode.recording);
    _reportVoice();
  }

  Future<void> _cancelRecording() async {
    _discarded++;
    _recTimer?.cancel();
    final r = _recorder;
    _recorder = null;
    setState(() => _mode = _Mode.idle);
    _reportVoice();
    await r?.cancel();
    await r?.dispose();
  }

  /// Ends the recording and returns it, or says why there is none. Null without
  /// a word when it was discarded meanwhile.
  Future<VoiceRecording?> _finishRecording() async {
    _recTimer?.cancel();
    final r = _recorder;
    _recorder = null;
    if (r == null) return null;
    final discarded = _discarded;
    VoiceRecording? recording;
    try {
      recording = await r.stop();
    } catch (_) {
      // Native stop failure or an unreadable web blob: the toast below.
      recording = null;
    } finally {
      await r.dispose();
    }
    if (discarded != _discarded) return null;
    if (recording != null && recording.durationMs > 300) return recording;
    if (mounted) {
      setState(() => _mode = _Mode.idle);
      _reportVoice();
      showGlassErrorToast(context, context.t('comments.voiceFailed'));
    }
    return null;
  }

  /// Keeps [recording] in the capsule, to listen to, send or discard.
  void _review(VoiceRecording recording) {
    _playback?.dispose();
    _voice = recording;
    _playback = VoicePlaybackController(
      loader: () async => (bytes: recording.bytes, contentType: recording.mime),
      fallbackDuration: Duration(milliseconds: recording.durationMs),
    );
    _mode = _Mode.review;
  }

  Future<void> _stopRecording() async {
    final recording = await _finishRecording();
    if (recording == null || !mounted) return;
    setState(() {
      _voiceFailed = false;
      _review(recording);
    });
  }

  Future<void> _sendRecording() async {
    final recording = await _finishRecording();
    if (recording == null || !mounted) return;
    setState(() => _review(recording));
    await _deliver();
  }

  /// Sends the recording; one that did not go out stays to try again.
  Future<void> _deliver() async {
    final recording = _voice;
    if (recording == null || _sendingVoice) return;
    setState(() => _sendingVoice = true);
    final sent = await widget.onSendVoice(recording);
    if (!mounted) return;
    setState(() {
      _sendingVoice = false;
      _voiceFailed = !sent;
      if (sent) _dropVoice();
    });
    _reportVoice();
  }

  void _dropVoice() {
    _playback?.dispose();
    _playback = null;
    _voice = null;
    _voiceFailed = false;
    _mode = _Mode.idle;
  }

  void _discardVoice() {
    setState(_dropVoice);
    _reportVoice();
  }

  /// Plays or pauses the recording. The button turns into a retry when it
  /// cannot be played; a reason the user can do something about is spelled out.
  Future<void> _togglePlayback() async {
    final playback = _playback;
    if (playback == null) return;
    await playback.toggle();
    final reason = playback.failureKey;
    if (!mounted || playback != _playback || reason == null) return;
    showGlassErrorToast(context, context.t(reason));
  }

  void _submitText() {
    if (!_canSend) return;
    unawaited(widget.onSubmitText(null));
  }

  /// Opens the rich editor in the capsule, which grows upward for it.
  void _openFormat() {
    if (_mode != _Mode.idle) return;
    final draft = widget.controller.text;
    setState(() {
      _doc?.dispose();
      _doc = HinataEditorController(doc: markdownToDocument(draft));
      _docKey = GlobalKey();
      _mode = _Mode.format;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _docKey.currentState?.focus();
    });
  }

  /// Collapses the editor; the draft goes back into the plain field.
  void _closeFormat() {
    _syncDraft();
    setState(_leaveFormat);
  }

  /// Back to the plain field, whatever it holds.
  void _leaveFormat() {
    final doc = _doc;
    _mode = _Mode.idle;
    _doc = null;
    _sendingDoc = false;
    // The editor is still on screen while it fades out.
    Future<void>.delayed(_kMorph * 2, () => doc?.dispose());
  }

  /// Sends the document. The editor closes once it went out, so a failed
  /// comment keeps its formatting.
  Future<void> _submitDoc() async {
    final doc = _doc;
    if (doc == null || !doc.hasContent || _sendingDoc) return;
    _syncDraft();
    setState(() => _sendingDoc = true);
    // The document, not a rendering of it: callouts, smart links, images and
    // tables have no markdown to survive as.
    final sent = await widget.onSubmitText(doc.doc);
    if (!mounted || doc != _doc) return;
    setState(() {
      _sendingDoc = false;
      if (sent) _leaveFormat();
    });
  }

  /// Mirrors the rich draft's plain reading into the single-line field.
  void _syncDraft() {
    final doc = _doc;
    if (doc == null) return;
    widget.controller.text = doc.hasContent ? doc.plainText.trim() : '';
  }

  // ── build ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final dark = AppColors.brightness == Brightness.dark;
    final still = GlassAccessibilityData.of(context).reduceMotion;
    final voice = _voiceMode;
    // Nothing can be attached to an edit, and the editor takes the full width.
    final round = voice || (_mode == _Mode.idle && !widget.editing);
    return GlassBackdropGroup(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          _Collapsible(
            visible: round,
            duration: still ? Duration.zero : _kMorph,
            child: _roundButton(dark: dark, discard: voice),
          ),
          Expanded(
            child: GlassContainer(
              useOwnLayer: true,
              quality: GlassQuality.standard,
              settings: composerGlass(dark),
              clipBehavior: Clip.antiAlias,
              shape: const LiquidRoundedSuperellipse(borderRadius: _kBar / 2),
              child: Material(
                type: MaterialType.transparency,
                child: AnimatedSize(
                  // Never zero: it would finish inside its own layout and throw.
                  duration: still ? const Duration(milliseconds: 1) : _kMorph,
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.bottomCenter,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ?_header(),
                      AnimatedSwitcher(
                        duration: still ? Duration.zero : _kMorph,
                        switchInCurve: Curves.easeOut,
                        switchOutCurve: Curves.easeIn,
                        // Only the new content sizes the capsule; what leaves
                        // fades out over it, from the bottom edge. Both sit in
                        // the same wrapper, so leaving keeps its state.
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.bottomCenter,
                          children: [
                            for (final child in [...previous, ?current])
                              Positioned(
                                key: child.key,
                                left: child == current ? null : 0,
                                right: child == current ? null : 0,
                                bottom: child == current ? null : 0,
                                child: IgnorePointer(
                                  ignoring: child != current,
                                  child: child,
                                ),
                              ),
                          ],
                        ),
                        child: KeyedSubtree(
                          key: ValueKey(_mode),
                          child: switch (_mode) {
                            _Mode.idle => _fieldRow(),
                            _Mode.recording => _recordingRow(),
                            _Mode.review => _reviewRow(),
                            _Mode.format => _formatEditor(context),
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The round glass left of the capsule: "+" with its menu, or the bin while
  /// there is a recording.
  Widget _roundButton({required bool dark, required bool discard}) {
    final tokens = SearchTokens.of(dark ? Brightness.dark : Brightness.light);
    final live = widget.enabled && !_sendingVoice;
    // Large text gets a wider menu, and two lines a row where that is still
    // not enough.
    final text = MediaQuery.textScalerOf(context).scale(AppType.body);
    final scale = text / AppType.body;
    final wide = MediaQuery.sizeOf(context).width - 24;
    GlassMenuItem item(IconData icon, String label, VoidCallback onTap) =>
        GlassMenuItem(
          title: context.t(label),
          icon: Icon(icon),
          iconColor: tokens.ink,
          iconSize: 20,
          maxLines: scale > 1.3 ? 2 : 1,
          height: scale > 1.3 ? math.max(_kBar, text * 2.9) : 44,
          titleStyle: TextStyle(
            fontSize: AppType.body,
            fontWeight: FontWeight.w600,
            color: tokens.ink,
          ),
          onTap: onTap,
        );
    return GlassMenu(
      // The package's menu and not the app's route-based one: a route would
      // take the focus, close the keyboard and drop the bar from under it.
      menuAlignment: Directionality.of(context) == TextDirection.rtl
          ? GlassMenuAlignment.bottomRight
          : GlassMenuAlignment.bottomLeft,
      menuWidth: math.min(264 * math.max(1, scale), wide),
      menuBorderRadius: AppTheme.radiusPopover,
      itemBorderRadius: 12,
      autoAdjustToScreen: true,
      menuPadding: const EdgeInsets.all(12),
      settings: liquidGlassPanelSettings(glassFill: tokens.tint, dark: dark),
      quality: kPanelGlassQuality,
      selectionColor: tokens.rowHover,
      glowColor: tokens.glare.withValues(alpha: dark ? 0.12 : 0.3),
      morphSpeed: glassMorphSpeed(context),
      enableContinuousSwipe: !discard && live,
      menuSemanticLabel: context.t('comments.composer.attach'),
      items: [
        // image_picker knows whether this platform has a camera; on desktop
        // only once a cameraDelegate is installed.
        if (ImagePickerPlatform.instance.supportsImageSource(
          ImageSource.camera,
        ))
          item(
            LucideIcons.camera,
            'comments.actionCamera',
            () => widget.onAttach(ComposerAttach.camera),
          ),
        item(
          LucideIcons.image,
          'comments.actionGallery',
          () => widget.onAttach(ComposerAttach.gallery),
        ),
        item(
          LucideIcons.paperclip,
          'comments.actionFile',
          () => widget.onAttach(ComposerAttach.file),
        ),
        item(LucideIcons.baseline, 'comments.actionFormat', _openFormat),
      ],
      triggerBuilder: (context, toggle) => GlassButton(
        icon: _Swap(
          child: Icon(
            discard ? LucideIcons.trash2 : LucideIcons.plus,
            key: ValueKey(discard),
            size: 22,
            color: discard ? AppColors.dangerInk : AppColors.ink,
          ),
        ),
        label: context.t(
          discard
              ? 'comments.composer.discardRecording'
              : 'comments.composer.attach',
        ),
        enabled: live,
        onTap: !discard
            ? toggle
            : _mode == _Mode.recording
            ? _cancelRecording
            : _discardVoice,
        width: _kBar,
        height: _kBar,
        iconSize: 22,
        // Not LiquidOval: its clip never reaches the backdrop blur, which then
        // shows as a faint square (see GlassCircleButton).
        shape: const LiquidRoundedSuperellipse(borderRadius: _kBar / 2),
        useOwnLayer: true,
        quality: GlassQuality.standard,
        settings: composerGlass(dark),
        glowColor: AppColors.accent,
        stretch: 0.15,
      ),
    );
  }

  /// What the capsule says above its row: who is answered, that a comment is
  /// being edited, or that a recording did not go out.
  Widget? _header() {
    if (_mode == _Mode.review && _voiceFailed) {
      final d = Duration(milliseconds: _voice!.durationMs);
      return _CapsuleHeader(
        icon: LucideIcons.circleAlert,
        iconColor: AppColors.dangerInk,
        title: context.t(
          'comments.composer.voiceNotSent',
          variables: {'time': _clock(d)},
        ),
        live: true,
      );
    }
    if (widget.editing && !_voiceMode) {
      return _CapsuleHeader(
        icon: LucideIcons.pencil,
        title: context.t('comments.editingComment'),
        closeLabel: context.t('comments.composer.cancelEdit'),
        onClose: widget.onCancelEdit,
      );
    }
    final name = widget.replyingToName;
    if (name == null) return null;
    return _CapsuleHeader(
      icon: LucideIcons.reply,
      title: context.t('comments.replyingTo', variables: {'name': name}),
      subtitle: widget.replyingToPreview,
      closeLabel: context.t('common.cancel'),
      onClose: widget.onCancelReply,
    );
  }

  Widget _fieldRow() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _kBar),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(
                start: 12,
                top: 3,
                bottom: 3,
              ),
              child: Align(
                heightFactor: 1,
                alignment: AlignmentDirectional.centerStart,
                child: MentionField(
                  controller: widget.controller,
                  focusNode: widget.focusNode,
                  commentMode: true,
                  minLines: 1,
                  maxLines: 5,
                  hintText: context.t('comments.placeholder'),
                  onSubmit: _submitText,
                ),
              ),
            ),
          ),
        ),
        _Swap(
          child: _canSend
              ? _InsetButton(
                  key: const ValueKey('send'),
                  icon: widget.editing
                      ? LucideIcons.check
                      : LucideIcons.arrowUp,
                  label: context.t('comments.composer.send'),
                  accent: true,
                  onTap: widget.enabled ? _submitText : null,
                )
              : _InsetButton(
                  key: const ValueKey('mic'),
                  icon: LucideIcons.mic,
                  label: context.t('comments.composer.record'),
                  // An edit replaces text with text.
                  onTap: widget.enabled && !widget.editing
                      ? _startRecording
                      : null,
                ),
        ),
      ],
    );
  }

  Widget _recordingRow() {
    return SizedBox(
      height: _kBar,
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            const SizedBox(width: 16),
            const ExcludeSemantics(child: _PulsingDot()),
            const SizedBox(width: 10),
            ConstrainedBox(
              // What the dot, the gaps and the two buttons leave: very large
              // text on a small phone shrinks instead of running over them.
              constraints: BoxConstraints(
                maxWidth: math.max(0, box.maxWidth - 48 - 2 * _kBar),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: ValueListenableBuilder(
                  valueListenable: _elapsed,
                  builder: (context, elapsed, _) => Text(
                    _clock(elapsed),
                    semanticsLabel: context.t(
                      'comments.composer.recording',
                      variables: {'time': _clock(elapsed)},
                    ),
                    style: _timeStyle,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ExcludeSemantics(
                child: _LiveWave(
                  amplitude: _recorder?.liveAmplitude ?? const Stream.empty(),
                ),
              ),
            ),
            _InsetButton(
              icon: LucideIcons.square,
              glyph: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: AppColors.ink,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              filled: true,
              label: context.t('comments.composer.stopRecording'),
              onTap: _stopRecording,
            ),
            _InsetButton(
              icon: LucideIcons.arrowUp,
              label: context.t('comments.composer.sendVoice'),
              accent: true,
              onTap: _sendRecording,
            ),
          ],
        ),
      ),
    );
  }

  Widget _reviewRow() {
    final voice = _voice;
    final playback = _playback;
    if (voice == null || playback == null) return const SizedBox(height: _kBar);
    return SizedBox(
      height: _kBar,
      child: Row(
        children: [
          ListenableBuilder(
            listenable: playback,
            builder: (context, _) => _InsetButton(
              icon: playback.failed
                  ? LucideIcons.refreshCw
                  : playback.playing
                  ? LucideIcons.pause
                  : LucideIcons.play,
              iconSize: 18,
              label: context.t(
                playback.playing
                    ? 'comments.voice.pause'
                    : 'comments.voice.play',
              ),
              busy: playback.loading,
              onTap: _togglePlayback,
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: playback,
              builder: (context, _) => _VoiceScrubber(
                peaks: voice.peaks,
                progress: playback.progress,
                onSeek: playback.seekFraction,
              ),
            ),
          ),
          const SizedBox(width: 10),
          ListenableBuilder(
            listenable: playback,
            builder: (context, _) => Text(
              _clock(
                playback.position > Duration.zero
                    ? playback.position
                    : Duration(milliseconds: voice.durationMs),
              ),
              style: _timeStyle,
            ),
          ),
          const SizedBox(width: 4),
          _InsetButton(
            icon: _voiceFailed ? LucideIcons.refreshCw : LucideIcons.arrowUp,
            label: context.t(
              _voiceFailed
                  ? 'comments.composer.retryVoice'
                  : 'comments.composer.sendVoice',
            ),
            accent: true,
            busy: _sendingVoice,
            onTap: _deliver,
          ),
        ],
      ),
    );
  }

  /// The rich editor, in the same capsule: grip, text, tools. The tools stay
  /// at the bottom, so pulling the grip grows the text upward.
  Widget _formatEditor(BuildContext context) {
    final maxField =
        (MediaQuery.sizeOf(context).height * 0.34 -
                MediaQuery.viewInsetsOf(context).bottom)
            .clamp(140.0, 360.0);
    final fieldHeight = _formatHeight.clamp(140.0, maxField);
    final doc = _doc;
    if (doc == null) return const SizedBox(height: _kBar);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _DragHandle(
          onDrag: (dy) => setState(() {
            _formatHeight = (fieldHeight - dy).clamp(140.0, maxField);
          }),
        ),
        SizedBox(
          height: fieldHeight,
          child: HinataEditor(
            key: _docKey,
            controller: doc,
            autofocus: true,
            showToolbar: false,
            framed: false,
            placeholderKey: 'comments.placeholder',
            fontSize: AppType.body,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
          ),
        ),
        _FormatToolbar(
          tools: _docTools,
          doc: doc,
          sending: _sendingDoc,
          onClose: _closeFormat,
          onSend: _submitDoc,
        ),
      ],
    );
  }
}
