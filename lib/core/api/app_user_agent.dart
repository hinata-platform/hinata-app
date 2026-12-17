import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// The User-Agent the native app sends, e.g. `hinata/11.3.2 (iPhone; iOS 27.3)`.
///
/// Without it every request carried Dart's default agent, which names no
/// platform, so the server could only say "Hinata-App" in a new sign-in mail
/// and list the session without its system. The server reads the app from
/// `hinata`, the system from the words below, and the form factor from
/// `iPhone`, `iPad`, `Mobile` or `Tablet`. The browser sets its own agent, so
/// the web app sends none of this.
class AppUserAgent {
  AppUserAgent._();

  /// The agent [resolve] worked out, or null before it ran, on the web, and in
  /// a background isolate that never ran it; the HTTP client then keeps the
  /// platform default.
  static String? value;

  /// Works the agent out once, at start. A platform that will not say keeps
  /// the default agent rather than delaying the start.
  static Future<void> resolve() async {
    if (kIsWeb) return;
    try {
      final version = (await PackageInfo.fromPlatform()).version;
      final info = DeviceInfoPlugin();
      final platform = defaultTargetPlatform;
      String? osVersion;
      var tablet = false;
      if (platform == TargetPlatform.iOS) {
        final ios = await info.iosInfo;
        osVersion = ios.systemVersion;
        tablet = ios.model.toLowerCase().contains('ipad');
      } else if (platform == TargetPlatform.android) {
        osVersion = (await info.androidInfo).version.release;
        tablet = _isTabletScreen();
      } else if (platform == TargetPlatform.macOS) {
        final mac = await info.macOsInfo;
        osVersion = '${mac.majorVersion}.${mac.minorVersion}';
      }
      value = describe(
        version: version,
        platform: platform,
        osVersion: osVersion,
        tablet: tablet,
      );
    } catch (_) {
      value = null;
    }
  }

  /// The agent for [platform] in [osVersion]; [tablet] for an iPad or an
  /// Android tablet.
  @visibleForTesting
  static String describe({
    required String version,
    required TargetPlatform platform,
    String? osVersion,
    bool tablet = false,
  }) {
    String named(String os) {
      final v = osVersion?.trim() ?? '';
      return v.isEmpty ? os : '$os $v';
    }

    final detail = switch (platform) {
      TargetPlatform.iOS =>
        tablet ? 'iPad; ${named('iPadOS')}' : 'iPhone; ${named('iOS')}',
      TargetPlatform.android =>
        '${named('Android')}; ${tablet ? 'Tablet' : 'Mobile'}',
      TargetPlatform.macOS => 'Macintosh; ${named('macOS')}',
      TargetPlatform.windows => named('Windows'),
      TargetPlatform.linux => named('Linux'),
      TargetPlatform.fuchsia => named('Fuchsia'),
    };
    return 'hinata/$version ($detail)';
  }

  /// An Android device is a tablet when its shorter side is at least 600
  /// logical pixels, the line Android itself draws.
  static bool _isTabletScreen() {
    final views = PlatformDispatcher.instance.views;
    if (views.isEmpty) return false;
    final view = views.first;
    final size = view.physicalSize / view.devicePixelRatio;
    return size.shortestSide >= 600;
  }
}
