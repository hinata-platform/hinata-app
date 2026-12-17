import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/core/api/app_user_agent.dart';

/// The server reads the app from `hinata`, the system from the words after it
/// and the form factor from `iPhone`, `iPad`, `Mobile` or `Tablet`.
void main() {
  String agent(TargetPlatform platform, {String? os, bool tablet = false}) =>
      AppUserAgent.describe(
        version: '11.3.2',
        platform: platform,
        osVersion: os,
        tablet: tablet,
      );

  test('names the device and the system on every native platform', () {
    expect(
      agent(TargetPlatform.iOS, os: '27.3'),
      'hinata/11.3.2 (iPhone; iOS 27.3)',
    );
    expect(
      agent(TargetPlatform.iOS, os: '27.3', tablet: true),
      'hinata/11.3.2 (iPad; iPadOS 27.3)',
    );
    expect(
      agent(TargetPlatform.android, os: '16'),
      'hinata/11.3.2 (Android 16; Mobile)',
    );
    expect(
      agent(TargetPlatform.android, os: '16', tablet: true),
      'hinata/11.3.2 (Android 16; Tablet)',
    );
    expect(
      agent(TargetPlatform.macOS, os: '27.3'),
      'hinata/11.3.2 (Macintosh; macOS 27.3)',
    );
    expect(agent(TargetPlatform.windows), 'hinata/11.3.2 (Windows)');
    expect(agent(TargetPlatform.linux), 'hinata/11.3.2 (Linux)');
  });

  test('leaves out a version the platform did not give', () {
    expect(agent(TargetPlatform.iOS, os: '  '), 'hinata/11.3.2 (iPhone; iOS)');
  });
}
