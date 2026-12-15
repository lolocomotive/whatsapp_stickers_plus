## 1.4.0

* Added `androidPlayStoreLink`, the Play Store page of the app WhatsApp links to. It is the same for all packs, so the last one sent wins. Android only.

## 1.3.0

* Stickers can have a sound: `addSticker(image, emojis, sound: WhatsappStickerSound.fromFile(path))`. Android only, iOS ignores it.
* Sounds are checked like WhatsApp does, see `validateSound()` and `SoundInfo`.
* `WhatsappStickers.supportsSounds()` tells whether the installed WhatsApp is recent enough to play them.

## 1.2.0

* Packs are checked against the rules WhatsApp really enforces, including the content of the images, before it is opened. `WhatsappStickers.validate()` returns every problem, and `sendToWhatsApp()` throws them in a `WhatsappStickersInvalidPackException`.
* Rules WhatsApp doesn't have (website URLs, at least one emoji, at least 3 stickers) no longer make a pack invalid.
* Added `WhatsappStickersRejectedException` for packs refused by WhatsApp, and `WhatsappStickersNotInstalledException`.
* An invalid pack is no longer saved, which could break every other pack.
* The app chooser only appears when both WhatsApp and WhatsApp Business are installed.

## 1.1.1

* Overwrite `toString()` for exceptions

## 1.1.0

* Added 2 extra exceptions `WhatsappStickersAlreadyAddedException` and `WhatsappStickersCancelledException`
* Fixed missing else statement handling on Android when cancel prompt

## 1.0.0

* Upgraded dependencies to make sure Android and iOS are up to date.
* Replaced `YYImage` with `SDWebImageWebPCoder` as `YYImage` no longer maintain to support ARM.

## 0.1.0-nullsafety.0

* Null safety has been added.

## 0.0.4

* Possible workaround for "operation couldn't be completed (com.third-party-stickers error 1000)" on iOS.

## 0.0.3

* Android compatibility has been added.

## 0.0.2

* iOS part has been rewritten and is not backward compatible

## 0.0.1

* Added initial support of iOS
