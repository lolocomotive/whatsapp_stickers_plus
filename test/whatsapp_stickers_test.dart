import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:whatsapp_stickers_plus/exceptions.dart';
import 'package:whatsapp_stickers_plus/whatsapp_stickers.dart';

Uint8List asset(String name) => File('example/assets/$name').readAsBytesSync();

List<int> uint24(int v) => [v & 0xff, v >> 8 & 0xff, v >> 16 & 0xff];

List<int> chunk(String tag, List<int> data) => [
      ...tag.codeUnits,
      ...(ByteData(4)..setUint32(0, data.length, Endian.little)).buffer.asUint8List(),
      ...data,
      if (data.length.isOdd) 0,
    ];

Uint8List webp(List<int> chunks) => Uint8List.fromList(chunk('RIFF', ['WEBP'.codeUnits, chunks].expand((e) => e).toList()));

/// An animation repeating a transparent lossless image of [side] pixels.
Uint8List animation(List<int> durations, {int side = 512}) {
  // Header, size and alpha flag, then single symbol Huffman codes of a transparent pixel.
  final bits = (side - 1) | (side - 1) << 14 | 1 << 28;
  final header = (ByteData(4)..setUint32(0, bits, Endian.little)).buffer.asUint8List();
  final image = chunk('VP8L', [0x2f, ...header, 0x88, 0x88, 0x08, 0, 0, 0, 0, 0]);
  return webp([
    ...chunk('VP8X', [0x12, 0, 0, 0, ...uint24(side - 1), ...uint24(side - 1)]),
    ...chunk('ANIM', [0, 0, 0, 0, 0, 0]),
    for (final duration in durations)
      ...chunk('ANMF', [
        ...uint24(0),
        ...uint24(0),
        ...uint24(side - 1),
        ...uint24(side - 1),
        ...uint24(duration),
        0,
        ...image,
      ]),
  ]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<List<StickerPackIssueType>> check(Uint8List? bytes, {bool animated = false, List<String> emojis = const []}) async =>
      (await validateSticker(bytes, animated: animated, emojis: emojis)).map((issue) => issue.type).toList();

  group('stickers', () {
    test('valid', () async {
      expect(await check(asset('01_Cuppy_smile.webp'), emojis: ['a', 'b', 'c']), isEmpty);
      expect(await check(animation([5000, 5000]), animated: true), isEmpty);
      expect(await check(animation([8, 8]), animated: true), isEmpty);
    });

    test('have the right type', () async {
      expect(await check(animation([100, 100])), [StickerPackIssueType.stickerAnimated]);
      expect(await check(asset('01_Cuppy_smile.webp'), animated: true), [StickerPackIssueType.stickerNotAnimated]);
      expect(await check(animation([100]), animated: true), [StickerPackIssueType.stickerNotAnimated]);
    });

    test('have the right durations', () async {
      expect(await check(animation([7, 100]), animated: true), [StickerPackIssueType.stickerFrameTooShort]);
      expect(await check(animation([5000, 5001]), animated: true), [StickerPackIssueType.stickerAnimationTooLong]);
    });

    test('have the right dimensions', () async {
      expect(await check(animation([100, 100], side: 256), animated: true), [StickerPackIssueType.stickerWrongDimensions]);
    });

    test('are limited in size, rounded down to whole KiB', () async {
      final sticker = asset('01_Cuppy_smile.webp');
      Uint8List padded(int size) => Uint8List(size)..setAll(0, sticker);
      expect(await check(padded(101 * 1024 - 1)), isEmpty);
      expect(await check(padded(101 * 1024)), [StickerPackIssueType.stickerTooLarge]);
    });

    test('are limited to 3 emojis', () async {
      expect(await check(asset('01_Cuppy_smile.webp'), emojis: ['a', 'b', 'c', 'd']), [StickerPackIssueType.tooManyEmojis]);
    });

    test('are readable', () async {
      final sticker = asset('01_Cuppy_smile.webp');
      expect(await check(null), [StickerPackIssueType.stickerNotFound]);
      expect(await check(Uint8List(0)), [StickerPackIssueType.stickerNotFound]);
      expect(await check(asset('tray_Cuppy.png')), [StickerPackIssueType.stickerNotWebp]);
      expect(await check(Uint8List.sublistView(sticker, 0, sticker.length ~/ 2)), [StickerPackIssueType.stickerCorrupted]);
    });
  });

  group('packs', () {
    WhatsappStickers pack({String name = 'name', String tray = 'tray_Cuppy.png', String id = 'id', int stickers = 3}) {
      final pack = WhatsappStickers(
        identifier: id,
        name: name,
        publisher: 'publisher',
        trayImageFileName: WhatsappStickerImage.fromFile('example/assets/$tray'),
        publisherWebsite: 'not a url, which WhatsApp ignores',
      );
      for (var i = 0; i < stickers; i++) {
        pack.addSticker(WhatsappStickerImage.fromFile('example/assets/01_Cuppy_smile.webp'), []);
      }
      return pack;
    }

    Future<List<StickerPackIssueType>> issues(WhatsappStickers pack) async =>
        (await pack.validate()).map((issue) => issue.type).toList();

    test('valid', () async {
      expect(await issues(pack(stickers: 1)), isEmpty);
      expect(await issues(pack(stickers: 30)), isEmpty);
    });

    test('report every issue', () async {
      expect(await issues(pack(name: 'a' * 129, id: 'a..b', stickers: 0, tray: 'missing.png')), [
        StickerPackIssueType.invalidIdentifier,
        StickerPackIssueType.nameTooLong,
        StickerPackIssueType.tooFewStickers,
        StickerPackIssueType.trayNotFound,
      ]);
      expect(await issues(pack(name: '', stickers: 31)), [
        StickerPackIssueType.emptyName,
        StickerPackIssueType.tooManyStickers,
      ]);
    });

    test("aren't sent when invalid", () async {
      await expectLater(pack(stickers: 0).sendToWhatsApp(), throwsA(isA<WhatsappStickersInvalidPackException>()));
    });
  });
}
