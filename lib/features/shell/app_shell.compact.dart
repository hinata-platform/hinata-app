part of 'app_shell.dart';

// ─────────────────────────── Compact Shell (Liquid-Glass) ─────────────────

/// Content height of the compact glass app bar (excludes the status-bar inset).
const double _kCompactBarHeight = 52;

/// Whether the compact bar writes its title on the leading edge.
///
/// A centred title is laid out in what the *wider* of the two sides leaves on
/// both, so every button a page publishes costs the title twice the room that
/// button takes — three circles on the right turned "Zeiterfassung" into
/// "Zeiterfass…" with half the bar standing empty on the left. So a bar that
/// carries any page action writes its title on the leading edge, where the
/// title keeps everything the buttons do not take.
///
/// [asked] is a page that wants a leading title anyway: the calendar's month,
/// the board's name — titles that change and are read as words, not as labels.
@visibleForTesting
bool compactTitleLeads({required bool asked, required bool hasActions}) =>
    asked || hasActions;

class _CompactShell extends StatefulWidget {
  const _CompactShell({
    required this.location,
    required this.child,
    required this.advancedTime,
    required this.shiftPlanning,
    this.immersive = false,
  });

  final String location;
  final Widget child;

  /// Whether the extended time-tracking module is switched on for this server —
  /// resolved once by the shell so every bar and sheet below agrees.
  final bool advancedTime;

  /// Whether shift planning is switched on, resolved the same way.
  final bool shiftPlanning;

  /// A full-screen route that supplies its own chrome: hide the shell's glass
  /// app bar + floating nav and drop their footprints from the content gutters.
  final bool immersive;

  @override
  State<_CompactShell> createState() => _CompactShellState();
}

class _CompactShellState extends State<_CompactShell> {
  // The top bar blur and the nav blur never overlap, so on Impeller they can
  // share one copy of the screen instead of taking one each per frame.
  final _edgeBlurKey = BackdropKey();

  int get _selectedIndex {
    for (var i = 0; i < bottomTabs.length - 1; i++) {
      if (isNavActive(
        widget.location,
        bottomTabs[i].route,
        advancedTime: widget.advancedTime,
      )) {
        return i;
      }
    }
    // Anything that isn't one of the first three tabs (dashboard · issues ·
    // board) lives behind the "More" sheet — teams, projects, gantt, timesheet,
    // reports, knowledge — so "More" (index 3) is the active tab for all of
    // them. (Earlier this returned Dashboard for primary routes like
    // /projects & /teams, wrongly lighting up Dashboard while their page was
    // open via the More sheet.)
    return 3;
  }

  void _onTap(int index) {
    final tab = bottomTabs[index];
    if (tab.route == '/more') {
      _showMoreSheet();
    } else {
      context.go(tab.route);
    }
  }

  @override
  void dispose() {
    ShellInsets.withdraw(this);
    super.dispose();
  }

  void _showMoreSheet() {
    final user = context.read<AuthBloc>().state.user;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.32),
      builder: (sheetCtx) => _MoreSheet(
        location: widget.location,
        advancedTime: widget.advancedTime,
        shiftPlanning: widget.shiftPlanning,
        user: user,
        onNavigate: (route) {
          Navigator.of(sheetCtx).pop();
          context.go(route);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Whether the timer bar is on screen — a scalar, so the shell rebuilds when
    // a timer starts or stops and not once a second as it counts.
    final timerRunning = context.select<TimerCubit, bool>(
      (cubit) => cubit.state.isRunning,
    );
    // ...and only where it belongs — see [showsTimerBar]. Mounted for the whole
    // route rather than only while something runs, so the bar keeps its own
    // collapse animation on the way out; see [TimerBar].
    final timerMounted = showsTimerBar(
      widget.location,
      immersive: widget.immersive,
    );
    return Scaffold(
      backgroundColor: AppColors.canvas,
      // Content fills the whole screen and scrolls *behind* the translucent
      // glass app bar and the floating glass nav. We inject both bars'
      // footprints into MediaQuery.padding so screens clear them via
      // context.topGutter / context.bottomGutter while still blurring through.
      // One hoisted backdrop group for all the floating glass (the tab pill,
      // its search button and the top bar's buttons): their blur is drawn
      // once, in one layer between the page and the chrome, and their
      // refraction shares one read of the screen — two full-screen copies a
      // frame instead of one per surface (liquid_glass_widgets 1.23).
      body: GlassBackdropGroup.hoisted(
        enabled: !widget.immersive,
        backdrop: Stack(
          children: [
            // App-wide ambient backdrop (same as the wide shell) so every screen
            // — including the mobile dashboard — sits on the v2 canvas.
            Positioned.fill(child: AmbientBackground(dark: dark)),
            Positioned.fill(
              child: Builder(
                builder: (context) {
                  final mq = MediaQuery.of(context);
                  // A page may dock a toolbar into the app bar (below the title);
                  // its height extends the bar and this gutter so content still
                  // clears the whole bar. Listening here re-runs the footprint
                  // when the page publishes/updates its docked toolbar.
                  final bottomH = widget.immersive
                      ? 0.0
                      : PageChromeScope.of(
                          context,
                        ).bottomHeightFor(widget.location);
                  // Glass app bar: status-bar inset + bar content height (+ any
                  // docked toolbar). Immersive routes hide the bar, so only the
                  // status-bar inset remains.
                  final topFootprint = widget.immersive
                      ? mq.viewPadding.top
                      : _kCompactBarHeight + bottomH + mq.viewPadding.top;
                  // Same footprint, minus the status-bar inset, for widgets in
                  // the root overlay: they float above this shell and get no
                  // MediaQuery of ours to read it from.
                  ShellInsets.publishTop(
                    this,
                    topFootprint - mq.viewPadding.top,
                  );
                  // Floating nav: up to the pill's top edge — which on Android
                  // includes the lift out of the navigation bar — plus the device
                  // safe-area on top of it. That second term reads like
                  // double-counting on Android, where the lift spans the same
                  // inset, but it is the convention the pages read back: content
                  // ends one safe-area above the pill instead of flush against
                  // it on every platform, and gantt_screen recovers the pill's
                  // own clearance as `bottomGutter - viewPadding.bottom`. `mq` is
                  // the Scaffold body's, keyboard-adjusted — the pill reads the
                  // same one, so the two can never disagree.
                  // Immersive routes hide the nav, so only the safe-area remains.
                  // A running timer puts a bar above the pill, so the space
                  // reserved for the navigation has to grow by exactly what the
                  // bar occupies — otherwise the last entry of a list sits under
                  // it, which is the one row a reader is most likely to want.
                  final timerFootprint = !timerMounted || !timerRunning
                      ? 0.0
                      : kCompactTimerBarHeight;
                  final navFootprint = widget.immersive
                      ? mq.viewPadding.bottom
                      : floatingNavTopEdge(mq.viewPadding.bottom) +
                            mq.viewPadding.bottom +
                            timerFootprint;
                  // Likewise for the root overlay — so a toast rides above the
                  // nav where there is one, and drops to the bottom edge on the
                  // routes that hide it.
                  ShellInsets.publishBottom(
                    this,
                    navFootprint - mq.viewPadding.bottom,
                  );
                  return MediaQuery(
                    data: mq.copyWith(
                      padding: mq.padding.copyWith(
                        top: topFootprint,
                        bottom: navFootprint,
                      ),
                      viewPadding: mq.viewPadding.copyWith(
                        top: topFootprint,
                        bottom: navFootprint,
                      ),
                    ),
                    // Keep left/right safe-area handling; top/bottom flow through as
                    // gutters so content can scroll behind the bars.
                    child: SafeArea(
                      top: false,
                      bottom: false,
                      child: widget.child,
                    ),
                  );
                },
              ),
            ),
            // The top bar's blur and scrim. They belong to the bar but are drawn
            // here, under the hoisted group's slot: the floating glass reads the
            // screen once, when the tab pill paints, and anything painted after
            // that (the overlay) is invisible to the top bar's buttons. Drawn in
            // the overlay, the buttons refracted sharp, undimmed content through
            // a blurred, dimmed bar. (Hidden when immersive.)
            if (!widget.immersive)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _TopBarBackdrop(
                  location: widget.location,
                  dark: dark,
                  blurKey: _edgeBlurKey,
                ),
              ),
            // Blur and black gradient rising from the bottom so content
            // dissolves beneath the floating glass pill. (Hidden when immersive.)
            // Part of the backdrop, so the pill's blur still reads it.
            if (!widget.immersive)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: _BottomNavBackdrop(blurKey: _edgeBlurKey),
                ),
              ),
          ],
        ),
        overlay: Positioned.fill(
          child: Stack(
            children: [
              // Floating liquid-glass nav (the package's GlassTabBar.bottom). Kept in the
              // Stack (not Scaffold.bottomNavigationBar) so it floats over the
              // content it refracts — which also means nothing lifts it off the
              // bottom of the window for us. FloatingNavPadding does that, off the
              // Scaffold body's MediaQuery, i.e. the same one navFootprint above is
              // computed from, so the pill and the space reserved for it cannot
              // drift apart when the keyboard moves.
              if (!widget.immersive)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: FloatingNavPadding(
                    // The bar rides inside the nav's own padding so the two share
                    // one safe-area inset and cannot drift apart when the keyboard
                    // moves. TimerBar collapses itself to nothing when no timer is
                    // running, which is what keeps the footprint above honest.
                    above: timerMounted ? const TimerBar(compact: true) : null,
                    // The bar's padding lives in this wrapper rather than in
                    // GlassTabBar.bottom, so the pill and its search button
                    // share one inset and the footprint agrees with both.
                    child: CompactNavPill(
                      selectedIndex: _selectedIndex,
                      onTabSelected: _onTap,
                    ),
                  ),
                ),
              // Transparent glass app bar with a top-down scrim — overlays content.
              // (Hidden when immersive; the page draws its own top bar.)
              if (!widget.immersive)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _GlassTopBar(
                    location: widget.location,
                    dark: dark,
                    advancedTime: widget.advancedTime,
                    shiftPlanning: widget.shiftPlanning,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The compact shell's floating navigation: the tab pill and the detached
/// search button beside it, in the neutral chrome or the person's tint.
@visibleForTesting
class CompactNavPill extends StatelessWidget {
  const CompactNavPill({
    super.key,
    required this.selectedIndex,
    required this.onTabSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onTabSelected;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tintedChrome = AppColors.chromeTint(dark).a > 0;
    // The active tab's ink: the accent on the neutral chrome; on tinted chrome
    // (HIN-150) the accent would vanish into the accent-coloured pill, so the
    // on-accent ink in light and the plain ink in dark.
    final selectedTabInk = tintedChrome
        ? (dark ? AppColors.inkDark : AppColors.onAccent)
        : dark
        ? AppColors.accent
        : AppColors.accentStrong;
    return GlassTabBar.bottom(
      horizontalPadding: 0,
      verticalPadding: 0,
      // The gap between the pill and the search button. Was a
      // SizedBox in the Row this replaces; same 12.
      spacing: 12,
      // iOS-26 layout: the tab pill and a detached global-search button. The
      // button is the package's own `extraButton` rather than a GlassButton
      // placed beside the bar in a Row: that gave it a glass layer of its own,
      // so it refracted independently of the pill and read as a separate
      // material sitting next to the navigation instead of part of it.
      extraButton: GlassTabBarExtraButton(
        icon: const Icon(LucideIcons.search),
        onTap: () => openGlobalSearch(context),
        label: context.t('appbar.search'),
        // Square, on the pill's height: the two float side by
        // side, and a button taller than the pill would
        // stretch the row that carries both.
        size: kFloatingNavBarHeight,
        iconColor: dark ? AppColors.inkDark : AppColors.ink,
        placement: floatingNavExtraPlacement(Directionality.of(context)),
      ),
      // Ours, not the package default: navFootprint and the
      // scrim are built from this number, and a bump to the
      // default would otherwise push the pill over content
      // that still reserved the old height.
      barHeight: kFloatingNavBarHeight,
      selectedIndex: selectedIndex,
      onTabSelected: onTabSelected,
      // The neutral chrome, or the person's tint on it —
      // see navGlass.
      settings: navGlass(dark),
      // Accent indicator (translucent so the glass shows
      // through). On tinted chrome (HIN-150) the accent wash
      // would vanish into the accent-coloured pill, so the
      // active tab is a lighter capsule there, as iOS tints
      // its own tab bars, with the on-accent ink in light and
      // a bold label in both: the capsule alone is a colour
      // cue, and the label weight is not.
      indicatorColor: tintedChrome
          ? Colors.white.withValues(alpha: dark ? 0.22 : 0.55)
          : AppColors.accent.withValues(alpha: dark ? 0.30 : 0.22),
      selectedIconColor: selectedTabInk,
      // The label in the icon's ink. Under the iOS 27 style
      // the package tints a selected tab with the Cupertino
      // primary colour when nothing is set, so both are set.
      selectedLabelColor: selectedTabInk,
      // The size the bar was designed at. iOS 27's 27.5 pt is
      // measured for SF Symbols; Lucide is drawn on a 24 grid,
      // whose two-point strokes land on whole pixels only at
      // 24, and at 27.5 the glyph and the 11 pt label crowd
      // the 64 pt pill.
      iconSize: 24,
      unselectedIconColor: dark ? AppColors.inkDark : AppColors.ink,
      selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w700),
      unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500),
      tabs: [
        for (final d in bottomTabs)
          GlassTab(icon: Icon(d.icon), label: context.t(d.labelKey)),
      ],
    );
  }
}

/// Transparent liquid-glass app bar for the compact (mobile) shell. Its blur
/// and top-down black scrim, which keep the status bar and title legible over
/// content, are painted under it by [_TopBarBackdrop]. Centered page title, brand mark on the
/// left, the always-visible action icons (search · notifications · settings)
/// grouped in a glass capsule on the right.
class _GlassTopBar extends StatelessWidget {
  const _GlassTopBar({
    required this.location,
    required this.dark,
    required this.advancedTime,
    required this.shiftPlanning,
  });

  final String location;
  final bool dark;
  final bool advancedTime;
  final bool shiftPlanning;

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.viewPaddingOf(context).top;
    final chrome = PageChromeScope.of(context);

    // Optional toolbar the page docks below the title row (shares this bar's
    // single blur, so there is no separate blurred band beneath it).
    final bottom = chrome.bottomFor(location);
    final bottomHeight = chrome.bottomHeightFor(location);

    // Sub-page → back button + the page's own title; primary nav page → brand
    // mark + the nav-derived title.
    final subKey = subPageTitleKey(
      location,
      advancedTime: advancedTime,
      shiftPlanning: shiftPlanning,
    );
    final String titleText;
    VoidCallback? onBack;
    if (subKey != null) {
      titleText = chrome.titleFor(location) ?? context.t(subKey);
      final override = chrome.onBackFor(location);
      onBack = () => _handleBack(context, location, override);
    } else {
      final current =
          allDestinations(
            advancedTime: advancedTime,
            shiftPlanning: shiftPlanning,
          ).firstWhere(
            (d) => isNavActive(location, d.route, advancedTime: advancedTime),
            orElse: () =>
                const NavDestination('/', 'nav.dashboard', LucideIcons.house),
          );
      // A nav destination that names itself is believed. The route's label is
      // the name of a *place* — "Zeit" — and some places show something that
      // changes: the calendar's month is what its title has to say, and it is
      // the page, not the router, that knows which month is on screen.
      titleText = chrome.titleFor(location) ?? context.t(current.labelKey);
    }
    final onTitleTap = chrome.onTitleTapFor(location);
    final titleLeading = compactTitleLeads(
      asked: chrome.titleLeadingFor(location),
      hasActions: chrome.actionsFor(location).isNotEmpty,
    );
    // The docked toolbar (if any) extends the bar below the title row, and
    // [_TopBarBackdrop] blurs the same height under both.
    final chromeZone = topInset + _kCompactBarHeight;
    final height = chromeZone + bottomHeight;

    return SizedBox(
      height: height,
      child: Stack(
        // The docked controls are floating glass, and floating glass drops a
        // shadow past its own edge. A Stack clips to its bounds by default, so
        // that shadow met the bar's lower edge and stopped there — a hard dark
        // line across the width of the screen, exactly where the blur was
        // supposed to be dissolving into the content. Nothing else in here
        // paints outside its box.
        clipBehavior: Clip.none,
        children: [
          // The bar's blur and scrim are painted under the floating glass, by
          // [_TopBarBackdrop]; they used to sit here and absorb taps over the
          // title zone, which content scrolled under the bar must still not get.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: chromeZone,
            child: const AbsorbPointer(),
          ),
          // Title row + optional docked toolbar, stacked. The GlassAppBar is a
          // transparent layout container (leading · centered title · actions)
          // that handles its own status-bar SafeArea; its children are
          // translucent frosted surfaces that let the one progressive blur show
          // through (no nested BackdropFilter). The docked toolbar sits directly
          // below it, sharing the same blur.
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CompactBarRow(
                // Leading-aligned where the page asked for it: a centred title
                // is laid out in what the *wider* of the two sides leaves on
                // both, and a month name does not survive that on a phone.
                centerTitle: !titleLeading,
                leading: onBack != null
                    ? Tooltip(
                        message: MaterialLocalizations.of(
                          context,
                        ).backButtonTooltip,
                        child: !isNativeApp
                            ? _FrostedCircleButton(
                                icon: backArrow(context),
                                onTap: onBack,
                              )
                            : GlassButton(
                                icon: Icon(backArrow(context)),
                                label: MaterialLocalizations.of(
                                  context,
                                ).backButtonTooltip,
                                onTap: onBack,
                                width: 42,
                                height: 42,
                                iconSize: 18,
                                useOwnLayer: true,
                                settings: navGlass(dark),
                                iconColor: dark
                                    ? AppColors.inkDark
                                    : AppColors.ink,
                                glowColor: AppColors.accent,

                                // Keep the tactile press-scale but damp the liquid drag-follow so the
                                // isolated button doesn't over-stretch on tap.
                                stretch: 0.15,
                              ),
                      )
                    : Tooltip(
                        message: context.t('nav.dashboard'),
                        child: Semantics(
                          button: true,
                          child: _PressFade(
                            onTap: () => context.go('/dashboard'),
                            // Bounded to match the actions side. GlassAppBar lays
                            // the leading slot out loose and then centres the
                            // title in `width - 2 * max(leading, actions)`, so a
                            // leading wider than the actions steals from the
                            // title twice over — and a logo that grew past it
                            // would shove the title off its own centre.
                            // Nothing on the leading side: the bar's padding
                            // already sets the logo on the page's gutter.
                            child: Padding(
                              padding: const EdgeInsetsDirectional.only(
                                end: 10,
                              ),
                              child: OrgLogo(
                                height: 24,
                                maxWidth: 72,
                                fallback: HexMark(
                                  size: 24,
                                  color: AppColors.accent,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                title: _BarTitle(
                  text: titleText,
                  leading: titleLeading,
                  onTap: onTitleTap,
                ),
                actions: [ShellTopActions(location: location, dark: dark)],
              ),
              if (bottom != null)
                SizedBox(
                  height: bottomHeight,
                  width: double.infinity,
                  child: bottom,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The compact top bar's blur and scrim, painted in the shell's backdrop so the
/// floating glass above reads them.
///
/// The bar reads content through a *progressive* backdrop blur — heavy at the
/// status-bar edge, easing to perfectly sharp at the bottom (the iOS-26 look).
/// The buttons on top must NOT add their own BackdropFilter: a filter sampling
/// an already-blurred backdrop is what produced the pixelated, "layered"
/// blocks. They are translucent frosted surfaces that let this one blur show
/// through.
///
/// Covers the title row and any toolbar the page docks under it, so the
/// toolbar reads as part of the same glass rather than a separate band.
class _TopBarBackdrop extends StatelessWidget {
  const _TopBarBackdrop({
    required this.location,
    required this.dark,
    required this.blurKey,
  });

  final String location;
  final bool dark;
  final BackdropKey blurKey;

  @override
  Widget build(BuildContext context) {
    final chromeZone =
        MediaQuery.viewPaddingOf(context).top + _kCompactBarHeight;
    final bottomHeight = PageChromeScope.of(context).bottomHeightFor(location);
    // Black scrim, strongest under the status bar, fading to nothing at the
    // bar's lower edge. Subtle in light (keeps dark status-bar icons legible),
    // stronger in dark.
    final scrimTop = dark ? 0.5 : 0.16;
    return IgnorePointer(
      child: SizedBox(
        height: chromeZone + bottomHeight,
        child: Stack(
          children: [
            Positioned.fill(
              child: ProgressiveBlur(
                maxSigma: edgeBlurSigma(dark: dark),
                direction: ProgressiveBlurDirection.topToBottom,
                backdropKey: blurKey,
              ),
            ),
            // Over the title zone only: it fades out before the docked toolbar
            // so its controls sit on clean glass, not a dark tint.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: chromeZone,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: scrimTop),
                      Colors.black.withValues(alpha: scrimTop * 0.4),
                      Colors.black.withValues(alpha: 0),
                    ],
                    stops: const [0.0, 0.6, 1.0],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The compact shell's title row: leading control, title and actions, laid
/// out by the package's [GlassAppBar] over the shell's own progressive blur.
@visibleForTesting
class CompactBarRow extends StatelessWidget {
  const CompactBarRow({
    super.key,
    required this.title,
    this.leading,
    this.actions = const [],
    this.centerTitle = true,
  });

  final Widget title;
  final Widget? leading;
  final List<Widget> actions;
  final bool centerTitle;

  @override
  Widget build(BuildContext context) {
    return GlassAppBar(
      backgroundColor: Colors.transparent,
      // The bar's blur is the progressive one the shell lays under it. Under
      // the iOS 27 style the package would fade in a full-width blurred
      // surface of its own once content scrolls under the bar: a second blur
      // stacked on the first, with a hairline under it.
      surfaceStyle: GlassAppBarSurfaceStyle.transparent,
      centerTitle: centerTitle,
      toolbarHeight: _kCompactBarHeight,
      // The page's own gutter, so the back button, the logo and the round
      // buttons on the right stand exactly as far from the edge as the docked
      // toolbar under them and the content below.
      padding: EdgeInsets.symmetric(horizontal: context.pageGutter),
      leading: leading,
      title: title,
      actions: actions,
    );
  }
}

/// The bar's title, and — where the page published an [PageChromeData.onTitleTap]
/// — the control that opens the page's own menu under it.
///
/// The chevron is what makes it readable as a control; without it a title that
/// happens to respond to a tap is a title nobody taps. It sits after the text
/// and outside the ellipsis, so a title too long for the bar still shows the
/// affordance rather than truncating it away.
class _BarTitle extends StatelessWidget {
  const _BarTitle({required this.text, required this.leading, this.onTap});

  final String text;
  final bool leading;
  final void Function(Rect? anchor)? onTap;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: leading ? TextAlign.start : TextAlign.center,
      style: TextStyle(
        fontFamily: AppTheme.fontBrand,
        fontSize: AppType.title,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: AppColors.ink,
      ),
    );
    final open = onTap;
    if (open == null) return label;
    return Semantics(
      button: true,
      child: _PressFade(
        // The rect of the title itself, so the menu opens under the word it
        // belongs to instead of under the middle of the bar.
        onTap: () => open(anchorRectOfContext(context)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: label),
            const SizedBox(width: 3),
            Icon(LucideIcons.chevronDown, size: 15, color: AppColors.inkSoft),
          ],
        ),
      ),
    );
  }
}

/// Persistent top-bar actions — notifications and settings share one round
/// iOS-26 liquid-glass capsule (two related bar actions in one group, as iOS 26
/// groups bar buttons; global search lives in the floating bottom nav). On
/// native the capsule is a [GlassButtonGroup] with its own glass layer; on the
/// web it is a [_FrostedCapsule] that relies on the bar's single
/// [ProgressiveBlur] showing through its translucent fill (no nested
/// [BackdropFilter], which would re-sample the already-blurred backdrop and
/// pixelate). A page's own actions stay separate circles ahead of it.
class ShellTopActions extends StatelessWidget {
  const ShellTopActions({
    super.key,
    required this.location,
    required this.dark,
  });

  final String location;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    // Trailing actions the visible sub-page published into the bar (Save,
    // Invite, …), rendered as icon-only frosted circles ahead of the persistent
    // notification + settings capsule.
    final pageActions = PageChromeScope.of(context).actionsFor(location);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final action in pageActions) ...[
          _PageActionButton(action: action, dark: dark),
          const SizedBox(width: 8),
        ],
        _NotificationBell(
          active: location.startsWith('/notifications'),
          frosted: true,
          dark: dark,
          onSettings: () => context.go('/settings'),
          settingsActive: location.startsWith('/settings'),
        ),
      ],
    );
  }
}

/// The web form of the grouped top-bar actions: one frosted capsule with a
/// round slot per action. Each slot keeps the 40-point hit area of the single
/// circle it replaces.
class _FrostedCapsule extends StatelessWidget {
  const _FrostedCapsule({super.key, required this.slots});

  final List<_FrostedCapsuleSlot> slots;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return _FrostedSurface(
      borderRadius: BorderRadius.circular(20),
      dark: dark,
      child: Row(mainAxisSize: MainAxisSize.min, children: slots),
    );
  }
}

/// One action inside a [_FrostedCapsule]: icon, tooltip, the accent wash when
/// its page is open, and an optional badge.
class _FrostedCapsuleSlot extends StatelessWidget {
  const _FrostedCapsuleSlot({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.overlay,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;
  final Widget? overlay;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: Material(
          type: MaterialType.transparency,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: 40,
              height: 40,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  if (active)
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.accent.withValues(
                            alpha: dark ? 0.30 : 0.20,
                          ),
                        ),
                      ),
                    ),
                  Icon(
                    icon,
                    size: 18,
                    color: active
                        ? (dark ? AppColors.accent : AppColors.accentStrong)
                        : AppColors.ink,
                  ),
                  ?overlay,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A translucent frosted surface — the visual "glass" used by the top-bar
/// pill/buttons. It carries NO blur of its own; it relies on the bar's single
/// progressive [BackdropFilter] showing through the semi-transparent fill, then
/// adds the hairline edge + top specular highlight that read as a glass rim.
/// Keeping the blur in ONE place is what keeps the surface crisp (no nested
/// backdrop sampling → no pixelation).
class _FrostedSurface extends StatelessWidget {
  const _FrostedSurface({
    required this.child,
    required this.borderRadius,
    required this.dark,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        // Light frost lift in dark, a brighter wash in light — translucent so
        // the progressive blur behind stays visible through the surface.
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0x33FFFFFF), Color(0x1FFFFFFF)]
              : const [Color(0x6BFFFFFF), Color(0x4DFFFFFF)],
        ),
        border: Border.all(
          color: dark ? const Color(0x40FFFFFF) : const Color(0x66FFFFFF),
          width: 0.6,
        ),
      ),
      child: child,
    );
  }
}

/// 40×40 frosted circular button — the iOS-26 standalone glass control used for
/// the top-bar back affordance and each trailing action (notifications ·
/// settings). Same no-own-blur frosted treatment as [_FrostedSurface]. When
/// [active] it fills with a translucent honey-amber tint and the glyph adopts
/// the accent colour; [overlay] paints an extra badge (e.g. the unread dot)
/// above the icon.
class _FrostedCircleButton extends StatelessWidget {
  const _FrostedCircleButton({
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.active = false,
    this.overlay,
    this.glyph,
  });

  final IconData icon;

  /// Drawn in place of [icon], e.g. a progress ring.
  final Widget? glyph;
  final VoidCallback onTap;
  final String? tooltip;
  final bool active;

  /// Optional badge (e.g. the unread dot) painted above the icon.
  final Widget? overlay;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final button = _FrostedSurface(
      borderRadius: BorderRadius.circular(20),
      dark: dark,
      child: Material(
        type: MaterialType.transparency,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                if (active)
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.accent.withValues(
                          alpha: dark ? 0.30 : 0.20,
                        ),
                      ),
                    ),
                  ),
                IconTheme.merge(
                  data: IconThemeData(
                    size: 18,
                    color: active
                        ? (dark ? AppColors.accent : AppColors.accentStrong)
                        : AppColors.ink,
                  ),
                  child: glyph ?? Icon(icon),
                ),
                ?overlay,
              ],
            ),
          ),
        ),
      ),
    );
    final named = Semantics(button: true, child: button);
    return tooltip != null ? Tooltip(message: tooltip!, child: named) : named;
  }
}

/// A sub-page's [PageAction] rendered in the compact glass bar. On native it is
/// a real iOS-26 [GlassButton] (its own glass layer), matching the bell/settings
/// controls; on web it falls back to the frosted circle (a nested backdrop blur
/// pixelates on Skia). [PageAction.primary] gets an amber glyph; [PageAction.busy]
/// shows a small spinner and ignores taps.
class _PageActionButton extends StatelessWidget {
  const _PageActionButton({required this.action, required this.dark});

  final PageAction action;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    // Measured at the press, not at build: the bar scrolls nothing, but the
    // window can be resized under an open page.
    void tap() => action.onTap?.call(anchorRectOfContext(context));
    if (action.busy) {
      return _FrostedSurface(
        borderRadius: BorderRadius.circular(20),
        dark: dark,
        child: const SizedBox(
          width: 40,
          height: 40,
          child: Center(child: HiveLoader(size: 18, strokeWidth: 2)),
        ),
      );
    }
    if (isNativeApp) {
      return Tooltip(
        message: action.label,
        child: GlassButton(
          icon: switch (action.ring) {
            final ring? => ProgressRingGlyph(value: ring),
            null => Icon(action.icon),
          },
          label: action.label,
          onTap: tap,
          width: 42,
          height: 42,
          iconSize: 18,
          useOwnLayer: true,
          settings: navGlass(dark),
          iconColor: action.primary
              ? AppColors.accentStrong
              : (dark ? AppColors.inkDark : AppColors.ink),
          glowColor: AppColors.accent,
          stretch: 0.15,
        ),
      );
    }
    return _FrostedCircleButton(
      icon: action.icon,
      glyph: switch (action.ring) {
        final ring? => ProgressRingGlyph(value: ring),
        null => null,
      },
      tooltip: action.label,
      active: action.primary,
      onTap: tap,
    );
  }
}

/// Detached liquid-glass button carrying the global search, floating to the
/// right of the tab pill (iOS-26 separated-controls layout). It is its own
/// glass layer ([GlassButton.useOwnLayer]) so it refracts the content behind it
/// independently of the tab pill, matched to the same [kNavGlassDark] /
/// [kNavGlassLight] preset so the two elements read as one material. Sized to
/// the bar's 64px height so both align.

/// The floating nav's backdrop: a progressive blur from the bottom edge up to
/// the middle of the pill, under a black gradient that fades up over the whole
/// slot, so scrolling content dissolves beneath the glass.
///
/// The blur stops halfway up the pill on purpose: content stays crisp up to
/// and through the pill's upper half, and a shorter strip costs less per frame.
class _BottomNavBackdrop extends StatelessWidget {
  const _BottomNavBackdrop({required this.blurKey});

  final BackdropKey blurKey;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final pad = MediaQuery.viewPaddingOf(context).bottom;
    // Built from the same geometry as the pill so the pill always sits at the
    // same point in the fade: with a literal here, Android's lift moved the
    // pill up into the transparent end of the gradient and content stopped
    // dissolving under it.
    final pillTop = floatingNavTopEdge(pad);
    return SizedBox(
      // The pill's top edge plus its top gap plus the device inset, i.e. the
      // whole slot the nav occupies.
      height: pillTop + kFloatingNavPaddingV + pad,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: pillTop - kFloatingNavBarHeight / 2,
            child: ProgressiveBlur(
              maxSigma: edgeBlurSigma(dark: dark),
              direction: ProgressiveBlurDirection.bottomToTop,
              backdropKey: blurKey,
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0),
                    Colors.black.withValues(alpha: dark ? 0.42 : 0.12),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MoreSheet extends StatelessWidget {
  const _MoreSheet({
    required this.location,
    required this.onNavigate,
    required this.advancedTime,
    required this.shiftPlanning,
    this.user,
  });

  final String location;
  final void Function(String route) onNavigate;
  final bool advancedTime;
  final bool shiftPlanning;
  final AuthUser? user;

  static const double _radius = AppTheme.radiusDialog;

  @override
  Widget build(BuildContext context) {
    final tokens = SearchTokens.of(Theme.of(context).brightness);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final items = moreSheetDestinations(
      advancedTime: advancedTime,
      shiftPlanning: shiftPlanning,
    );

    final subtitle = user?.title?.isNotEmpty == true
        ? user!.title!
        : user?.roles.isNotEmpty == true
        ? user!.roles.first.toLowerCase()
        : user?.email ?? '';

    final panel = GlassPanelShadow(
      radius: BorderRadius.circular(_radius),
      shadows: tokens.panelShadow,
      child: GlassContainer(
        useOwnLayer: true,
        quality: kPanelGlassQuality,
        clipBehavior: Clip.antiAlias,
        shape: const LiquidRoundedSuperellipse(borderRadius: _radius),
        settings: liquidGlassPanelSettings(
          glassFill: tokens.glassFill,
          dark: dark,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag handle
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: tokens.hairline,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              // User header
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 8, 16),
                child: Row(
                  children: [
                    AppAvatar(
                      name: user?.displayName ?? '?',
                      imageUrl: user?.avatarUrl,
                      radius: 24,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            user?.displayName ?? '',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: AppType.body,
                              color: tokens.ink,
                            ),
                          ),
                          if (subtitle.isNotEmpty)
                            Text(
                              subtitle,
                              style: TextStyle(
                                fontSize: AppType.caption,
                                color: tokens.inkSoft,
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: context.t('common.close'),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(
                        LucideIcons.x,
                        size: 20,
                        color: tokens.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                height: 1,
                margin: const EdgeInsets.symmetric(horizontal: 16),
                color: tokens.hairline,
              ),
              const SizedBox(height: 12),
              // Compact 3-column grid — fixed row height so tiles never bloat
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.1,
                ),
                itemCount: items.length,
                itemBuilder: (context, i) => _MoreTile(
                  tokens: tokens,
                  destination: items[i],
                  active: isNavActive(
                    location,
                    items[i].route,
                    advancedTime: advancedTime,
                  ),
                  onTap: () =>
                      onNavigate(rememberedRoute(context, items[i].route)),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        child: panel,
      ),
    );
  }
}

class _MoreTile extends StatelessWidget {
  const _MoreTile({
    required this.tokens,
    required this.destination,
    required this.active,
    required this.onTap,
  });

  final SearchTokens tokens;
  final NavDestination destination;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final iconColor = active ? AppColors.accentStrong : tokens.inkSoft;
    final badgeBg = active ? AppColors.accentSoft : tokens.field;
    return Semantics(
      button: true,
      selected: active,
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(AppTheme.radiusCard),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTheme.radiusCard),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: active
                  ? AppColors.accentSoft.withValues(alpha: 0.35)
                  : null,
              borderRadius: BorderRadius.circular(AppTheme.radiusCard),
              border: Border.all(
                color: active ? AppColors.accentLine : tokens.hairline,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Icon badge — small rounded square, matches reference design
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(destination.icon, size: 20, color: iconColor),
                ),
                const SizedBox(height: 7),
                Text(
                  context.t(destination.labelKey),
                  style: TextStyle(
                    fontSize: AppType.caption,
                    fontWeight: FontWeight.w500,
                    color: iconColor,
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
