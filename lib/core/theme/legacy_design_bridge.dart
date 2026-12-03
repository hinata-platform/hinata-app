import 'package:material_ui/material_ui.dart';

/// Hands the app's theme and localizations to the packages still built on the
/// framework's own Material and Cupertino libraries.
///
/// The app is on `material_ui` and `cupertino_ui`, whose `Theme`,
/// `CupertinoTheme` and localizations are types of their own. A package that
/// still imports `package:flutter/material.dart` or `cupertino.dart` looks for
/// the framework's types and, finding none, falls back to their defaults: the
/// glass menus, date picker and context menus of liquid_glass_widgets would
/// take system blue and the device's brightness instead of the app's tint and
/// theme mode, and a framework `TextField` (the emoji picker's search, the
/// Lexical editor's fields) would find no `MaterialLocalizations`.
///
/// Remove it once liquid_glass_widgets, lexical_editor_flutter,
/// emoji_picker_flutter, printing and fl_chart read `material_ui`: Flutter
/// deprecated the bridge from the start, as a migration aid with an end date.
class LegacyDesignBridge extends StatelessWidget {
  const LegacyDesignBridge({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      // ignore: deprecated_member_use
      MaterialUiCompatibilityBridge(child: child);
}
