import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show TextInput;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/widgets/hive_loader.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/api/api_client.dart';
import '../../core/repositories/meta_repository.dart';
import '../../core/blocs/app_config_bloc.dart';
import '../../core/i18n/i18n.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/soft_card.dart';
import 'setup_cubit.dart';

/// Rocket.Chat-style first-run wizard: organization + first admin account.
class SetupScreen extends StatelessWidget {
  const SetupScreen({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => SetupCubit(context.read<MetaRepository>()),
    child: const _SetupForm(),
  );
}

class _SetupForm extends StatefulWidget {
  const _SetupForm();

  @override
  State<_SetupForm> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<_SetupForm> {
  bool _obscure = true;
  final _formKey = GlobalKey<FormState>();
  final _organization = TextEditingController();
  final _email = TextEditingController();
  final _username = TextEditingController();
  final _displayName = TextEditingController();
  final _password = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    for (final controller in [
      _organization,
      _email,
      _username,
      _displayName,
      _password,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The server's password policy, as on every other form that sets one.
    final passwordMin = context.select(
      (AppConfigBloc b) => b.state.meta?.passwordMinLength ?? 10,
    );
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: SoftCard(
                padding: const EdgeInsets.all(32),
                child: Form(
                  key: _formKey,
                  // The first admin's username and password, so the OS or a
                  // password manager can save them once the server took them
                  // (see _submit) and fill them at the first sign-in.
                  child: AutofillGroup(
                    onDisposeAction: AutofillContextAction.cancel,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          context.t('setup.title'),
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          context.t('setup.subtitle'),
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                        const SizedBox(height: 24),
                        _field(
                          _organization,
                          'setup.organization',
                          LucideIcons.building2,
                          textCapitalization: TextCapitalization.words,
                        ),
                        _field(
                          _displayName,
                          'setup.displayName',
                          LucideIcons.idCard,
                          textCapitalization: TextCapitalization.words,
                        ),
                        _field(
                          _email,
                          'setup.email',
                          LucideIcons.atSign,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          autocorrect: false,
                          validator: (v) => v != null && v.contains('@')
                              ? null
                              : context.t('errors.invalidEmail'),
                        ),
                        _field(
                          _username,
                          'setup.username',
                          LucideIcons.user,
                          autofillHints: const [AutofillHints.newUsername],
                          autocorrect: false,
                          validator: (v) =>
                              RegExp(
                                r'^[a-zA-Z0-9._-]{3,40}$',
                              ).hasMatch(v ?? '')
                              ? null
                              : context.t('errors.invalidUsername'),
                        ),
                        _field(
                          _password,
                          'setup.password',
                          LucideIcons.lock,
                          obscure: true,
                          autofillHints: const [AutofillHints.newPassword],
                          validator: (v) => (v ?? '').length >= passwordMin
                              ? null
                              : context.t(
                                  'errors.passwordTooShort',
                                  variables: {'min': passwordMin},
                                ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _error!,
                            style: TextStyle(color: AppColors.dangerInk),
                            textAlign: TextAlign.center,
                          ),
                        ],
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: _submitting ? null : _submit,
                          child: _submitting
                              ? SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: HiveLoader(
                                    strokeWidth: 2,
                                    color: AppColors.primary,
                                  ),
                                )
                              : Text(context.t('setup.action')),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String labelKey,
    IconData icon, {
    bool obscure = false,
    TextInputType? keyboardType,
    List<String>? autofillHints,
    bool autocorrect = true,
    TextCapitalization textCapitalization = TextCapitalization.none,
    String? Function(String?)? validator,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        controller: controller,
        obscureText: obscure && _obscure,
        keyboardType: keyboardType,
        autofillHints: autofillHints,
        autocorrect: autocorrect,
        textCapitalization: textCapitalization,
        decoration: InputDecoration(
          labelText: context.t(labelKey),
          prefixIcon: Icon(icon),
          suffixIcon: obscure
              ? IconButton(
                  tooltip: context.t(
                    _obscure ? 'auth.showPassword' : 'auth.hidePassword',
                  ),
                  icon: Icon(_obscure ? LucideIcons.eye : LucideIcons.eyeOff),
                  onPressed: () => setState(() => _obscure = !_obscure),
                )
              : null,
        ),
        validator:
            validator ??
            (v) => (v == null || v.trim().isEmpty)
                ? context.t('errors.required')
                : null,
      ),
    );
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await context.read<SetupCubit>().complete(
        organizationName: _organization.text.trim(),
        adminEmail: _email.text.trim(),
        adminUsername: _username.text.trim(),
        adminDisplayName: _displayName.text.trim(),
        adminPassword: _password.text,
      );
      if (mounted) {
        TextInput.finishAutofillContext();
        context.read<AppConfigBloc>().add(const SetupFinished());
      }
    } on ApiFailure catch (failure) {
      setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }
}
