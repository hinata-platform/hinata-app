import 'package:dio/dio.dart' show MultipartFile;
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/i18n/i18n.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/hue_colors.dart';
import '../../../core/theme/hue_labels.dart';
import '../../../core/util/keys.dart';
import '../../../core/widgets/entity_avatar_editor.dart';
import '../project_key.dart';
import 'settings_common.dart';
import '../../../core/widgets/folded_hint.dart';
import '../../../core/theme/app_type.dart';

/// General card: picture, name (required), key (required, uppercase),
/// description, accent.
class GeneralSection extends StatelessWidget {
  const GeneralSection({
    super.key,
    required this.nameController,
    required this.keyController,
    required this.descController,
    required this.nameError,
    required this.keyError,
    required this.selectedHue,
    required this.onHue,
    required this.avatarUrl,
    required this.onUploadAvatar,
    required this.onRemoveAvatar,
    required this.onAvatarChanged,
  });

  final TextEditingController nameController;
  final TextEditingController keyController;
  final TextEditingController descController;
  final bool nameError;
  final bool keyError;
  final int selectedHue;
  final ValueChanged<int> onHue;

  /// Server-owned project picture, or null while the key glyph stands in.
  final String? avatarUrl;

  /// Stores a newly picked picture and answers its fresh URL.
  final Future<String> Function(MultipartFile file) onUploadAvatar;

  /// Drops the current picture.
  final Future<void> Function() onRemoveAvatar;

  /// The picture's new URL, or null after a removal. Not part of the settings
  /// draft: the upload endpoints commit on their own, so there is nothing for
  /// the save bar to pick up.
  final ValueChanged<String?> onAvatarChanged;

  @override
  Widget build(BuildContext context) {
    return SettingsSection(
      title: context.t('projectSettings.general'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FieldLabel(text: context.t('projectSettings.avatar.label')),
          _AvatarRow(
            avatarUrl: avatarUrl,
            projectKey: keyController.text,
            hue: selectedHue,
            onUpload: onUploadAvatar,
            onRemove: onRemoveAvatar,
            onChanged: onAvatarChanged,
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final stacked = constraints.maxWidth < 480;
              final nameField = _NameField(
                controller: nameController,
                error: nameError,
              );
              final keyField = _KeyField(
                controller: keyController,
                nameController: nameController,
                error: keyError,
              );
              if (stacked) {
                return Column(
                  children: [nameField, const SizedBox(height: 16), keyField],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: nameField),
                  const SizedBox(width: 16),
                  // Room for its label, the required badge and the generate
                  // button on one line; at 160 the label was cut to "Pr…".
                  SizedBox(width: 220, child: keyField),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          FieldLabel(text: context.t('issues.description')),
          // The label above is plain text; this ties it to the field for
          // screen readers.
          Semantics(
            label: context.t('issues.description'),
            textField: true,
            child: TextField(
              controller: descController,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              textCapitalization: TextCapitalization.sentences,
              minLines: 2,
              maxLines: 5,
              decoration: settingsInput(
                context,
                hint: context.t('projectSettings.descHint'),
              ),
            ),
          ),
          const SizedBox(height: 16),
          FieldLabel(text: context.t('projectSettings.accentColor')),
          _Swatches(selectedHue: selectedHue, onHue: onHue),
        ],
      ),
    );
  }
}

/// The project picture next to the line explaining what happens to it.
///
/// The glyph behind it is the same mono-key square the project cards draw, so
/// removing the picture visibly returns the project to what it looked like
/// before — and the key/colour being edited above are reflected live.
class _AvatarRow extends StatelessWidget {
  const _AvatarRow({
    required this.avatarUrl,
    required this.projectKey,
    required this.hue,
    required this.onUpload,
    required this.onRemove,
    required this.onChanged,
  });

  final String? avatarUrl;
  final String projectKey;
  final int hue;
  final Future<String> Function(MultipartFile file) onUpload;
  final Future<void> Function() onRemove;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        EntityAvatarField(
          avatarUrl: avatarUrl,
          size: 64,
          radius: 18,
          strings: EntityAvatarStrings.project,
          fallback: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: hueSoft(hue),
              borderRadius: BorderRadius.circular(18),
            ),
            alignment: Alignment.center,
            child: Text(
              projectKey.isEmpty ? 'KEY' : projectKey,
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: TextStyle(
                fontFamily: AppTheme.fontMono,
                fontWeight: FontWeight.w700,
                fontSize: AppType.title,
                color: hueChipText(hue),
              ),
            ),
          ),
          onUpload: onUpload,
          onRemove: onRemove,
          onChanged: onChanged,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: FoldedHint(
            context.t('projectSettings.avatar.hint'),
            style: TextStyle(
              fontSize: AppType.caption,
              color: AppColors.inkSoft,
            ),
          ),
        ),
      ],
    );
  }
}

class _NameField extends StatelessWidget {
  const _NameField({required this.controller, required this.error});
  final TextEditingController controller;
  final bool error;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FieldLabel(text: context.t('projects.name'), required: true),
        Semantics(
          label: context.t('projects.name'),
          textField: true,
          child: TextField(
            controller: controller,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: settingsInput(
              context,
              hint: context.t('projects.name'),
              error: error,
            ),
          ),
        ),
        if (error) ...[
          const SizedBox(height: 6),
          Text(
            context.t('projectSettings.nameEmpty'),
            style: TextStyle(
              fontSize: AppType.caption,
              color: AppColors.dangerInk,
            ),
          ),
        ],
      ],
    );
  }
}

class _KeyField extends StatelessWidget {
  const _KeyField({
    required this.controller,
    required this.nameController,
    required this.error,
  });
  final TextEditingController controller;

  /// The name the key can be re-derived from — on request only. An existing
  /// project's key prefixes every one of its issue ids, and the server re-keys
  /// them all when it changes, so this never follows the name on its own the
  /// way the create dialog does.
  final TextEditingController nameController;
  final bool error;

  void _generate() {
    final suggestion = suggestKey(nameController.text);
    if (suggestion.isEmpty) return;
    controller.value = TextEditingValue(
      text: suggestion,
      selection: TextSelection.collapsed(offset: suggestion.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            // Flexible: the key field is narrow, and a long translation or a
            // large text size must not push the label past it.
            Flexible(
              child: FieldLabel(
                text: context.t('projects.key'),
                required: true,
              ),
            ),
            const Spacer(),
            // 24×24, the WCAG 2.5.8 floor: it shares the line with the field
            // label, and a 48-point target would push the field down.
            Tooltip(
              message: context.t('projectSettings.keyFromName'),
              child: Semantics(
                button: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: _generate,
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: Icon(
                      LucideIcons.wandSparkles,
                      size: 14,
                      color: AppColors.inkSoft,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        Semantics(
          label: context.t('projects.key'),
          textField: true,
          child: TextField(
            controller: controller,
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            maxLength: 10,
            style: const TextStyle(fontFamily: AppTheme.fontMono),
            inputFormatters: const [ProjectKeyFormatter()],
            decoration: settingsInput(
              context,
              hint: 'KEY',
              error: error,
            ).copyWith(counterText: ''),
          ),
        ),
        const SizedBox(height: 6),
        Text.rich(
          TextSpan(
            text: '${context.t('projectSettings.issuesReadLike')} ',
            style: TextStyle(
              fontSize: AppType.caption,
              color: AppColors.inkFaint,
            ),
            children: [
              TextSpan(
                text: '${controller.text.isEmpty ? 'KEY' : controller.text}-42',
                style: TextStyle(
                  fontFamily: AppTheme.fontMono,
                  color: AppColors.inkSoft,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Swatches extends StatelessWidget {
  const _Swatches({required this.selectedHue, required this.onHue});
  final int selectedHue;
  final ValueChanged<int> onHue;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        // 30×30 targets 8 points apart: above the 24-point floor of WCAG
        // 2.5.8. A 48-point ring would spread the row.
        for (final hue in kLabelHues)
          Semantics(
            button: true,
            selected: hue == selectedHue,
            label: hueLabel(context, hue),
            // The fill sits under its own transparent Material so the press
            // ripple shows on top of the colour rather than under it.
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: hueSwatch(hue),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: hue == selectedHue
                      ? AppColors.ink
                      : Colors.transparent,
                  width: 2,
                ),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: () => onHue(hue),
                  borderRadius: BorderRadius.circular(9),
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 4),
          child: Text(
            hueLabel(context, selectedHue),
            style: TextStyle(
              fontSize: AppType.caption,
              fontWeight: FontWeight.w600,
              color: AppColors.inkSoft,
            ),
          ),
        ),
      ],
    );
  }
}
