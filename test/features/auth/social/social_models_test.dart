import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/models/core_models.dart';
import 'package:hinata/features/auth/social/social_models.dart';

void main() {
  group('coupledSocialProviders', () {
    test('Apple and Google are offered together, Apple first', () {
      expect(
        coupledSocialProviders({
          'enabled': true,
          'providers': ['google', 'apple'],
        }),
        ['apple', 'google'],
      );
    });

    test('Apple alone is offered', () {
      expect(
        coupledSocialProviders({
          'enabled': true,
          'providers': ['apple'],
        }),
        ['apple'],
      );
    });

    test('Google without Apple offers nothing, whatever the server says', () {
      expect(
        coupledSocialProviders({
          'enabled': true,
          'providers': ['google'],
        }),
        isEmpty,
      );
    });

    test('switched off, missing, malformed or unknown offers nothing', () {
      expect(
        coupledSocialProviders({
          'enabled': false,
          'providers': ['apple', 'google'],
        }),
        isEmpty,
      );
      expect(coupledSocialProviders(null), isEmpty);
      expect(coupledSocialProviders('apple'), isEmpty);
      expect(
        coupledSocialProviders({'enabled': true, 'providers': 'apple'}),
        isEmpty,
      );
      expect(
        coupledSocialProviders({
          'enabled': true,
          'providers': ['github', 'apple', 'apple'],
        }),
        ['apple'],
      );
    });

    test('a server that predates the field offers nothing', () {
      final meta = ServerMeta.fromJson(const {'serverVersion': '1.0.0'});
      expect(meta.socialProviders, isEmpty);
    });

    test('the meta carries what the server offers, coupled', () {
      final meta = ServerMeta.fromJson(const {
        'socialSignIn': {
          'enabled': true,
          'providers': ['apple', 'google'],
        },
      });
      expect(meta.socialProviders, ['apple', 'google']);
      final googleOnly = ServerMeta.fromJson(const {
        'socialSignIn': {
          'enabled': true,
          'providers': ['google'],
        },
      });
      expect(googleOnly.socialProviders, isEmpty);
      expect(meta == googleOnly, isFalse);
    });
  });

  group('socialRouteFor', () {
    SocialRoute route(
      String provider,
      TargetPlatform platform, {
      bool web = false,
      bool official = true,
    }) =>
        socialRouteFor(provider, platform, isWeb: web, officialBuild: official);

    test('Apple is native on iOS and macOS, the browser elsewhere', () {
      expect(route('apple', TargetPlatform.iOS), SocialRoute.native);
      expect(route('apple', TargetPlatform.macOS), SocialRoute.native);
      expect(route('apple', TargetPlatform.android), SocialRoute.browser);
      expect(route('apple', TargetPlatform.windows), SocialRoute.browser);
      expect(route('apple', TargetPlatform.linux), SocialRoute.browser);
    });

    test(
      'Google is native on Android, iOS and macOS, the browser elsewhere',
      () {
        expect(route('google', TargetPlatform.android), SocialRoute.native);
        expect(route('google', TargetPlatform.iOS), SocialRoute.native);
        expect(route('google', TargetPlatform.macOS), SocialRoute.native);
        expect(route('google', TargetPlatform.windows), SocialRoute.browser);
        expect(route('google', TargetPlatform.linux), SocialRoute.browser);
      },
    );

    test('the web always uses the browser, in the same tab', () {
      for (final platform in TargetPlatform.values) {
        expect(route('apple', platform, web: true), SocialRoute.browser);
        expect(route('google', platform, web: true), SocialRoute.browser);
      }
    });

    test(
      'a build without the official identity hides both on Apple platforms',
      () {
        for (final platform in [TargetPlatform.iOS, TargetPlatform.macOS]) {
          expect(route('apple', platform, official: false), SocialRoute.hidden);
          expect(
            route('google', platform, official: false),
            SocialRoute.hidden,
          );
        }
        expect(
          route('google', TargetPlatform.android, official: false),
          SocialRoute.browser,
        );
        expect(
          route('apple', TargetPlatform.linux, official: false),
          SocialRoute.browser,
        );
      },
    );

    test('an unknown provider is hidden', () {
      expect(route('github', TargetPlatform.android), SocialRoute.hidden);
    });
  });

  group('visibleSocialProviders', () {
    test('drops Google when Apple is hidden on this build', () {
      expect(
        visibleSocialProviders([
          'apple',
          'google',
        ], (p) => p == 'apple' ? SocialRoute.hidden : SocialRoute.native),
        isEmpty,
      );
      expect(
        visibleSocialProviders(['apple', 'google'], (_) => SocialRoute.browser),
        ['apple', 'google'],
      );
    });
  });
}
