import 'dart:typed_data';

/// What WhatsApp checks in a sticker, read from the structure of a WebP file.
class WebpInfo {
  final int width;
  final int height;

  /// The duration of each frame in milliseconds. Empty for still images.
  final List<int> frameDurations;

  WebpInfo._(this.width, this.height, this.frameDurations);

  int get frameCount => frameDurations.isEmpty ? 1 : frameDurations.length;

  bool get isAnimated => frameCount > 1;

  int get totalDuration => frameDurations.fold(0, (sum, duration) => sum + duration);

  /// Whether [bytes] start like a WebP file. It may still be damaged.
  static bool hasSignature(Uint8List bytes) =>
      bytes.length >= 12 && _tag(bytes, 0) == 'RIFF' && _tag(bytes, 8) == 'WEBP';

  /// Throws a [FormatException] if the file is damaged or isn't a WebP image.
  factory WebpInfo.parse(Uint8List bytes) {
    if (!hasSignature(bytes)) throw const FormatException('Not a WebP file');
    final data = ByteData.sublistView(bytes);
    final end = 8 + data.getUint32(4, Endian.little);
    if (end > bytes.length) throw const FormatException('The file is truncated');

    _Size? canvas;
    _Size? image;
    var animated = false;
    final durations = <int>[];
    for (final chunk in _chunks(bytes, 12, end)) {
      switch (chunk.tag) {
        case 'VP8X':
          if (chunk.size < 10) throw const FormatException('Invalid VP8X chunk');
          animated = bytes[chunk.start] & 0x02 != 0;
          canvas = _Size(1 + _uint24(bytes, chunk.start + 4), 1 + _uint24(bytes, chunk.start + 7));
          break;
        case 'VP8 ':
        case 'VP8L':
          image ??= _bitstreamSize(bytes, chunk);
          break;
        case 'ANMF':
          if (chunk.size < 16) throw const FormatException('Invalid ANMF chunk');
          if (canvas == null || !animated) throw const FormatException('Unexpected animation frame');
          final x = 2 * _uint24(bytes, chunk.start);
          final y = 2 * _uint24(bytes, chunk.start + 3);
          final size = _Size(1 + _uint24(bytes, chunk.start + 6), 1 + _uint24(bytes, chunk.start + 9));
          if (x + size.width > canvas.width || y + size.height > canvas.height) {
            throw const FormatException('Animation frame outside of the image');
          }
          _Size? frame;
          for (final inner in _chunks(bytes, chunk.start + 16, chunk.start + chunk.size)) {
            if (inner.tag == 'VP8 ' || inner.tag == 'VP8L') frame ??= _bitstreamSize(bytes, inner);
          }
          if (frame == null || !frame.matches(size)) throw const FormatException('Invalid animation frame');
          durations.add(_uint24(bytes, chunk.start + 12));
          break;
      }
    }

    if (animated) {
      if (durations.isEmpty) throw const FormatException('The animation has no frames');
    } else {
      if (image == null) throw const FormatException('The file contains no image');
      if (canvas != null && !canvas.matches(image)) throw const FormatException('Inconsistent image size');
    }
    final size = canvas ?? image!;
    return WebpInfo._(size.width, size.height, durations);
  }

  static _Size _bitstreamSize(Uint8List bytes, _Chunk chunk) {
    final i = chunk.start;
    if (chunk.tag == 'VP8 ') {
      if (chunk.size >= 10 && bytes[i + 3] == 0x9d && bytes[i + 4] == 0x01 && bytes[i + 5] == 0x2a) {
        return _Size((bytes[i + 6] | bytes[i + 7] << 8) & 0x3fff, (bytes[i + 8] | bytes[i + 9] << 8) & 0x3fff);
      }
    } else if (chunk.size >= 5 && bytes[i] == 0x2f) {
      final bits = ByteData.sublistView(bytes).getUint32(i + 1, Endian.little);
      return _Size(1 + (bits & 0x3fff), 1 + (bits >> 14 & 0x3fff));
    }
    throw const FormatException('Invalid image data');
  }

  static Iterable<_Chunk> _chunks(Uint8List bytes, int start, int end) sync* {
    final data = ByteData.sublistView(bytes);
    var pos = start;
    while (pos + 8 <= end) {
      final size = data.getUint32(pos + 4, Endian.little);
      if (pos + 8 + size > end) throw const FormatException('Truncated chunk');
      yield _Chunk(_tag(bytes, pos), pos + 8, size);
      pos += 8 + size + (size & 1);
    }
  }

  static String _tag(Uint8List bytes, int pos) => String.fromCharCodes(bytes, pos, pos + 4);

  static int _uint24(Uint8List bytes, int pos) => bytes[pos] | bytes[pos + 1] << 8 | bytes[pos + 2] << 16;
}

class _Chunk {
  final String tag;

  /// Where the content starts, after the header.
  final int start;
  final int size;

  _Chunk(this.tag, this.start, this.size);
}

class _Size {
  final int width;
  final int height;

  _Size(this.width, this.height);

  bool matches(_Size other) => width == other.width && height == other.height;
}
