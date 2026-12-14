import 'dart:typed_data';

enum SoundFormat {
  /// Opus audio in an Ogg container.
  opus('audio/ogg'),

  /// AAC audio in an MP4 container.
  m4a('audio/mp4');

  final String mimeType;

  const SoundFormat(this.mimeType);

  /// The format WhatsApp expects for a file name, or null if it doesn't support its extension.
  static SoundFormat? ofFileName(String name) {
    for (final format in values) {
      if (name.endsWith('.${format.name}')) return format;
    }
    return null;
  }
}

/// What WhatsApp reads from a sound to decide whether it accepts it.
class SoundInfo {
  final SoundFormat format;

  /// Null if it can't be read.
  final Duration? duration;

  /// Whether an M4A file has an edit list, which WhatsApp rejects.
  final bool hasEditList;

  const SoundInfo(this.format, this.duration, {this.hasEditList = false});

  /// Returns null if [bytes] are neither Ogg Opus nor M4A.
  ///
  /// WhatsApp checks the major brand of MP4 files: it only accepts `M4A `, and not even `mp42`, which Android writes.
  static SoundInfo? parse(Uint8List bytes) {
    if (bytes.length >= 47 && _hasTag(bytes, 0, 'OggS') && _hasTag(bytes, 28, 'OpusHead')) {
      return SoundInfo(SoundFormat.opus, _opusDuration(bytes));
    }
    if (_hasTag(bytes, 4, 'ftypM4A ')) return _parseMp4(bytes);
    return null;
  }

  /// The position at the end of the last page, without the samples skipped at the start. Opus always counts in 48 kHz.
  static Duration? _opusDuration(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final preSkip = data.getUint16(38, Endian.little);
    for (var i = bytes.length - 27; i >= 0; i--) {
      if (!_hasTag(bytes, i, 'OggS')) continue;
      final samples = data.getInt64(i + 6, Endian.little) - preSkip;
      return samples <= 0 ? null : Duration(microseconds: samples * 1000000 ~/ 48000);
    }
    return null;
  }

  static SoundInfo _parseMp4(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    var hasEditList = false;
    Duration? duration;

    // Both boxes have the same layout: version and flags, two dates, then the time scale and duration.
    void readDuration(_Box header) {
      final isLong = header.start < header.end && bytes[header.start] == 1;
      final offset = header.start + (isLong ? 20 : 12);
      if (offset + (isLong ? 12 : 8) > header.end) return;
      final timeScale = data.getUint32(offset);
      final length = isLong ? data.getInt64(offset + 4) : data.getUint32(offset + 4);
      if (timeScale == 0 || length <= 0) return;
      final value = Duration(microseconds: length * 1000000 ~/ timeScale);
      if (duration == null || value > duration!) duration = value;
    }

    for (final moov in _boxes(data, 0, bytes.length, 'moov')) {
      _boxes(data, moov.start, moov.end, 'mvhd').forEach(readDuration);
      for (final trak in _boxes(data, moov.start, moov.end, 'trak')) {
        if (_boxes(data, trak.start, trak.end, 'edts').isNotEmpty) hasEditList = true;
        for (final mdia in _boxes(data, trak.start, trak.end, 'mdia')) {
          _boxes(data, mdia.start, mdia.end, 'mdhd').forEach(readDuration);
        }
      }
    }
    return SoundInfo(SoundFormat.m4a, duration, hasEditList: hasEditList);
  }

  /// The content of the boxes of this [type] between [start] and [end], until one is damaged.
  static List<_Box> _boxes(ByteData data, int start, int end, String type) {
    final bytes = Uint8List.sublistView(data);
    final found = <_Box>[];
    var offset = start;
    while (offset + 8 <= end) {
      var size = data.getUint32(offset);
      var header = 8;
      if (size == 1) {
        if (offset + 16 > end) break;
        size = data.getInt64(offset + 8);
        header = 16;
      } else if (size == 0) {
        size = end - offset;
      }
      if (size < header || size > end - offset) break;
      if (_hasTag(bytes, offset + 4, type)) found.add(_Box(offset + header, offset + size));
      offset += size;
    }
    return found;
  }

  static bool _hasTag(Uint8List bytes, int offset, String tag) {
    if (offset + tag.length > bytes.length) return false;
    for (var i = 0; i < tag.length; i++) {
      if (bytes[offset + i] != tag.codeUnitAt(i)) return false;
    }
    return true;
  }
}

class _Box {
  final int start;
  final int end;

  const _Box(this.start, this.end);
}
