package dev.applicazza.flutter.plugins.whatsapp_stickers_plus;

import android.content.Context;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStreamWriter;
import java.io.Writer;
import java.util.ArrayList;
import java.util.Collection;
import java.util.List;
import java.util.Map;

import io.flutter.plugin.common.MethodCall;
import io.flutter.util.PathUtils;

public class ConfigFileManager {

    public static final String CONTENT_FILE_NAME = "sticker_packs.json";

    static List<StickerPack> getStickerPacks(Context context) {
        List<StickerPack> stickerPackList;
        File file = new File(getConfigFilePath(context));
        if (!file.exists()) {
            return new ArrayList<StickerPack>();
        }
        try (InputStream contentsInputStream = new FileInputStream(file)) {
            stickerPackList = ContentFileParser.parseStickerPacks(contentsInputStream);
        } catch (IOException | IllegalStateException e) {
            throw new RuntimeException("config file has some issues hahaha: " + e.getMessage(), e);
        }
        return stickerPackList;
    }

    static StickerPack fromMethodCall(Context context, MethodCall call) {
        String identifier = call.argument("identifier");
        String name = call.argument("name");
        String publisher = call.argument("publisher");
        String trayImageFileName = call.argument("trayImageFileName");
        trayImageFileName = getFileName(trayImageFileName);
        String publisherWebsite = call.argument("publisherWebsite");
        String privacyPolicyWebsite = call.argument("privacyPolicyWebsite");
        String licenseAgreementWebsite = call.argument("licenseAgreementWebsite");
        String imageDataVersion = call.argument("imageDataVersion");
        List<Map<String, Object>> stickers = call.argument("stickers");
        boolean animatedStickerPack = call.argument("animatedStickerPack");
        StickerPack newStickerPack = new StickerPack(identifier, name, publisher, trayImageFileName, "",
                publisherWebsite, privacyPolicyWebsite, licenseAgreementWebsite, imageDataVersion, false, animatedStickerPack);
        List<Sticker> newStickers = new ArrayList<Sticker>();
        assert stickers != null;
        for (Map<String, Object> entry : stickers) {
            String sound = (String) entry.get("sound");
            Sticker s = new Sticker(getFileName((String) entry.get("path")), (List<String>) entry.get("emojis"),
                    sound == null ? null : getFileName(sound));

            newStickers.add(s);
        }
        newStickerPack.setStickers(newStickers);
        String androidPlayStoreLink = call.argument("androidPlayStoreLink");
        newStickerPack.setAndroidPlayStoreLink(androidPlayStoreLink == null ? "" : androidPlayStoreLink);
        newStickerPack.setIosAppStoreLink("");
        return newStickerPack;
    }

    static boolean addNewPack(Context context, StickerPack stickerPack) throws JSONException, InvalidPackException {
        List<StickerPack> stickerPacks = new ArrayList<StickerPack>();
        for (StickerPack s : getStickerPacks(context)) {
            if (!s.identifier.equals(stickerPack.identifier)) {
                // There is only one link for all packs, which is the latest.
                s.setAndroidPlayStoreLink(stickerPack.androidPlayStoreLink);
                stickerPacks.add(s);
            }
        }
        stickerPacks.add(stickerPack);
        return updateConfigFile(context, stickerPacks);
    }

    /**
     * Removes every pack whose identifier isn't in identifiers.
     * Returns whether the config file changed.
     */
    static boolean retainPacks(Context context, Collection<String> identifiers)
            throws JSONException, InvalidPackException {
        List<StickerPack> all = getStickerPacks(context);
        List<StickerPack> kept = new ArrayList<StickerPack>();
        for (StickerPack s : all) {
            if (identifiers.contains(s.identifier)) {
                kept.add(s);
            }
        }
        if (kept.size() == all.size()) return false;
        return updateConfigFile(context, kept);
    }

    /**
     * Removes the pack with the given identifier.
     * Returns whether the config file changed.
     */
    static boolean removePack(Context context, String identifier) throws JSONException, InvalidPackException {
        List<StickerPack> all = getStickerPacks(context);
        List<StickerPack> kept = new ArrayList<StickerPack>();
        for (StickerPack s : all) {
            if (!s.identifier.equals(identifier)) {
                kept.add(s);
            }
        }
        if (kept.size() == all.size()) return false;
        return updateConfigFile(context, kept);
    }

    static String getFileName(String name) {
        if (name.contains("assets://")) {
            name = name.replace("assets://", "");
            name = name.replace("/", "mzn_ad_");
        } else if (name.contains("file://")) {
            name = name.replace("file://", "");
            name = name.replace("/", "mzn_fd_");
        }
        return name;
    }

    static boolean updateConfigFile(Context context, List<StickerPack> stickerPacks)
            throws JSONException, InvalidPackException {
        JSONObject mObj = new JSONObject();
        if (stickerPacks.size() <= 0) {
            mObj.put("android_play_store_link", "");
            mObj.put("ios_app_store_link", "");
        } else {
            mObj.put("android_play_store_link", stickerPacks.get(0).androidPlayStoreLink);
            mObj.put("ios_app_store_link", stickerPacks.get(0).iosAppStoreLink);
        }
        JSONArray _packs = new JSONArray();
        for (StickerPack s : stickerPacks) {
            JSONObject obj = new JSONObject();
            obj.put("identifier", s.identifier);
            obj.put("name", s.name);
            obj.put("publisher", s.publisher);
            obj.put("tray_image_file", getFileName(s.trayImageFile));
            obj.put("image_data_version", s.imageDataVersion);
            obj.put("avoid_cache", s.avoidCache);
            obj.put("animated_sticker_pack", s.animatedStickerPack);
            obj.put("publisher_email", s.publisherEmail);
            obj.put("publisher_website", s.publisherWebsite);
            obj.put("privacy_policy_website", s.privacyPolicyWebsite);
            obj.put("license_agreement_website", s.licenseAgreementWebsite);

            JSONArray stickerList = new JSONArray();
            for (Sticker _sticker : s.getStickers()) {
                JSONObject stickerObj = new JSONObject();
                String stickerFileName = getFileName(_sticker.imageFileName);
                stickerObj.put("image_file", stickerFileName);
                JSONArray _emojies = new JSONArray();
                for (String emoji : _sticker.emojis) {
                    _emojies.put(emoji);
                }
                stickerObj.put("emojis", _emojies);
                // Left out if null
                stickerObj.putOpt("sound_file", _sticker.soundFileName);
                stickerList.put(stickerObj);
            }
            obj.put("stickers", stickerList);
            _packs.put(obj);
        }
        mObj.put("sticker_packs", _packs);
        writeConfigFile(context, mObj.toString());
        return true;
    }

    /**
     * Replaces the config file in one step, WhatsApp may be reading it.
     */
    static void writeConfigFile(Context context, String jsonString) throws InvalidPackException {
        File file = new File(getConfigFilePath(context));
        File temporary = new File(file.getPath() + ".tmp");
        try (Writer writer = new OutputStreamWriter(new FileOutputStream(temporary), "UTF-8")) {
            writer.write(jsonString);
        } catch (IOException e) {
            throw new InvalidPackException(InvalidPackException.FAILED,
                    "Couldn't save the sticker pack: " + e.getMessage());
        }
        if (!temporary.renameTo(file)) {
            throw new InvalidPackException(InvalidPackException.FAILED, "Couldn't save the sticker pack");
        }
    }

    static void generateConfigFile(Context context) throws JSONException, InvalidPackException {
        File file = new File(getConfigFilePath(context));
        if (!file.exists()) {
            // prepare data
            JSONObject mObj = new JSONObject();
            mObj.put("android_play_store_link", "");
            mObj.put("ios_app_store_link", "");
            JSONArray _packs = new JSONArray();
            mObj.put("sticker_packs", _packs);
            // write in file
            writeConfigFile(context, mObj.toString());
        }
    }

    public static String getConfigFilePath(Context context) {
        return PathUtils.getDataDirectory(context) + File.separator + CONTENT_FILE_NAME;
    }
}
