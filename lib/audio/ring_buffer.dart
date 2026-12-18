import 'dart:math' as math;
import 'dart:typed_data';

/// Keeps the most recent audio, addressed by absolute sample position
/// (samples since the start), so it can be read back after the fact.
class RingBuffer {
  RingBuffer(int capacity) : _buf = Int16List(capacity);

  final Int16List _buf;
  int _write = 0;
  int _count = 0;
  int _total = 0;

  /// Samples added since the start (absolute position of the next sample).
  int get total => _total;

  /// Absolute position of the oldest sample still held.
  int get oldest => _total - _count;

  void add(Int16List samples) {
    final cap = _buf.length;
    for (final v in samples) {
      _buf[_write] = v;
      _write = (_write + 1) % cap;
      if (_count < cap) _count++;
    }
    _total += samples.length;
  }

  /// Samples [from, to) by absolute position, clipped to what is still held.
  Int16List range(int from, int to) {
    final cap = _buf.length;
    final start = math.max(from, oldest);
    final end = math.min(to, _total);
    if (end <= start) return Int16List(0);
    final out = Int16List(end - start);
    for (var i = 0; i < out.length; i++) {
      out[i] = _buf[(start + i) % cap];
    }
    return out;
  }
}
