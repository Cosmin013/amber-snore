import 'dart:typed_data';

/// Encodes mono 16-bit PCM samples as a WAV file.
Uint8List encodeWav(Int16List samples, int sampleRate) {
  final dataLen = samples.length * 2;
  final b = ByteData(44 + dataLen);
  void str(int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      b.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  const le = Endian.little;
  str(0, 'RIFF');
  b.setUint32(4, 36 + dataLen, le);
  str(8, 'WAVE');
  str(12, 'fmt ');
  b.setUint32(16, 16, le); // fmt chunk size
  b.setUint16(20, 1, le); // PCM
  b.setUint16(22, 1, le); // mono
  b.setUint32(24, sampleRate, le);
  b.setUint32(28, sampleRate * 2, le); // byte rate
  b.setUint16(32, 2, le); // block align
  b.setUint16(34, 16, le); // bits per sample
  str(36, 'data');
  b.setUint32(40, dataLen, le);
  for (var i = 0; i < samples.length; i++) {
    b.setInt16(44 + i * 2, samples[i], le);
  }
  return b.buffer.asUint8List();
}
