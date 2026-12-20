/// Peak strength of the short blur strips at the bottom of the phone screen,
/// under the floating nav and the docked comment composer.
///
/// Lower than the top bar's 14 / 12: these strips end halfway up the glass, so
/// the top bar's peak would squeeze the same rise into about two thirds of the
/// height and read as a hard switch instead of a gradual one.
double bottomEdgeBlurSigma({required bool dark}) => dark ? 9 : 8;
