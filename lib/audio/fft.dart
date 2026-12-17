import 'dart:math' as math;
import 'dart:typed_data';

/// Small radix-2 FFT used to get the power spectrum of one audio frame.
class Fft {
  Fft(this.size)
      : assert(size >= 2 && (size & (size - 1)) == 0,
            'size must be a power of two'),
        _cos = Float64List(size ~/ 2),
        _sin = Float64List(size ~/ 2),
        _rev = Int32List(size),
        _window = Float64List(size),
        _re = Float64List(size),
        _im = Float64List(size) {
    for (var i = 0; i < size ~/ 2; i++) {
      final a = -2 * math.pi * i / size;
      _cos[i] = math.cos(a);
      _sin[i] = math.sin(a);
    }
    final bits = (math.log(size) / math.ln2).round();
    for (var i = 0; i < size; i++) {
      var r = 0;
      var x = i;
      for (var b = 0; b < bits; b++) {
        r = (r << 1) | (x & 1);
        x >>= 1;
      }
      _rev[i] = r;
    }
    // Hann window.
    for (var i = 0; i < size; i++) {
      _window[i] = 0.5 - 0.5 * math.cos(2 * math.pi * i / (size - 1));
    }
  }

  final int size;
  final Float64List _cos;
  final Float64List _sin;
  final Int32List _rev;
  final Float64List _window;
  final Float64List _re;
  final Float64List _im;

  /// Returns the power spectrum (|X[k]|², k = 0..size/2) of [input].
  Float64List powerSpectrum(List<double> input, [Float64List? out]) {
    final n = size;
    for (var i = 0; i < n; i++) {
      final j = _rev[i];
      _re[j] = input[i] * _window[i];
      _im[j] = 0;
    }
    for (var len = 2; len <= n; len <<= 1) {
      final half = len >> 1;
      final step = n ~/ len;
      for (var i = 0; i < n; i += len) {
        for (var j = 0; j < half; j++) {
          final k = j * step;
          final wr = _cos[k];
          final wi = _sin[k];
          final a = i + j;
          final b = a + half;
          final tr = _re[b] * wr - _im[b] * wi;
          final ti = _re[b] * wi + _im[b] * wr;
          _re[b] = _re[a] - tr;
          _im[b] = _im[a] - ti;
          _re[a] += tr;
          _im[a] += ti;
        }
      }
    }
    final result = out ?? Float64List(n ~/ 2 + 1);
    for (var k = 0; k <= n ~/ 2; k++) {
      result[k] = _re[k] * _re[k] + _im[k] * _im[k];
    }
    return result;
  }
}
