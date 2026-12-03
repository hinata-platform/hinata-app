import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// [CommonFinders.byTooltip] for an app on `material_ui`.
///
/// flutter_test's finder recognises the framework's own `Tooltip` only, so a
/// `material_ui` tooltip that keeps out of the semantics tree
/// (`excludeFromSemantics: true`, as the filter pills and switch chips do)
/// is invisible to it. Every other tooltip is still found through the
/// [RawTooltip] underneath, as before.
Finder findTooltip(Pattern message, {bool skipOffstage = true}) {
  bool matches(String? text) =>
      text != null &&
      (message is RegExp ? message.hasMatch(text) : text == message);
  return find.byWidgetPredicate((widget) {
    if (widget is Tooltip) {
      return (widget.excludeFromSemantics ?? false) &&
          matches(widget.message ?? widget.richMessage?.toPlainText());
    }
    return widget is RawTooltip && matches(widget.semanticsTooltip);
  }, skipOffstage: skipOffstage);
}
