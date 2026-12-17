import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'wav.dart';

/// Streams mono 16-bit PCM to a WAV file on disk.
///
/// The header is rewritten on every [flush], so the file stays playable even
/// if the app is killed in the middle of the night.
class WavFileWriter {
  /// Opens [path] for writing. Samples can be added right away; they are
  /// written once the file is open.
  WavFileWriter(String path, this.sampleRate) {
    _queue = File(path).open(mode: FileMode.write).then((raf) async {
      _raf = raf;
      await raf.writeFrom(wavHeader(0, sampleRate));
    });
    // Errors surface on the next flush or close.
    _queue.ignore();
  }

  late final RandomAccessFile _raf;
  final int sampleRate;
  final _pending = BytesBuilder(copy: false);
  late Future<void> _queue;
  int _dataBytes = 0;
  bool _closed = false;

  /// Queues samples; they reach the disk on the next [flush].
  void add(Int16List samples) {
    if (_closed) return;
    // Android and iOS are little-endian, like WAV.
    _pending.add(Uint8List.fromList(samples.buffer
        .asUint8List(samples.offsetInBytes, samples.lengthInBytes)));
  }

  /// Number of bytes waiting to be written.
  int get pendingBytes => _pending.length;

  Future<void> flush() => _queue = _queue.then((_) async {
        final bytes = _pending.takeBytes();
        if (bytes.isEmpty) return;
        await _raf.writeFrom(bytes);
        _dataBytes += bytes.length;
        // Patch the two sizes in place, then carry on writing at the end.
        final header = wavHeader(_dataBytes, sampleRate);
        await _patch(header, wavRiffSizeOffset);
        await _patch(header, wavDataSizeOffset);
        await _raf.setPosition(wavHeaderBytes + _dataBytes);
      });

  Future<void> _patch(Uint8List header, int offset) async {
    await _raf.setPosition(offset);
    await _raf.writeFrom(header, offset, offset + 4);
  }

  Future<void> close() async {
    if (_closed) return _queue;
    _closed = true;
    await flush();
    await _raf.close();
  }
}
