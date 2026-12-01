package one.knijn.mechenupdater;

import java.util.Collections;
import java.util.List;
import java.util.Map;

/**
 * Parsed metadata for a GitHub Release matching the device's LineageOS branch.
 */
public final class ReleaseInfo {

    public static final class Asset {
        public final String name;
        public final String downloadUrl;
        public final long sizeBytes;
        public final String contentType;

        public Asset(String name, String downloadUrl, long sizeBytes, String contentType) {
            this.name = name;
            this.downloadUrl = downloadUrl;
            this.sizeBytes = sizeBytes;
            this.contentType = contentType;
        }
    }

    public final String tagName;
    public final String title;
    public final String buildDateYyyymmdd;
    public final String publishedAt;
    public final String releaseNotes;
    public final boolean prerelease;
    public final List<Asset> assets;

    public final Asset sha256SumsAsset;
    public final Asset payloadAsset;
    public final Asset payloadPropertiesAsset;
    public final Asset dsuSystemAsset;
    public final Asset superImageAsset;

    public final Map<String, String> sha256ByFilename;

    public ReleaseInfo(
            String tagName,
            String title,
            String buildDateYyyymmdd,
            String publishedAt,
            String releaseNotes,
            boolean prerelease,
            List<Asset> assets,
            Asset sha256SumsAsset,
            Asset payloadAsset,
            Asset payloadPropertiesAsset,
            Asset dsuSystemAsset,
            Asset superImageAsset,
            Map<String, String> sha256ByFilename) {
        this.tagName = tagName;
        this.title = title;
        this.buildDateYyyymmdd = buildDateYyyymmdd;
        this.publishedAt = publishedAt;
        this.releaseNotes = releaseNotes;
        this.prerelease = prerelease;
        this.assets = Collections.unmodifiableList(assets);
        this.sha256SumsAsset = sha256SumsAsset;
        this.payloadAsset = payloadAsset;
        this.payloadPropertiesAsset = payloadPropertiesAsset;
        this.dsuSystemAsset = dsuSystemAsset;
        this.superImageAsset = superImageAsset;
        this.sha256ByFilename = Collections.unmodifiableMap(sha256ByFilename);
    }

    public boolean supportsVirtualAbOta() {
        return payloadAsset != null
                && payloadPropertiesAsset != null
                && expectedSha256(payloadAsset.name) != null;
    }

    public boolean supportsDsu() {
        return dsuSystemAsset != null && expectedSha256(dsuSystemAsset.name) != null;
    }

    public boolean supportsFastbootExport() {
        Asset target = preferredFastbootAsset();
        return target != null && expectedSha256(target.name) != null;
    }

    public Asset preferredFastbootAsset() {
        if (superImageAsset != null) {
            return superImageAsset;
        }
        return dsuSystemAsset;
    }

    public String expectedSha256(String filename) {
        if (filename == null) {
            return null;
        }
        return sha256ByFilename.get(filename);
    }
}
