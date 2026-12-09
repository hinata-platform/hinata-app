import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../i18n/i18n.dart';

/// Holds whether a secret field shows what was typed, and builds the eye
/// button that switches it.
///
/// A secret starts hidden. [builder] gets whether the field should obscure its
/// text and the button to place as its `suffixIcon`. With [enabled] false the
/// field is not a secret at all: nothing is obscured and there is no button.
class SecretReveal extends StatefulWidget {
  const SecretReveal({required this.builder, this.enabled = true, super.key});

  final bool enabled;
  final Widget Function(BuildContext context, bool obscured, Widget? toggle)
  builder;

  @override
  State<SecretReveal> createState() => _SecretRevealState();
}

class _SecretRevealState extends State<SecretReveal> {
  bool _obscured = true;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.builder(context, false, null);
    return widget.builder(
      context,
      _obscured,
      IconButton(
        tooltip: context.t(
          _obscured ? 'auth.showPassword' : 'auth.hidePassword',
        ),
        icon: Icon(_obscured ? LucideIcons.eye : LucideIcons.eyeOff),
        onPressed: () => setState(() => _obscured = !_obscured),
      ),
    );
  }
}
