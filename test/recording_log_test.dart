import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:snoring_app/services/recording_log.dart';

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('rec_log'));
  tearDown(() => dir.delete(recursive: true));

  test('lines are appended in order with a timestamp, folder created',
      () async {
    final file = File('${dir.path}/logs/night.log');
    final log = RecordingLog(file);
    for (var i = 0; i < 20; i++) {
      log.add('event $i');
    }
    await log.close();

    final lines = await RecordingLog.read(file);
    expect(lines, hasLength(20));
    expect(lines.first,
        matches(RegExp(r'^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\.\d{3}  event 0$')));
    expect(lines.last, endsWith('  event 19'));

    // A second log for the same night keeps the earlier lines.
    final again = RecordingLog(file)..add('later');
    await again.close();
    expect(await RecordingLog.read(file), hasLength(21));
  });

  test('a missing log reads as empty', () async {
    expect(await RecordingLog.read(File('${dir.path}/none.log')), isEmpty);
  });
}
