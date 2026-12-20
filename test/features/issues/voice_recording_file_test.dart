import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hinata/features/issues/comments/voice/voice_platform_io.dart';

void main() {
  test('a recording is gone from disk once it has been read', () async {
    final dir = await Directory.systemTemp.createTemp('hinata_rec_test');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/take.m4a');
    await file.writeAsBytes([1, 2, 3]);

    final audio = await readRecordedAudio(file.path, 'audio/mp4');

    expect(audio.bytes, [1, 2, 3]);
    expect(audio.mime, 'audio/mp4');
    expect(file.existsSync(), isFalse);
  });
}
