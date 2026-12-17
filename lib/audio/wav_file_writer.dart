import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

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
      await raf.writeFrom(_header(0, sampleRate));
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

  /// Samples written so far, including ones not yet flushed.
  int get samples => (_dataBytes + _pending.length) ~/ 2;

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
        final sizes = ByteData(4);
        await _raf.setPosition(4);
        sizes.setUint32(0, 36 + _dataBytes, Endian.little);
        await _raf.writeFrom(sizes.buffer.asUint8List());
        await _raf.setPosition(40);
        sizes.setUint32(0, _dataBytes, Endian.little);
        await _raf.writeFrom(sizes.buffer.asUint8List());
        await _raf.setPosition(44 + _dataBytes);
      });

  Future<void> close() async {
    if (_closed) return _queue;
    _closed = true;
    await flush();
    await _raf.close();
  }

  static Uint8List _header(int dataBytes, int sampleRate) {
    final b = ByteData(44);
    void str(int offset, String s) {
      for (var i = 0; i < s.length; i++) {
        b.setUint8(offset + i, s.codeUnitAt(i));
      }
    }

    const le = Endian.little;
    str(0, 'RIFF');
    b.setUint32(4, 36 + dataBytes, le);
    str(8, 'WAVE');
    str(12, 'fmt ');
    b.setUint32(16, 16, le);
    b.setUint16(20, 1, le); // PCM
    b.setUint16(22, 1, le); // mono
    b.setUint32(24, sampleRate, le);
    b.setUint32(28, sampleRate * 2, le);
    b.setUint16(32, 2, le);
    b.setUint16(34, 16, le);
    str(36, 'data');
    b.setUint32(40, dataBytes, le);
    return b.buffer.asUint8List();
  }
}
