import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'exceptions.dart';
import 'src/validation.dart';

export 'src/validation.dart' show StickerPackIssue, StickerPackIssueType, WhatsappStickerLimits, validateSticker;
export 'src/webp_info.dart';

class WhatsappStickers {
  static const MethodChannel _channel = MethodChannel('whatsapp_stickers_plus');

  final List<Map<String, dynamic>> _stickers = [];

  final String identifier;
  final String name;
  final String publisher;
  final WhatsappStickerImage trayImageFileName;
  final bool animatedStickerPack;
  String? publisherWebsite;
  String? privacyPolicyWebsite;
  String? licenseAgreementWebsite;
  String imageDataVersion;

  WhatsappStickers({
    required this.identifier,
    required this.name,
    required this.publisher,
    required this.trayImageFileName,
    this.publisherWebsite,
    this.privacyPolicyWebsite,
    this.licenseAgreementWebsite,
    this.imageDataVersion = "1",
    this.animatedStickerPack = false,
  });

  /// Removes the pack with [identifier] from the packs exposed to WhatsApp.
  /// Returns whether it was there.
  static Future<bool> removeStickerPack(String identifier) async {
    return await _channel.invokeMethod<bool>('removeStickerPack', {'identifier': identifier}) ?? false;
  }

  /// Removes every pack whose identifier isn't in [identifiers] from the packs
  /// exposed to WhatsApp. Returns whether any pack was removed.
  static Future<bool> retainStickerPacks(Iterable<String> identifiers) async {
    return await _channel.invokeMethod<bool>('retainStickerPacks', {'identifiers': identifiers.toList()}) ?? false;
  }

  void addSticker(WhatsappStickerImage image, List<String> emojis) {
    _stickers.add({"path": image.path, "emojis": emojis});
  }

  /// Finds everything that would make WhatsApp reject the pack. Empty if it is valid.
  Future<List<StickerPackIssue>> validate() async {
    final issues = validatePackInfo(
      identifier: identifier,
      name: name,
      publisher: publisher,
      imageDataVersion: imageDataVersion,
      stickerCount: _stickers.length,
    );
    final trayIssue = await validateTray(await _read(trayImageFileName.path));
    if (trayIssue != null) issues.add(trayIssue);
    for (var i = 0; i < _stickers.length; i++) {
      issues.addAll(await validateSticker(
        await _read(_stickers[i]['path']),
        animated: animatedStickerPack,
        emojis: _stickers[i]['emojis'],
        index: i,
      ));
    }
    return issues;
  }

  static Future<Uint8List?> _read(String path) async {
    try {
      if (path.startsWith(WhatsappStickerImage._assetScheme)) {
        final data = await rootBundle.load(path.substring(WhatsappStickerImage._assetScheme.length));
        return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      }
      return await File(path.substring(WhatsappStickerImage._fileScheme.length)).readAsBytes();
    } catch (_) {
      return null;
    }
  }

  /// Sends the pack to WhatsApp, which asks the user to confirm.
  ///
  /// On Android, throws a [WhatsappStickersInvalidPackException] without
  /// opening WhatsApp if the pack isn't valid. iOS has its own checks.
  Future<void> sendToWhatsApp() async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      final issues = await validate();
      if (issues.isNotEmpty) throw WhatsappStickersInvalidPackException(issues);
    }
    try {
      final payload = <String, dynamic>{};
      payload['identifier'] = identifier;
      payload['name'] = name;
      payload['publisher'] = publisher;
      payload['trayImageFileName'] = trayImageFileName.path;
      payload['publisherWebsite'] = publisherWebsite;
      payload['privacyPolicyWebsite'] = privacyPolicyWebsite;
      payload['licenseAgreementWebsite'] = licenseAgreementWebsite;
      payload['imageDataVersion'] = imageDataVersion;
      payload['stickers'] = _stickers;
      payload['animatedStickerPack'] = animatedStickerPack;
      await _channel.invokeMethod('sendToWhatsApp', payload);
    } on PlatformException catch (e) {
      switch (e.code.toUpperCase()) {
        case WhatsappStickersFileNotFoundException.code:
          throw WhatsappStickersFileNotFoundException(e.message);
        case WhatsappStickersNumOutsideAllowableRangeException.code:
          throw WhatsappStickersNumOutsideAllowableRangeException(e.message);
        case WhatsappStickersUnsupportedImageFormatException.code:
          throw WhatsappStickersUnsupportedImageFormatException(e.message);
        case WhatsappStickersImageTooBigException.code:
          throw WhatsappStickersImageTooBigException(e.message);
        case WhatsappStickersIncorrectImageSizeException.code:
          throw WhatsappStickersIncorrectImageSizeException(e.message);
        case WhatsappStickersAnimatedImagesNotSupportedException.code:
          throw WhatsappStickersAnimatedImagesNotSupportedException(e.message);
        case WhatsappStickersTooManyEmojisException.code:
          throw WhatsappStickersTooManyEmojisException(e.message);
        case WhatsappStickersEmptyStringException.code:
          throw WhatsappStickersEmptyStringException(e.message);
        case WhatsappStickersStringTooLongException.code:
          throw WhatsappStickersStringTooLongException(e.message);
        case WhatsappStickersAlreadyAddedException.code:
          throw WhatsappStickersAlreadyAddedException(e.message);
        case WhatsappStickersCancelledException.code:
          throw WhatsappStickersCancelledException(e.message);
        case WhatsappStickersRejectedException.code:
          throw WhatsappStickersRejectedException(e.message);
        case WhatsappStickersNotInstalledException.code:
          throw WhatsappStickersNotInstalledException(e.message);
        default:
          rethrow;
      }
    }
  }
}

class WhatsappStickerImage {
  static const _assetScheme = 'assets://';
  static const _fileScheme = 'file://';

  final String path;

  WhatsappStickerImage._internal(this.path);

  factory WhatsappStickerImage.fromAsset(String asset) {
    return WhatsappStickerImage._internal('$_assetScheme$asset');
  }

  factory WhatsappStickerImage.fromFile(String file) {
    return WhatsappStickerImage._internal('$_fileScheme$file');
  }
}
