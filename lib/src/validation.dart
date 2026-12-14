import 'dart:typed_data';
import 'dart:ui' as ui;

import 'sound_info.dart';
import 'webp_info.dart';

/// The limits WhatsApp enforces when a pack is added, found by decompiling
/// version 2.26.46.82. They differ from the validator of its sample app, except
/// for sounds, which are newer and follow the sample app.
class WhatsappStickerLimits {
  /// WhatsApp has no higher minimum by default, but its servers can set one.
  /// Its documentation asks for 3.
  static const int minStickers = 1;
  static const int maxStickers = 30;

  /// Sizes are rounded down to whole KiB before they are compared.
  static const int maxStaticStickerKb = 100;
  static const int maxAnimatedStickerKb = 500;

  /// Width and height of a sticker in pixels.
  static const int stickerDimension = 512;

  /// In milliseconds.
  static const int minFrameDuration = 8;

  /// In milliseconds.
  static const int maxAnimationDuration = 10000;

  static const int maxEmojis = 3;

  static const int maxSoundBytes = 1000000;

  /// In milliseconds.
  static const int maxSoundDuration = 10000;

  /// For the identifier, name and publisher, in UTF-16 code units.
  static const int maxTextLength = 128;

  static const int maxTrayBytes = 50 * 1024;
  static const int minTrayDimension = 24;
  static const int maxTrayDimension = 512;

  /// Whether WhatsApp accepts [identifier] as the identifier of a pack.
  static bool isValidIdentifier(String identifier) =>
      identifier.length <= maxTextLength &&
      !identifier.contains('..') &&
      RegExp(r"^[A-Za-z0-9_\-.,'\s]+$").hasMatch(identifier);
}

enum StickerPackIssueType {
  invalidIdentifier,
  emptyName,
  nameTooLong,
  emptyPublisher,
  publisherTooLong,
  emptyImageDataVersion,
  tooFewStickers,
  tooManyStickers,

  trayNotFound,
  trayTooLarge,
  trayUnsupportedFormat,
  trayWrongDimensions,

  stickerNotFound,
  stickerTooLarge,
  stickerNotWebp,
  stickerCorrupted,
  stickerWrongDimensions,

  /// A still sticker in an animated pack.
  stickerNotAnimated,

  /// An animated sticker in a static pack.
  stickerAnimated,
  stickerFrameTooShort,
  stickerAnimationTooLong,
  tooManyEmojis,

  soundNotFound,
  soundTooLarge,

  /// Not Opus or M4A, or not what the extension says.
  soundUnsupportedFormat,
  soundCorrupted,
  soundTooLong,
  soundHasEditList,
}

/// A reason for WhatsApp to reject a pack.
class StickerPackIssue {
  final StickerPackIssueType type;

  /// The position of the sticker in the pack, starting at 0. Null if the issue
  /// is about the pack.
  final int? stickerIndex;

  /// The details of the issue, in English.
  final String message;

  const StickerPackIssue(this.type, this.message, {this.stickerIndex});

  @override
  String toString() => stickerIndex == null ? message : 'Sticker ${stickerIndex! + 1}: $message';
}

/// Checks the text and the number of stickers of a pack.
List<StickerPackIssue> validatePackInfo({
  required String identifier,
  required String name,
  required String publisher,
  required String imageDataVersion,
  required int stickerCount,
}) {
  const limit = WhatsappStickerLimits.maxTextLength;
  return [
    if (!WhatsappStickerLimits.isValidIdentifier(identifier))
      StickerPackIssue(StickerPackIssueType.invalidIdentifier, 'the pack identifier is invalid: "$identifier"'),
    if (name.isEmpty) const StickerPackIssue(StickerPackIssueType.emptyName, 'the pack has no name'),
    if (name.length > limit)
      StickerPackIssue(StickerPackIssueType.nameTooLong, 'the pack name is ${name.length} characters long, the limit is $limit'),
    if (publisher.isEmpty) const StickerPackIssue(StickerPackIssueType.emptyPublisher, 'the pack has no publisher'),
    if (publisher.length > limit)
      StickerPackIssue(
          StickerPackIssueType.publisherTooLong, 'the publisher is ${publisher.length} characters long, the limit is $limit'),
    if (imageDataVersion.isEmpty)
      const StickerPackIssue(StickerPackIssueType.emptyImageDataVersion, 'the pack has no image data version'),
    if (stickerCount < WhatsappStickerLimits.minStickers)
      StickerPackIssue(StickerPackIssueType.tooFewStickers,
          'the pack has $stickerCount stickers, the minimum is ${WhatsappStickerLimits.minStickers}'),
    if (stickerCount > WhatsappStickerLimits.maxStickers)
      StickerPackIssue(StickerPackIssueType.tooManyStickers,
          'the pack has $stickerCount stickers, the limit is ${WhatsappStickerLimits.maxStickers}'),
  ];
}

/// Checks the tray icon of a pack. [bytes] is null if it can't be read.
Future<StickerPackIssue?> validateTray(Uint8List? bytes) async {
  if (bytes == null || bytes.isEmpty) {
    return const StickerPackIssue(StickerPackIssueType.trayNotFound, "the tray icon can't be read");
  }
  if (bytes.length > WhatsappStickerLimits.maxTrayBytes) {
    return StickerPackIssue(StickerPackIssueType.trayTooLarge,
        'the tray icon is ${bytes.length} bytes, the limit is ${WhatsappStickerLimits.maxTrayBytes}');
  }
  final size = _isTrayFormat(bytes) ? await _decode(bytes) : null;
  if (size == null) {
    return const StickerPackIssue(
        StickerPackIssueType.trayUnsupportedFormat, 'the tray icon is damaged, or not a PNG, JPEG, WebP or GIF image');
  }
  bool inRange(double side) =>
      side >= WhatsappStickerLimits.minTrayDimension && side <= WhatsappStickerLimits.maxTrayDimension;
  if (!inRange(size.width) || !inRange(size.height)) {
    return StickerPackIssue(
        StickerPackIssueType.trayWrongDimensions,
        'the tray icon is ${size.width.round()}x${size.height.round()}, each side must be between '
        '${WhatsappStickerLimits.minTrayDimension} and ${WhatsappStickerLimits.maxTrayDimension}');
  }
  return null;
}

/// Checks a sticker of a pack that is [animated] or not. [bytes] is null if
/// the file can't be read.
Future<List<StickerPackIssue>> validateSticker(
  Uint8List? bytes, {
  required bool animated,
  List<String> emojis = const [],
  int? index,
}) async {
  final issues = <StickerPackIssue>[];
  void add(StickerPackIssueType type, String message) =>
      issues.add(StickerPackIssue(type, message, stickerIndex: index));

  if (emojis.length > WhatsappStickerLimits.maxEmojis) {
    add(StickerPackIssueType.tooManyEmojis, '${emojis.length} emojis, the limit is ${WhatsappStickerLimits.maxEmojis}');
  }
  if (bytes == null || bytes.isEmpty) {
    add(StickerPackIssueType.stickerNotFound, "the file can't be read");
    return issues;
  }
  final limit = animated ? WhatsappStickerLimits.maxAnimatedStickerKb : WhatsappStickerLimits.maxStaticStickerKb;
  if (bytes.length ~/ 1024 > limit) {
    add(StickerPackIssueType.stickerTooLarge, 'the file is ${bytes.length ~/ 1024} kB, the limit is $limit kB');
  }
  if (!WebpInfo.hasSignature(bytes)) {
    add(StickerPackIssueType.stickerNotWebp, "the file isn't a WebP image");
    return issues;
  }

  final WebpInfo info;
  try {
    info = WebpInfo.parse(bytes);
  } on FormatException catch (e) {
    add(StickerPackIssueType.stickerCorrupted, 'the file is damaged: ${e.message}');
    return issues;
  }
  if (await _decode(bytes) == null) {
    add(StickerPackIssueType.stickerCorrupted, "the file is damaged: it can't be decoded");
    return issues;
  }

  const side = WhatsappStickerLimits.stickerDimension;
  if (info.width != side || info.height != side) {
    add(StickerPackIssueType.stickerWrongDimensions, 'the image is ${info.width}x${info.height} instead of ${side}x$side');
  }
  if (!animated) {
    if (info.isAnimated) add(StickerPackIssueType.stickerAnimated, 'animated sticker in a static pack');
    return issues;
  }
  if (!info.isAnimated) {
    add(StickerPackIssueType.stickerNotAnimated, 'still sticker in an animated pack');
    return issues;
  }
  if (info.frameDurations.any((duration) => duration < WhatsappStickerLimits.minFrameDuration)) {
    add(StickerPackIssueType.stickerFrameTooShort,
        'some frames are shorter than ${WhatsappStickerLimits.minFrameDuration} ms');
  }
  if (info.totalDuration > WhatsappStickerLimits.maxAnimationDuration) {
    add(StickerPackIssueType.stickerAnimationTooLong,
        'the animation lasts ${info.totalDuration} ms, the limit is ${WhatsappStickerLimits.maxAnimationDuration} ms');
  }
  return issues;
}

/// Checks the sound of a sticker. [bytes] is null if the file can't be read.
///
/// WhatsApp rejects the whole pack if a sound isn't valid.
StickerPackIssue? validateSound(Uint8List? bytes, {required String fileName, int? index}) {
  StickerPackIssue issue(StickerPackIssueType type, String message) =>
      StickerPackIssue(type, message, stickerIndex: index);

  if (bytes == null || bytes.isEmpty) {
    return issue(StickerPackIssueType.soundNotFound, "the sound can't be read");
  }
  if (bytes.length > WhatsappStickerLimits.maxSoundBytes) {
    return issue(StickerPackIssueType.soundTooLarge,
        'the sound is ${bytes.length} bytes, the limit is ${WhatsappStickerLimits.maxSoundBytes}');
  }
  final info = SoundInfo.parse(bytes);
  if (info == null || info.format != SoundFormat.ofFileName(fileName)) {
    return issue(StickerPackIssueType.soundUnsupportedFormat,
        "the sound isn't an Ogg Opus file named .opus, or an M4A file (with the major brand 'M4A ') named .m4a");
  }
  if (info.hasEditList) {
    return issue(StickerPackIssueType.soundHasEditList, 'the sound has an edit list');
  }
  final duration = info.duration;
  if (duration == null) {
    return issue(StickerPackIssueType.soundCorrupted, "the duration of the sound can't be read");
  }
  if (duration.inMilliseconds > WhatsappStickerLimits.maxSoundDuration) {
    return issue(StickerPackIssueType.soundTooLong,
        'the sound lasts ${duration.inMilliseconds} ms, the limit is ${WhatsappStickerLimits.maxSoundDuration} ms');
  }
  return null;
}

bool _isTrayFormat(Uint8List bytes) {
  bool startsWith(List<int> signature) {
    if (bytes.length < signature.length) return false;
    for (var i = 0; i < signature.length; i++) {
      if (bytes[i] != signature[i]) return false;
    }
    return true;
  }

  return startsWith(const [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]) || // PNG
      startsWith(const [0xff, 0xd8, 0xff]) || // JPEG
      startsWith('GIF8'.codeUnits) ||
      WebpInfo.hasSignature(bytes);
}

/// The size of the first frame of the image, or null if it can't be decoded.
Future<ui.Size?> _decode(Uint8List bytes) async {
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      final image = (await codec.getNextFrame()).image;
      final size = ui.Size(image.width.toDouble(), image.height.toDouble());
      image.dispose();
      return size;
    } finally {
      codec.dispose();
    }
  } catch (_) {
    return null;
  }
}
