import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/api/api_client.dart';
import '../../core/i18n/i18n.dart';
import '../../core/models/account_models.dart';
import '../../core/models/social_models.dart';
import '../../core/platform/native_social_client.dart'
    show SocialCancelled, SocialSheetFailed;
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/content_refused_notice.dart';
import '../auth/social/social_buttons.dart';
import '../auth/social/social_link_return.dart';
import '../auth/social/social_models.dart';
import '../auth/sso_errors.dart';
import '../moderation/house_rules_sheet.dart' show showHouseRulesSheet;
import '../sprint/modals/glass_modal.dart'
    show showGlassModal, GlassModalHeader, GlassField, glassInputDecoration;
import 'account_cubit.dart';
import 'account_widgets.dart';
import 'confirmation_field.dart';
import 'social_reconfirm.dart';
import '../../core/theme/app_type.dart';

/// Edit display name / job title / locale → PATCH /me. Returns the saved [Me].
Future<Me?> showEditProfile(BuildContext context, AccountCubit account, Me me) {
  return showGlassModal<Me>(
    context,
    width: 480,
    builder: (_) => _EditProfileModal(account: account, me: me),
  );
}

class _EditProfileModal extends StatefulWidget {
  const _EditProfileModal({required this.account, required this.me});
  final AccountCubit account;
  final Me me;

  @override
  State<_EditProfileModal> createState() => _EditProfileModalState();
}

class _EditProfileModalState extends State<_EditProfileModal> {
  late final _name = TextEditingController(text: widget.me.displayName);
  late final _title = TextEditingController(text: widget.me.title ?? '');
  late final _pronouns = TextEditingController(text: widget.me.pronouns ?? '');
  // Read-only username field — a single State-owned controller, not one
  // reconstructed every build (which leaked an undisposed controller per rebuild).
  late final _username = TextEditingController(text: widget.me.username);
  bool _busy = false;
  String? _error;

  /// What the text check refused (HIN-176); the fields keep what was typed.
  ContentRefusal? _refusal;

  @override
  void dispose() {
    _name.dispose();
    _title.dispose();
    _pronouns.dispose();
    _username.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
      _refusal = null;
    });
    try {
      // No locale here: the language lives in Settings → Sprache, which applies
      // it to the UI *and* persists it (and `GET /me` re-syncs the stored locale
      // from Accept-Language on every start-up anyway).
      final saved = await widget.account.updateProfile(
        displayName: _name.text.trim(),
        title: _title.text.trim(),
        pronouns: _pronouns.text.trim(),
      );
      if (mounted) Navigator.of(context).maybePop(saved);
    } on ApiFailure catch (f) {
      final refusal = ContentRefusal.of(f);
      if (mounted) {
        setState(() {
          _refusal = refusal;
          _error = refusal == null ? context.t(f.message) : null;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlassModalHeader(
          icon: LucideIcons.userPen,
          title: context.t('account.editModal.title'),
          subtitle: context.t('account.editModal.subtitle'),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GlassField(
                  label: context.t('account.editModal.displayName'),
                  child: TextField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    autofillHints: const [AutofillHints.name],
                    textInputAction: TextInputAction.next,
                    decoration: glassInputDecoration(
                      hint: context.t('account.editModal.nameHint'),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                GlassField(
                  label: context.t('account.editModal.username'),
                  child: TextField(
                    enabled: false,
                    controller: _username,
                    decoration: glassInputDecoration().copyWith(
                      prefixIcon: Icon(
                        LucideIcons.atSign,
                        size: 16,
                        color: AppColors.inkFaint,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                GlassField(
                  label: context.t('account.editModal.jobTitle'),
                  child: TextField(
                    controller: _title,
                    textInputAction: TextInputAction.next,
                    decoration: glassInputDecoration(
                      hint: context.t('account.editModal.jobTitleHint'),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                GlassField(
                  label: context.t('account.editModal.pronouns'),
                  child: TextField(
                    controller: _pronouns,
                    textInputAction: TextInputAction.done,
                    decoration: glassInputDecoration(
                      hint: context.t('account.editModal.pronounsHint'),
                    ),
                  ),
                ),
                if (_refusal case final refusal?) ...[
                  const SizedBox(height: 14),
                  ContentRefusedNotice(
                    refusal: refusal,
                    onReadRules: () => unawaited(showHouseRulesSheet(context)),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  AccountNote(
                    text: _error!,
                    icon: LucideIcons.triangleAlert,
                    tone: AccountNoteTone.danger,
                  ),
                ],
              ],
            ),
          ),
        ),
        _Footer(
          label: context.t('account.editModal.save'),
          icon: LucideIcons.check,
          busy: _busy,
          onConfirm: _save,
        ),
      ],
    );
  }
}

/// What the address change dialog ended in.
enum EmailChangeOutcome {
  /// The confirmation link went to the new address.
  sent,

  /// The account cannot confirm yet and asked to set a password first.
  setPassword,

  /// The sign-in that confirms it went to the browser; the change is sent
  /// once it is back (HP-77).
  signingIn,
}

/// Change email → POST /me/email-change (double opt-in), confirmed with the
/// account's password or a code (HP-69), or for an account with neither by
/// signing in again with Apple or Google through [reconfirm] (HP-77). [back]
/// is such a sign-in come back from the browser: the dialog opens with its
/// address and sends it. Null when the person cancels.
Future<EmailChangeOutcome?> showChangeEmail(
  BuildContext context,
  AccountCubit account,
  Me me, {
  SocialReconfirm? reconfirm,
  SocialLinkReturn? back,
}) {
  return showGlassModal<EmailChangeOutcome>(
    context,
    width: 460,
    builder: (_) => _ChangeEmailModal(
      account: account,
      me: me,
      reconfirm: reconfirm,
      back: back,
    ),
  );
}

class _ChangeEmailModal extends StatefulWidget {
  const _ChangeEmailModal({
    required this.account,
    required this.me,
    this.reconfirm,
    this.back,
  });
  final AccountCubit account;
  final Me me;
  final SocialReconfirm? reconfirm;
  final SocialLinkReturn? back;

  @override
  State<_ChangeEmailModal> createState() => _ChangeEmailModalState();
}

class _ChangeEmailModalState extends State<_ChangeEmailModal> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  String _code = '';
  bool _busy = false;
  String? _error;
  bool _offerPassword = false;

  /// Set once the server asked how the change is confirmed (HP-69): the
  /// password, or for an account without one a code from the authenticator,
  /// or for an account with neither a new sign-in (HP-77).
  SocialConfirmMethod? _method;

  /// For [SocialConfirmMethod.social]: the providers the server named that
  /// this build can reach.
  List<String> _providers = const [];

  /// The provider whose sign-in is under way.
  String? _signingIn;

  /// The first sign-in button: scrolled into view when the server asks for
  /// it, as a field is by taking the focus.
  final _firstSignIn = GlobalKey();

  /// Bumped after a wrong answer, which is cleared: the field takes the
  /// focus again.
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    final back = widget.back;
    if (back == null) return;
    // Back from the browser: the address it left with, sent with the sign-in.
    _email.text = back.email ?? '';
    _method = SocialConfirmMethod.social;
    final code = back.code;
    final verifier = back.verifier;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (code != null && verifier != null && back.error == null) {
        _submit(SocialConfirmation.browser(code, verifier));
        return;
      }
      // No sign-in came back. The providers are not known here, so no
      // sign-in button could be offered: Send asks the server again.
      setState(() {
        _method = null;
        if (!isSilentSsoReason(back.error)) {
          _error = context.t(ssoErrorKey(back.error ?? 'socialFailed'));
        }
      });
    });
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  SocialConfirmation? get _confirmation => switch (_method) {
    SocialConfirmMethod.password =>
      _password.text.isEmpty
          ? null
          : SocialConfirmation.password(_password.text),
    SocialConfirmMethod.totp =>
      _code.isEmpty ? null : SocialConfirmation.totp(_code),
    // Given by the sign-in itself, never typed.
    SocialConfirmMethod.social || null => null,
  };

  /// The new address as typed, or null after saying what is wrong with it.
  String? _address() {
    final value = _email.text.trim();
    if (!value.contains('@') || value.length < 5) {
      setState(() => _error = context.t('account.emailModal.invalid'));
      return null;
    }
    // The current address is refused before any password is asked for.
    if (value.toLowerCase() == widget.me.email.toLowerCase()) {
      setState(() => _error = context.t('account.emailModal.unchanged'));
      return null;
    }
    return value;
  }

  Future<void> _send() async {
    final confirmation = _confirmation;
    if (_method != null && confirmation == null) return;
    await _submit(confirmation);
  }

  Future<void> _submit(SocialConfirmation? confirmation) async {
    if (_busy) return;
    final value = _address();
    if (value == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _offerPassword = false;
    });
    try {
      await widget.account.requestEmailChange(
        value,
        confirmation: confirmation,
      );
      if (mounted) Navigator.of(context).maybePop(EmailChangeOutcome.sent);
    } on ApiFailure catch (f) {
      if (mounted) _refused(f, asked: confirmation != null);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Signs in again with [provider] to confirm (HP-77): through the sheet the
  /// change goes straight out; in the browser the dialog closes and the
  /// change is sent once the sign-in is back.
  Future<void> _signIn(String provider) async {
    final reconfirm = widget.reconfirm;
    if (_busy || reconfirm == null) return;
    final value = _address();
    if (value == null) return;
    setState(() {
      _signingIn = provider;
      _error = null;
    });
    try {
      if (reconfirm.routeOf(provider) == SocialRoute.browser) {
        final opened = await reconfirm.browser(provider, value);
        if (!mounted) return;
        if (opened) {
          Navigator.of(context).maybePop(EmailChangeOutcome.signingIn);
        } else {
          setState(
            () => _error = context.t('auth.social.errors.browserFailed'),
          );
        }
        return;
      }
      final confirmation = await reconfirm.sheet(provider);
      if (!mounted) return;
      setState(() => _signingIn = null);
      await _submit(confirmation);
    } on SocialCancelled {
      // Closed the sheet: nothing to say.
    } on SocialSheetFailed {
      if (mounted) {
        setState(() => _error = context.t('auth.social.errors.sheetFailed'));
      }
    } on ApiFailure catch (f) {
      if (mounted) _refused(f, asked: true);
    } catch (_) {
      if (mounted) {
        setState(() => _error = context.t('auth.social.errors.socialFailed'));
      }
    } finally {
      if (mounted) setState(() => _signingIn = null);
    }
  }

  /// The providers in [named] this build can sign in with.
  List<String> _reachable(List<String> named) {
    final reconfirm = widget.reconfirm;
    if (reconfirm == null) return const [];
    return [
      for (final p in named)
        if (reconfirm.routeOf(p) != SocialRoute.hidden) p,
    ];
  }

  static String _promptKey(SocialConfirmMethod method) => switch (method) {
    SocialConfirmMethod.password => 'account.emailModal.confirmPassword',
    SocialConfirmMethod.totp => 'account.emailModal.confirmCode',
    SocialConfirmMethod.social => 'account.emailModal.confirmSocial',
  };

  void _refused(ApiFailure f, {required bool asked}) {
    final refusal = SocialRefusal.of(f);
    if (refusal.needsConfirmation && refusal.methods.isNotEmpty) {
      final method = refusal.methods.first;
      final providers = method == SocialConfirmMethod.social
          ? _reachable(refusal.providers)
          : const <String>[];
      if (method == SocialConfirmMethod.social && providers.isEmpty) {
        // Named a sign-in this build cannot offer (a fork on an Apple
        // platform): nothing here can confirm it.
        setState(() {
          _method = null;
          _error = context.t('account.emailModal.noSignInHere');
        });
        return;
      }
      // The address field still holds the focus; let it go so the new
      // field can take it.
      if (!asked) FocusManager.instance.primaryFocus?.unfocus();
      setState(() {
        _method = method;
        _providers = providers;
        // Asked again although an answer went: say why, and start the
        // answer empty so the field takes the focus back.
        _error = asked ? context.t(f.message) : null;
        if (asked) {
          _password.clear();
          _code = '';
          _attempt++;
        }
      });
      SemanticsService.sendAnnouncement(
        View.of(context),
        context.t(_promptKey(method)),
        Directionality.of(context),
      );
      if (method == SocialConfirmMethod.social) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final button = _firstSignIn.currentContext;
          if (button != null && button.mounted) {
            Scrollable.ensureVisible(
              button,
              alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
            );
          }
        });
      }
      return;
    }
    setState(() {
      _error = context.t(f.message);
      _offerPassword = refusal.confirmationUnavailable;
      // A sign-in refused after the return from the browser: that dialog was
      // never told the providers, so it would show the prompt without a
      // button and hide Send. Send asks the server again instead.
      if (_method == SocialConfirmMethod.social && _providers.isEmpty) {
        _method = null;
      }
      if (f.details['code'] == 'error.me.confirmationFailed' ||
          f.details['code'] == 'error.me.socialConfirmationFailed') {
        // A wrong answer is not sent twice by accident: start empty again.
        _password.clear();
        _code = '';
        _attempt++;
      }
    });
  }

  Widget _confirmField(BuildContext context, SocialConfirmMethod method) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 14),
        Text(
          context.t(_promptKey(method)),
          style: TextStyle(fontSize: AppType.label, color: AppColors.inkSoft),
        ),
        const SizedBox(height: 10),
        if (method == SocialConfirmMethod.social)
          for (final (i, provider) in _providers.indexed) ...[
            if (i > 0) const SizedBox(height: 10),
            SocialSignInButton(
              key: i == 0 ? _firstSignIn : null,
              provider: provider,
              title: SocialButtonTitle.continueWith,
              busy: _signingIn == provider || (_busy && _signingIn == null),
              onPressed: _busy || _signingIn != null
                  ? null
                  : () => _signIn(provider),
            ),
          ]
        else
          ConfirmationField(
            attempt: _attempt,
            method: method,
            password: _password,
            onChanged: () => setState(() {}),
            onCode: (v) => setState(() => _code = v),
            onSubmitted: _send,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlassModalHeader(
          icon: LucideIcons.mail,
          title: context.t('account.emailModal.title'),
          subtitle: context.t('account.emailModal.subtitle'),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GlassField(
                  label: context.t('account.emailModal.current'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surface.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(
                        AppTheme.radiusControl,
                      ),
                      border: Border.all(color: AppColors.hairline2),
                    ),
                    child: Text(
                      widget.me.email,
                      style: TextStyle(color: AppColors.inkSoft),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                GlassField(
                  label: context.t('account.emailModal.new'),
                  child: TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    autocorrect: false,
                    autofocus: true,
                    decoration: glassInputDecoration(hint: 'new@example.com'),
                  ),
                ),
                if (_method case final method?) _confirmField(context, method),
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  AccountNote(
                    text: _error!,
                    icon: LucideIcons.triangleAlert,
                    tone: AccountNoteTone.danger,
                  ),
                ],
                if (_offerPassword)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(44, 44),
                      ),
                      onPressed: () => Navigator.of(
                        context,
                      ).maybePop(EmailChangeOutcome.setPassword),
                      child: Text(
                        context.t('account.security.social.setPassword'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        _Footer(
          label: context.t('account.emailModal.send'),
          icon: LucideIcons.sendHorizontal,
          busy: _busy,
          // A sign-in confirms through its own button above.
          showConfirm: _method != SocialConfirmMethod.social,
          onConfirm: _method != null && _confirmation == null ? null : _send,
        ),
      ],
    );
  }
}

/// A generic danger / confirm dialog used for sign-out actions & data report.
Future<bool?> showConfirm(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String message,
  required String confirmLabel,
  bool danger = false,
  required Future<void> Function() onConfirm,
}) {
  return showGlassModal<bool>(
    context,
    adaptive: false,
    width: 420,
    builder: (_) => _ConfirmModal(
      icon: icon,
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      danger: danger,
      onConfirm: onConfirm,
    ),
  );
}

class _ConfirmModal extends StatefulWidget {
  const _ConfirmModal({
    required this.icon,
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.danger,
    required this.onConfirm,
  });

  final IconData icon;
  final String title;
  final String message;
  final String confirmLabel;
  final bool danger;
  final Future<void> Function() onConfirm;

  @override
  State<_ConfirmModal> createState() => _ConfirmModalState();
}

class _ConfirmModalState extends State<_ConfirmModal> {
  bool _busy = false;
  String? _error;

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onConfirm();
      if (mounted) Navigator.of(context).maybePop(true);
    } on ApiFailure catch (f) {
      if (mounted) setState(() => _error = context.t(f.message));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlassModalHeader(
          icon: widget.icon,
          title: widget.title,
          subtitle: widget.message,
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
            child: AccountNote(
              text: _error!,
              icon: LucideIcons.triangleAlert,
              tone: AccountNoteTone.danger,
            ),
          ),
        _Footer(
          label: widget.confirmLabel,
          icon: widget.danger ? LucideIcons.triangleAlert : LucideIcons.check,
          danger: widget.danger,
          busy: _busy,
          onConfirm: _run,
        ),
      ],
    );
  }
}

/// Result of the avatar action chooser.
enum AvatarAction { change, remove }

/// A small glass chooser for the avatar: change or remove the current photo.
///
/// Teams and projects have a picture too and use the very same affordance, so
/// the four labels are i18n *keys* the caller may override — the defaults are
/// the account's own wording.
Future<AvatarAction?> showAvatarActions(
  BuildContext context, {
  String titleKey = 'account.avatar.title',
  String subtitleKey = 'account.avatar.subtitle',
  String changeKey = 'account.avatar.change',
  String removeKey = 'account.avatar.remove',
}) {
  return showGlassModal<AvatarAction>(
    context,
    adaptive: false,
    width: 380,
    // Use the modal's OWN context for pops: showGlassModal pushes on the root
    // navigator, but the outer `context` resolves to GoRouter's shell navigator
    // — popping that would tear down the whole page (white screen) instead of
    // just closing this dialog.
    builder: (modalContext) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlassModalHeader(
          icon: LucideIcons.image,
          title: context.t(titleKey),
          subtitle: context.t(subtitleKey),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _AvatarActionTile(
                icon: LucideIcons.upload,
                label: context.t(changeKey),
                onTap: () =>
                    Navigator.of(modalContext).pop(AvatarAction.change),
              ),
              const SizedBox(height: 8),
              _AvatarActionTile(
                icon: LucideIcons.trash2,
                label: context.t(removeKey),
                danger: true,
                onTap: () =>
                    Navigator.of(modalContext).pop(AvatarAction.remove),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _AvatarActionTile extends StatelessWidget {
  const _AvatarActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final fg = danger ? AppColors.danger : AppColors.ink;
    return Semantics(
      button: true,
      child: Material(
        color: AppColors.surface.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(AppTheme.radiusControl),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTheme.radiusControl),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.radiusControl),
              border: Border.all(
                color: danger
                    ? AppColors.danger.withValues(alpha: 0.35)
                    : AppColors.hairline,
              ),
            ),
            child: Row(
              children: [
                Icon(icon, size: 18, color: fg),
                const SizedBox(width: 12),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Type-DELETE-to-confirm account erasure (Art. 17). Returns true on success.
Future<bool?> showDeleteAccount(BuildContext context, AccountCubit account) {
  return showGlassModal<bool>(
    context,
    width: 460,
    builder: (_) => _DeleteAccountModal(account: account),
  );
}

class _DeleteAccountModal extends StatefulWidget {
  const _DeleteAccountModal({required this.account});
  final AccountCubit account;

  @override
  State<_DeleteAccountModal> createState() => _DeleteAccountModalState();
}

class _DeleteAccountModalState extends State<_DeleteAccountModal> {
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _confirm.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _confirm.dispose();
    super.dispose();
  }

  bool get _armed => _confirm.text.trim() == 'DELETE';

  Future<void> _delete() async {
    if (!_armed) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.account.deleteAccount();
      if (mounted) Navigator.of(context).maybePop(true);
    } on ApiFailure catch (f) {
      if (mounted) setState(() => _error = context.t(f.message));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GlassModalHeader(
          icon: LucideIcons.trash2,
          title: context.t('account.deleteModal.title'),
          subtitle: context.t('account.deleteModal.subtitle'),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GlassField(
                label: context.t('account.deleteModal.confirmLabel'),
                child: TextField(
                  controller: _confirm,
                  autofocus: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z]')),
                  ],
                  textCapitalization: TextCapitalization.characters,
                  decoration: glassInputDecoration(hint: 'DELETE'),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 14),
                AccountNote(
                  text: _error!,
                  icon: LucideIcons.triangleAlert,
                  tone: AccountNoteTone.danger,
                ),
              ],
            ],
          ),
        ),
        _Footer(
          label: context.t('account.deleteModal.button'),
          icon: LucideIcons.trash2,
          danger: true,
          busy: _busy,
          onConfirm: _armed ? _delete : null,
        ),
      ],
    );
  }
}

/// Shared modal footer (Cancel + a primary/danger confirm). A null [onConfirm]
/// renders the button disabled (used for the type-to-confirm gate).
class _Footer extends StatelessWidget {
  const _Footer({
    required this.label,
    required this.icon,
    required this.busy,
    required this.onConfirm,
    this.danger = false,
    this.showConfirm = true,
  });

  final String label;
  final IconData icon;
  final bool busy;
  final VoidCallback? onConfirm;
  final bool danger;

  /// False leaves only Cancel, where the confirm is a button in the body.
  final bool showConfirm;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 12, 22, 18),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: AppColors.hairline.withValues(alpha: 0.6)),
        ),
      ),
      child: SafeArea(
        top: false,
        // A wrap, not a row: at a large text size the two buttons do not fit
        // side by side on a phone, and the confirm button moves below. Full
        // width, or the wrap shrinks to its buttons and leaves the end.
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton(
                onPressed: busy ? null : () => Navigator.of(context).maybePop(),
                child: Text(context.t('common.cancel')),
              ),
              if (showConfirm)
                FilledButton.icon(
                  onPressed: busy ? null : onConfirm,
                  style: FilledButton.styleFrom(
                    backgroundColor: danger ? AppColors.danger : null,
                    foregroundColor: danger ? Colors.white : null,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 13,
                    ),
                  ),
                  icon: busy
                      ? SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: danger ? Colors.white : AppColors.navy,
                          ),
                        )
                      : Icon(icon, size: 15),
                  label: Text(label),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
