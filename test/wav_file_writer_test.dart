import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:snoring_app/audio/wav.dart';
import 'package:snoring_app/audio/wav_file_writer.dart';

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('wav_test'));
  tearDown(() => dir.delete(recursive: true));

  int u32(Uint8List b, int at) =>
      ByteData.sublistView(b).getUint32(at, Endian.little);

  test('header stays valid after each flush, samples written in order',
      () async {
    final path = '${dir.path}/a.wav';
    final w = WavFileWriter(path, 16000);
    // Added before the file is open: must not be lost.
    w.add(Int16List.fromList([1, 2, 3]));
    await w.flush();
    var b = await File(path).readAsBytes();
    expect(String.fromCharCodes(b.sublist(0, 4)), 'RIFF');
    expect(u32(b, 40), 6);
    expect(u32(b, 4), 36 + 6);

    w.add(Int16List.fromList([4, -5]));
    await w.close();
    b = await File(path).readAsBytes();
    expect(b.length, 44 + 10);
    expect(u32(b, 24), 16000);
    expect(u32(b, 40), 10);
    expect(ByteData.sublistView(b).getInt16(44 + 8, Endian.little), -5);
  });

  test('streamed file matches encodeWav byte for byte', () async {
    final samples = Int16List.fromList([for (var i = 0; i < 500; i++) i - 250]);
    final path = '${dir.path}/b.wav';
    final w = WavFileWriter(path, 16000)
      ..add(Int16List.sublistView(samples, 0, 200));
    await w.flush();
    w.add(Int16List.sublistView(samples, 200));
    await w.close();
    expect(await File(path).readAsBytes(), encodeWav(samples, 16000));
  });
}
