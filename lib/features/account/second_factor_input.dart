import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/i18n/i18n.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_type.dart';
import '../sprint/modals/glass_modal.dart' show GlassField;
import 'twofa_modals.dart' show OtpInput;

/// The second factor where the server takes either kind of code: the six
/// digits from the authenticator, or one of the recovery codes
/// (`ABCDE-FGHIJ`) for someone who no longer has the authenticator.
///
/// Opens on the six digits; a quiet button below switches to a single field
/// for a recovery code and back. Used for every second-factor entry (sign-in,
/// password reset, address change, linking, turning 2FA off, new recovery
/// codes). Setting up the authenticator keeps the bare [OtpInput]: no
/// recovery code exists yet there.
class SecondFactorInput extends StatefulWidget {
  const SecondFactorInput({
    super.key,
    required this.onChanged,
    this.onSubmitted,
    this.autofocus = true,
    this.attempt = 0,
  });

  /// The code to send once it is complete, and an empty string while it is
  /// not: six digits, or a recovery code as typed (trimmed) once it holds
  /// ten characters besides dashes and spaces. Called again on every switch.
  final ValueChanged<String> onChanged;

  /// Enter in the recovery code field.
  final VoidCallback? onSubmitted;

  /// Takes the focus when it appears and on every switch, also from another
  /// field that still holds it, so the keyboard goes where the code is typed.
  final bool autofocus;

  /// Bumped by the caller after a wrong code, together with clearing the code
  /// it holds: what was typed is cleared and the entry takes the focus again,
  /// in the kind of code chosen before.
  final int attempt;

  /// Whether [value] is a recovery code long enough to send. The server takes
  /// it with or without the dash, in any case.
  static bool isCompleteRecoveryCode(String value) =>
      value.replaceAll(RegExp(r'[\s-]'), '').length >= 10;

  @override
  State<SecondFactorInput> createState() => _SecondFactorInputState();
}

class _SecondFactorInputState extends State<SecondFactorInput> {
  /// Parent of the six digit fields, to reach the first one: [OtpInput] keeps
  /// its focus nodes to itself.
  final _digitsFocus = FocusNode(skipTraversal: true, canRequestFocus: false);
  final _recoveryFocus = FocusNode();
  final _recovery = TextEditingController();
  bool _useRecovery = false;

  /// Gives the six digits a fresh, empty state after a wrong code.
  int _digitsGeneration = 0;

  @override
  void initState() {
    super.initState();
    if (widget.autofocus) _focusLater();
  }

  @override
  void didUpdateWidget(SecondFactorInput old) {
    super.didUpdateWidget(old);
    if (old.attempt != widget.attempt) {
      _recovery.clear();
      _digitsGeneration++;
      _focusLater();
    }
  }

  @override
  void dispose() {
    _digitsFocus.dispose();
    _recoveryFocus.dispose();
    _recovery.dispose();
    super.dispose();
  }

  void _focusLater() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_useRecovery) {
        _recoveryFocus.requestFocus();
      } else {
        _digitsFocus.traversalDescendants.firstOrNull?.requestFocus();
      }
    });
  }

  void _switch() {
    setState(() {
      _useRecovery = !_useRecovery;
      // The six digits start empty when they come back; the recovery code
      // stays as typed.
      if (!_useRecovery) _digitsGeneration++;
    });
    widget.onChanged(_useRecovery ? _recoveryValue() : '');
    _focusLater();
  }

  String _recoveryValue() {
    final value = _recovery.text.trim();
    return SecondFactorInput.isCompleteRecoveryCode(value) ? value : '';
  }

  void _onDigits(String value) =>
      widget.onChanged(value.length == 6 ? value : '');

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_useRecovery)
          GlassField(
            label: context.t('twofa.recoveryCodeLabel'),
            child: _recoveryField(context),
          )
        else
          Focus(
            focusNode: _digitsFocus,
            child: OtpInput(
              key: ValueKey(_digitsGeneration),
              autofocus: false,
              onChanged: _onDigits,
            ),
          ),
        const SizedBox(height: 6),
        Center(
          child: TextButton(
            key: const ValueKey('second-factor-switch'),
            style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
            onPressed: _switch,
            child: Text(
              context.t(
                _useRecovery
                    ? 'twofa.useAuthenticatorCode'
                    : 'twofa.useRecoveryCode',
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
    );
  }

  Widget _recoveryField(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppTheme.radiusControl),
      borderSide: BorderSide(color: AppColors.hairline),
    );
    return TextField(
      key: const ValueKey('recovery-code-field'),
      controller: _recovery,
      focusNode: _recoveryFocus,
      textAlign: TextAlign.center,
      textCapitalization: TextCapitalization.characters,
      autocorrect: false,
      enableSuggestions: false,
      smartDashesType: SmartDashesType.disabled,
      smartQuotesType: SmartQuotesType.disabled,
      keyboardType: TextInputType.text,
      textInputAction: TextInputAction.done,
      autofillHints: const [AutofillHints.oneTimeCode],
      // One code, shaped as it is printed: a pasted list of all ten keeps
      // only its first line.
      inputFormatters: const [RecoveryCodeFormatter()],
      style: const TextStyle(
        fontFamily: AppTheme.fontMono,
        fontSize: AppType.title,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.5,
      ),
      decoration: InputDecoration(
        hintText: context.t('twofa.recoveryCodeHint'),
        // One line of the ten is enough; the list as a whole is not a code.
        helperText: context.t('twofa.recoveryCodeHelp'),
        helperMaxLines: 4,
        helperStyle: TextStyle(
          fontSize: AppType.caption,
          height: 1.4,
          color: AppColors.inkSoft,
        ),
        // Lighter than a typed code, so the empty field does not read as
        // filled in.
        hintStyle: TextStyle(
          fontFamily: AppTheme.fontMono,
          fontSize: AppType.title,
          fontWeight: FontWeight.w400,
          letterSpacing: 1.5,
          color: AppColors.inkFaint,
        ),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 14,
        ),
        filled: true,
        fillColor: AppColors.surface.withValues(alpha: 0.7),
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: BorderSide(color: AppColors.accent, width: 1.6),
        ),
      ),
      onChanged: (_) => widget.onChanged(_recoveryValue()),
      onSubmitted: (_) => widget.onSubmitted?.call(),
    );
  }
}

/// Shapes a recovery code as it is printed, `ABCDE-FGHIJ`: capitals and
/// digits only, the dash after the fifth, and no more than one code.
///
/// Pasting the whole list of ten keeps the first code: a single-line field
/// joins the lines before this formatter sees them, and the first ten
/// letters and digits are exactly the first line.
class RecoveryCodeFormatter extends TextInputFormatter {
  const RecoveryCodeFormatter();

  static const _length = 10;
  static final _other = RegExp('[^A-Z0-9]');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    String clean(String text) => text.toUpperCase().replaceAll(_other, '');
    final raw = clean(newValue.text);
    final kept = raw.length > _length ? raw.substring(0, _length) : raw;
    final text = kept.length > 5
        ? '${kept.substring(0, 5)}-${kept.substring(5)}'
        : kept;
    // Keep the caret after the same letter it followed, counting past the
    // dash this formatter puts in.
    final caret = newValue.selection.isValid
        ? newValue.selection.extentOffset.clamp(0, newValue.text.length)
        : newValue.text.length;
    final before = clean(newValue.text.substring(0, caret)).length;
    final at = before > _length ? _length : before;
    final offset = at > 5 ? at + 1 : at;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}
