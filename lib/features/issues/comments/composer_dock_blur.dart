import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show ProgressiveBlur, ProgressiveBlurDirection;

import '../../../core/widgets/edge_blur.dart';

/// The blur behind the docked comment composer: from the dock's bottom edge up
/// to the middle of the glass, heaviest at the bottom and sharp at the glass's
/// centre line.
///
/// Fills the dock it sits in. [padding] is the dock's padding around the glass,
/// so what is left of the height is the glass itself. The glass grows with the
/// format editor, and the strip follows.
class ComposerDockBlur extends StatelessWidget {
  const ComposerDockBlur({
    super.key,
    required this.padding,
    required this.dark,
  });

  final EdgeInsets padding;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, dock) {
          final glass = math.max(0.0, dock.maxHeight - padding.vertical);
          return Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: double.infinity,
              height: padding.bottom + glass / 2,
              child: ProgressiveBlur(
                maxSigma: bottomEdgeBlurSigma(dark: dark),
                direction: ProgressiveBlurDirection.bottomToTop,
              ),
            ),
          );
        },
      ),
    );
  }
}
