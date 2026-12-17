import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/i18n/i18n.dart';
import '../../core/models/social_models.dart';
import '../sprint/modals/glass_modal.dart'
    show GlassField, glassInputDecoration;
import 'twofa_modals.dart' show OtpInput;

/// What confirms a step with what the account already has: its password, or
/// for an account without one a code from the authenticator. Shared by
/// linking Apple or Google (HP-25) and changing the address (HP-69).
///
/// Takes the focus when it appears, also when another field still holds it,
/// so the keyboard goes where the next answer is typed.
class ConfirmationField extends StatefulWidget {
  const ConfirmationField({
    super.key,
    required this.method,
    required this.password,
    required this.onChanged,
    required this.onCode,
    required this.onSubmitted,
  });

  final SocialConfirmMethod method;

  /// The password typed so far; owned by the caller, which reads and clears it.
  final TextEditingController password;

  /// Called whenever the password changes, so the caller can enable its action.
  final VoidCallback onChanged;

  /// The code typed so far (six digits once complete).
  final ValueChanged<String> onCode;

  final VoidCallback onSubmitted;

  @override
  State<ConfirmationField> createState() => _ConfirmationFieldState();
}

class _ConfirmationFieldState extends State<ConfirmationField> {
  final _focus = FocusNode();
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    if (widget.method == SocialConfirmMethod.password) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.method == SocialConfirmMethod.totp) {
      return OtpInput(onChanged: widget.onCode);
    }
    return GlassField(
      label: context.t('auth.password'),
      child: TextField(
        controller: widget.password,
        focusNode: _focus,
        obscureText: _obscure,
        autocorrect: false,
        enableSuggestions: false,
        autofillHints: const [AutofillHints.password],
        textInputAction: TextInputAction.done,
        onChanged: (_) => widget.onChanged(),
        onSubmitted: (_) => widget.onSubmitted(),
        decoration: glassInputDecoration().copyWith(
          suffixIcon: IconButton(
            tooltip: context.t(
              _obscure ? 'auth.showPassword' : 'auth.hidePassword',
            ),
            icon: Icon(
              _obscure ? LucideIcons.eye : LucideIcons.eyeOff,
              size: 18,
            ),
            onPressed: () => setState(() => _obscure = !_obscure),
          ),
        ),
      ),
    );
  }
}
