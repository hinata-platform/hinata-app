import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The password length is the server's setting (`ServerMeta.passwordMinLength`),
/// so no translation may spell out a number of its own.
void main() {
  test('password hints and errors take the minimum from the server', () {
    for (final dir in Directory(
      'assets/i18n',
    ).listSync().whereType<Directory>()) {
      final json =
          jsonDecode(File('${dir.path}/common.json').readAsStringSync())
              as Map<String, dynamic>;
      final texts = <String>[
        (json['errors'] as Map)['passwordTooShort'] as String,
        for (final section in ['register', 'reset', 'invite'])
          (json[section] as Map)['passwordHint'] as String,
      ];
      for (final text in texts) {
        expect(text, contains('{{min}}'), reason: dir.path);
        expect(text, isNot(matches(RegExp(r'\d'))), reason: dir.path);
      }
    }
  });
}
