/// Peak strength of every blur strip at the top and bottom of the phone screen:
/// the shell's top bar, the ticket's top bar, the floating nav and the docked
/// comment composer.
///
/// One value, so the edges read as one material. Low enough that the short
/// strips, which end halfway up the glass, still rise gradually.
double edgeBlurSigma({required bool dark}) => dark ? 9 : 8;
