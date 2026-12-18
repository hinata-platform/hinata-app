/// The buttons a host hangs off the end of the editor's toolbar.
///
/// Inserting an image and inserting a mention are the two authoring actions
/// that cannot live inside [HinataEditor]: one needs the host's upload
/// repository, the other its `SmartLinkResolver`. Everything else about them —
/// how the button looks, where the node lands — is the same everywhere, so it
/// lives here rather than being re-implemented per surface.
library;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lexical_editor_flutter/lexical_editor_flutter.dart'
    show ImageAttributes, insertImageCommand;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../api/api_client.dart';
import '../blocs/media_upload_cubit.dart';
import '../i18n/i18n.dart';
import '../repositories/media_repository.dart';
import '../util/file_pick.dart';
import '../theme/app_colors.dart';
import '../../features/knowledge/markdown/smart_link_resolver.dart';
import '../../features/sprint/modals/glass_modal.dart';
import 'hinata_editor_controller.dart';

/// The two trailing buttons every rich-text host wants.
///
/// The mention button is dropped when there is no [SmartLinkScope] above this
/// widget: a picker with nothing to pick from is worse than no button.
List<Widget> hinataEditorTools(
  BuildContext context,
  HinataEditorController controller,
) => [
  HinataImageButton(controller: controller),
  if (context.dependOnInheritedWidgetOfExactType<SmartLinkScope>() != null)
    HinataMentionButton(controller: controller),
];

/// A button shaped like the editor toolbar's own.
class HinataToolButton extends StatelessWidget {
  const HinataToolButton({
    required this.icon,
    required this.tooltipKey,
    required this.onTap,
    super.key,
    this.busy = false,
  });

  final IconData icon;
  final String tooltipKey;
  final VoidCallback onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final label = context.t(tooltipKey);
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        enabled: !busy,
        label: label,
        child: InkWell(
          onTap: busy ? null : onTap,
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 34,
            height: 34,
            child: Center(
              child: busy
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.inkSoft,
                      ),
                    )
                  : Icon(icon, size: 16, color: AppColors.inkSoft),
            ),
          ),
        ),
      ),
    );
  }
}

/// Picks an image, uploads it, and drops it at the caret.
class HinataImageButton extends StatelessWidget {
  const HinataImageButton({required this.controller, super.key});

  final HinataEditorController controller;

  @override
  Widget build(BuildContext context) => BlocProvider<MediaUploadCubit>(
    // Created on the first tap, as the repository used to be read then: a host
    // without uploads still draws the toolbar.
    create: (context) => MediaUploadCubit(context.read<MediaRepository>()),
    child: _HinataImageButtonBody(controller: controller),
  );
}

class _HinataImageButtonBody extends StatefulWidget {
  const _HinataImageButtonBody({required this.controller});

  final HinataEditorController controller;

  @override
  State<_HinataImageButtonBody> createState() => _HinataImageButtonState();
}

class _HinataImageButtonState extends State<_HinataImageButtonBody> {
  bool _busy = false;

  Future<void> _pick() async {
    final uploads = context.read<MediaUploadCubit>();

    final List<ChosenFile> picked;
    try {
      picked = await pickFilesToUpload(
        context,
        kind: FilePickKind.image,
        // Bytes only where there is no path to upload from. Asking for them
        // everywhere used to be free with file_picker, which read them on the
        // platform side anyway; Linux now goes through file_selector, where
        // `withData` means an extra full read of a file this code then uploads
        // from its path regardless — twice the peak memory, and a read error on
        // a flaky share turned into "couldn't open the file dialog".
        withData: kIsWeb,
      );
    } on Object {
      // Silence here reads as a dead toolbar button.
      if (mounted) {
        showGlassErrorToast(context, context.t('errors.filePickFailed'));
      }
      return;
    }
    // An empty list means cancelled, which is not worth a word.
    if (picked.isEmpty) return;
    final file = picked.first;

    MultipartFile multipart;
    if (!kIsWeb && (file.path?.isNotEmpty ?? false)) {
      // dio infers the content type from the extension, the same as the
      // attachment path; the server re-validates that it is really an image.
      multipart = await MultipartFile.fromFile(file.path!, filename: file.name);
    } else if (file.bytes != null) {
      multipart = MultipartFile.fromBytes(file.bytes!, filename: file.name);
    } else {
      return;
    }

    setState(() => _busy = true);
    try {
      final upload = await uploads.upload(multipart);
      // The package's own insert: it puts the image where the caret is and
      // wraps it in a paragraph when that turns out to be the root, which is
      // the shape every other Lexical client writes.
      widget.controller.editor.dispatchCommand(
        insertImageCommand,
        ImageAttributes(
          src: upload.url,
          altText: file.name,
          // Stored in the document, so every later reader paints a blurred
          // stand-in in its first frame instead of an empty box.
          blurHash: upload.blurHash ?? '',
        ),
      );
    } on ApiFailure catch (failure) {
      if (mounted) showGlassErrorToast(context, context.t(failure.message));
    } on Object {
      if (mounted) showGlassErrorToast(context, context.t('errors.unexpected'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => HinataToolButton(
    icon: LucideIcons.image,
    tooltipKey: 'md.image',
    busy: _busy,
    onTap: _pick,
  );
}

/// Starts a mention at the caret.
///
/// Types `@` where the writer is and hands the field focus, so the field's own
/// `@` menu opens in place and narrows as they type. A dialog in the middle of
/// the screen pulled their eyes away from the sentence the mention belongs in,
/// and offered nothing the menu at the caret does not.
class HinataMentionButton extends StatelessWidget {
  const HinataMentionButton({required this.controller, super.key});

  final HinataEditorController controller;

  @override
  Widget build(BuildContext context) => HinataToolButton(
    icon: LucideIcons.atSign,
    tooltipKey: 'md.mention',
    onTap: controller.startMention,
  );
}
