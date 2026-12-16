import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/i18n/i18n.dart';
import '../../core/models/social_models.dart';
import '../sprint/modals/glass_modal.dart'
    show
        GlassField,
        GlassModalFooter,
        GlassModalHeader,
        glassInputDecoration,
        showGlassModal;
import 'twofa_modals.dart' show OtpInput;

/// Asks for what confirms linking [provider] (HP-25, SPEC 6.6): the account's
/// password, or for an account without one a code from the authenticator.
/// Null when the person cancels.
///
/// Asked before Apple's or Google's sheet opens: the server spends the
/// provider's proof on the first attempt, so it has to travel together with
/// the confirmation.
Future<SocialConfirmation?> showSocialConfirm(
  BuildContext context, {
  required SocialConfirmMethod method,
  required String provider,
}) => showGlassModal<SocialConfirmation>(
  context,
  width: 440,
  builder: (_) => SocialConfirmBody(method: method, provider: provider),
);

/// The dialog's body, public for its widget test.
class SocialConfirmBody extends StatefulWidget {
  const SocialConfirmBody({
    super.key,
    required this.method,
    required this.provider,
  });

  final SocialConfirmMethod method;
  final String provider;

  @override
  State<SocialConfirmBody> createState() => _SocialConfirmBodyState();
}

class _SocialConfirmBodyState extends State<SocialConfirmBody> {
  final _password = TextEditingController();
  String _code = '';
  bool _obscure = true;

  bool get _byPassword => widget.method == SocialConfirmMethod.password;

  bool get _ready =>
      _byPassword ? _password.text.isNotEmpty : _code.length == 6;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _confirm() {
    if (!_ready) return;
    Navigator.of(context).pop(
      _byPassword
          ? SocialConfirmation.password(_password.text)
          : SocialConfirmation.totp(_code),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = context.t('account.security.social.${widget.provider}');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GlassModalHeader(
          icon: LucideIcons.link,
          title: context.t(
            'account.security.social.confirmTitle',
            variables: {'provider': name},
          ),
          subtitle: context.t(
            _byPassword
                ? 'account.security.social.confirmPassword'
                : 'account.security.social.confirmCode',
          ),
          subtitleMaxLines: 3,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 8),
          child: _byPassword
              ? GlassField(
                  label: context.t('auth.password'),
                  child: TextField(
                    controller: _password,
                    autofocus: true,
                    obscureText: _obscure,
                    autocorrect: false,
                    enableSuggestions: false,
                    autofillHints: const [AutofillHints.password],
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _confirm(),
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
                )
              : OtpInput(onChanged: (v) => setState(() => _code = v)),
        ),
        GlassModalFooter(
          confirmLabel: context.t('account.security.social.continue'),
          confirmIcon: LucideIcons.check,
          onConfirm: _ready ? _confirm : null,
        ),
      ],
    );
  }
}
