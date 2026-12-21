import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hinata/features/issues/issue_form.dart' show showIssueForm;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/blocs/app_config_bloc.dart';
import '../../core/blocs/auth_bloc.dart';
import '../../core/blocs/fetch_cubit.dart';
import '../../core/blocs/theme_cubit.dart';
import '../../core/blocs/tint_cubit.dart';
import '../../core/events/issue_events.dart';
import '../../core/i18n/i18n.dart';
import '../../core/models/content_models.dart';
import '../../core/models/core_models.dart';
import '../../core/notifications/notification_swipe.dart';
import '../../core/notifications/notification_visuals.dart';
import '../../core/repositories/notification_repository.dart';
import '../../core/responsive/responsive.dart';
import '../../core/shortcuts/global_shortcuts.dart' show kSearchShortcut;
import '../../core/blocs/timer_cubit.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/edge_blur.dart';
import '../../core/widgets/ambient_background.dart';
import '../../core/widgets/progress_ring_glyph.dart';
import '../../core/widgets/sheet_backdrop.dart';
import '../../core/branding/org_logo.dart';
import '../../core/widgets/hex_mark.dart';
import '../../core/widgets/honeycomb_background.dart';
import '../../core/widgets/app_avatar.dart';

import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show
        ProgressiveBlur,
        ProgressiveBlurDirection,
        GlassAppBar,
        GlassAppBarSurfaceStyle,
        GlassTabBar,
        GlassTab,
        GlassTabBarExtraButton,
        GlassButton,
        GlassButtonGroup,
        GlassButtonGroupItem,
        GlassBackdropGroup,
        GlassContainer,
        GlassPopover,
        GlassQuality,
        LiquidRoundedSuperellipse;

import '../../core/api/api_client.dart' show ApiFailure;
import '../../core/models/account_models.dart' show Me;
import '../../core/repositories/account_repository.dart';
import '../../core/widgets/frosted_surface.dart';
import '../../core/widgets/glass_panel.dart';
import '../../core/widgets/glass_popup_menu.dart'
    show GlassMenuItem, showGlassMenu;
import '../../core/widgets/hive_loader.dart';
import '../account/account_cubit.dart';
import '../people/person_profile_screen.dart' show PersonRouteArgs;
import '../account/account_modals.dart' show showEditProfile;
import '../notifications/notifications_cubit.dart';
import '../search/global_search_dialog.dart';
import '../search/search_tokens.dart';
import '../sprint/modals/glass_modal.dart'
    show anchorRectOfContext, showGlassToast, GlassToastKind;
import '../time/timer_bar.dart';
import 'floating_nav.dart';
import 'page_chrome.dart';
import 'nav_memory.dart';
import 'shell_nav.dart';
import 'swipe_back.dart';
import '../../core/theme/glass_chrome.dart' show glassMorphSpeed, navGlass;
import '../../core/widgets/hive_widgets.dart' show backArrow, forwardArrow;
import '../../core/theme/app_type.dart';

part 'app_shell.wide.dart';
part 'app_shell.notifications.dart';
part 'app_shell.compact.dart';

bool get isNativeApp =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.macOS);

/// How the search-palette shortcut is spelled on this platform.
///
/// Asked of the shortcut itself, so the hint in the search bar and the row in
/// the shortcuts sheet cannot disagree — rebind ⌘K and both follow. The
/// dispatcher accepts ⌘ and Ctrl everywhere, but the label has to name the key
/// the reader actually has: a Windows or Linux keyboard has no ⌘.
String get searchShortcutLabel => kSearchShortcut.label;

/// Responsive scaffold:
/// • phone/compact (<987): Liquid-Glass floating bottom nav
/// • desktop/wide (≥987): persistent dark Navy rail on the left
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.child});

  final Widget child;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  // One controller per shell: sub-pages publish their title / back behaviour to
  // it (via [PageChrome]) and the top bars listen so they can render a back
  // button + the real page title instead of the brand mark.
  final _chrome = PageChromeController();

  // ⌘K used to be a HardwareKeyboard handler written out here, and it was the
  // only shortcut the app had because adding a second meant writing the same
  // modifier arithmetic again. It now lives in the shortcut registry with the
  // rest (`core/shortcuts/`), which is above the router — so it works on the
  // focus route too, and can be listed in a sheet.

  @override
  void dispose() {
    _chrome.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The shell is persistent (it outlives route changes) and paints
    // theme-aware surfaces by reading AppColors' static getters — which don't
    // trigger rebuilds on their own. Subscribe to the inputs that resolve the
    // active brightness so the whole shell subtree re-runs build (and re-reads
    // AppColors) the moment the theme flips: the chosen ThemeMode, plus the OS
    // brightness for ThemeMode.system, plus the tint (HIN-150).
    context.watch<ThemeCubit>();
    context.watch<TintCubit>();
    MediaQuery.platformBrightnessOf(context);
    // Which navigation this server asks for. Watched, not read: an admin can
    // switch the extended time-tracking module on while this app is running,
    // and the entry has to appear without a restart. `select` narrows that to
    // the flag itself so the rest of AppConfig's traffic doesn't rebuild the
    // shell. Resolved once here and handed down, so the rail, the app bar and
    // the "More" sheet can never disagree about it within a frame.
    final advancedTime = context.select<AppConfigBloc, bool>(
      (bloc) => bloc.state.meta?.advancedTimeTracking ?? false,
    );
    // Shift planning (HIN-27) the same way: an admin switching it on or off
    // adds or removes the entry while the app runs.
    final shiftPlanning = context.select<AppConfigBloc, bool>(
      (bloc) => bloc.state.meta?.shiftPlanning ?? false,
    );
    // `widget.location` (from the ShellRoute builder's state) goes STALE after
    // an imperative `push` of a nested route — it keeps reporting the underlying
    // page (e.g. `/board`) while a pushed `/issues/:id` is on screen, so the top
    // bar shows the wrong title/brand mark and never treats it as a sub-page.
    // Read the live location straight from the router instead, rebuilding when
    // it changes.
    final router = GoRouter.of(context);
    return PageChromeScope(
      controller: _chrome,
      child: BackButtonListener(
        onBackButtonPressed: _onSystemBack,
        child: ListenableBuilder(
          listenable: router.routerDelegate,
          builder: (context, _) {
            final location = router.state.matchedLocation;
            // In-app swipe-back: an edge drag on the content area unwinds
            // navigation through the same chain as the system back gesture.
            final content = SwipeBackGesture(
              enabled: _canSwipeBack,
              onBack: () => _onSystemBack(),
              child: widget.child,
            );
            return ResponsiveBuilder(
              builder: (context, size) {
                // The full-screen single-issue view is immersive on compact: its
                // own top bar (back/minimize/delete) + docked composer replace the
                // shell's app bar and floating nav.
                final immersive =
                    size == LayoutSize.compact && _isImmersive(location);
                return size == LayoutSize.compact
                    ? SheetBackdrop(
                        child: _CompactShell(
                          location: location,
                          immersive: immersive,
                          advancedTime: advancedTime,
                          shiftPlanning: shiftPlanning,
                          child: content,
                        ),
                      )
                    : _WideShell(
                        location: location,
                        advancedTime: advancedTime,
                        shiftPlanning: shiftPlanning,
                        child: content,
                      );
              },
            );
          },
        ),
      ),
    );
  }

  /// The flag, read rather than watched: the two methods below run from a
  /// gesture or a hardware button, where the current value is what matters and
  /// subscribing from outside a build would be wrong.
  bool get _advancedTime =>
      context.read<AppConfigBloc>().state.meta?.advancedTimeTracking ?? false;

  bool get _shiftPlanning =>
      context.read<AppConfigBloc>().state.meta?.shiftPlanning ?? false;

  /// Whether the swipe-back gesture has anywhere to go right now: something
  /// on a navigator stack, an in-page back override, or a sub-page's parent
  /// route. Primary tabs (dashboard, issues, board, …) don't swipe — the
  /// gesture is for unwinding, not for jumping between tabs.
  bool _canSwipeBack() {
    final router = GoRouter.of(context);
    if (router.canPop()) return true;
    final location = router.state.matchedLocation;
    return _chrome.onBackFor(location) != null ||
        subPageTitleKey(
              location,
              advancedTime: _advancedTime,
              shiftPlanning: _shiftPlanning,
            ) !=
            null;
  }

  /// Routes the system back (Android back button / edge-swipe gesture) through
  /// the same fallback chain as the shell's on-screen back button instead of
  /// letting it close the app: pop whatever sits on a navigator stack (pushed
  /// pages, dialogs), then a page-published in-page back override (e.g. the
  /// settings/admin section → index step), then the sub-page's parent route,
  /// then home. Only on /dashboard with nothing left to unwind does the system
  /// take over and background the app.
  Future<bool> _onSystemBack() async {
    final router = GoRouter.of(context);
    if (router.canPop()) {
      router.pop();
      return true;
    }
    final location = router.state.matchedLocation;
    final override = _chrome.onBackFor(location);
    if (override != null) {
      override();
      return true;
    }
    if (subPageTitleKey(
          location,
          advancedTime: _advancedTime,
          shiftPlanning: _shiftPlanning,
        ) !=
        null) {
      router.go(subPageBackRoute(location));
      return true;
    }
    if (location != '/dashboard') {
      router.go('/dashboard');
      return true;
    }
    return false;
  }
}

/// Whether [location] is a route that takes over the whole compact screen — no
/// shell app bar, no floating nav — because it renders its own full-screen
/// chrome. The full-page issue view (`/issues/:id`) is the case today.
bool _isImmersive(String location) => location.startsWith('/issues/');

// ─────────────────────────── Sub-page chrome ──────────────────────────────

/// Resolves the back action for a sub-page: a page-supplied [override] wins,
/// otherwise pop the stack, otherwise jump to the parent route.
void _handleBack(
  BuildContext context,
  String location,
  VoidCallback? override,
) {
  if (override != null) {
    override();
  } else if (context.canPop()) {
    context.pop();
  } else {
    context.go(subPageBackRoute(location));
  }
}

/// Pressed feedback for a bare tappable in the bars, the logo and a page title
/// that opens its menu: neither has a surface an ink could show on, so it dims
/// while held, the way a bar item does on iOS. The pointer turns to a hand.
class _PressFade extends StatefulWidget {
  const _PressFade({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  State<_PressFade> createState() => _PressFadeState();
}

class _PressFadeState extends State<_PressFade> {
  bool _down = false;

  void _press(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.click,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _press(true),
      onTapUp: (_) => _press(false),
      onTapCancel: () => _press(false),
      onTap: widget.onTap,
      child: AnimatedOpacity(
        opacity: _down ? 0.55 : 1,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 90),
        child: widget.child,
      ),
    ),
  );
}
