import 'dart:typed_data';

/// Byte offset of the RIFF chunk size, which is 36 + data bytes.
const wavRiffSizeOffset = 4;

/// Byte offset of the data chunk size.
const wavDataSizeOffset = 40;

/// Length of the header written by [wavHeader].
const wavHeaderBytes = 44;

/// Header of a mono 16-bit PCM WAV file holding [dataBytes] of samples.
Uint8List wavHeader(int dataBytes, int sampleRate) {
  final b = ByteData(wavHeaderBytes);
  void str(int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      b.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  const le = Endian.little;
  str(0, 'RIFF');
  b.setUint32(wavRiffSizeOffset, 36 + dataBytes, le);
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
  b.setUint32(wavDataSizeOffset, dataBytes, le);
  return b.buffer.asUint8List();
}

/// Encodes mono 16-bit PCM samples as a WAV file.
Uint8List encodeWav(Int16List samples, int sampleRate) {
  final dataLen = samples.length * 2;
  final out = Uint8List(wavHeaderBytes + dataLen)
    ..setAll(0, wavHeader(dataLen, sampleRate));
  final b = ByteData.sublistView(out);
  for (var i = 0; i < samples.length; i++) {
    b.setInt16(wavHeaderBytes + i * 2, samples[i], Endian.little);
  }
  return out;
}
