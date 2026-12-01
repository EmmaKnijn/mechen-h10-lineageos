package one.knijn.mechenupdater;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Queries GitHub Releases for EmmaKnijn/mechen-h10-lineageos, filters by the device's
 * LineageOS major.minor branch (e.g. "23.2"), and parses SHA256SUMS + installable assets.
 */
public final class GitHubReleaseClient {

    public static final String RELEASES_API_URL =
            "https://api.github.com/repos/EmmaKnijn/mechen-h10-lineageos/releases?per_page=15";

    private static final String USER_AGENT = "MechenUpdater/1.0 (MECHEN-H10; LineageOS)";
    private static final int CONNECT_TIMEOUT_MS = 15_000;
    private static final int READ_TIMEOUT_MS = 20_000;

    private static final Pattern DATE_PATTERN = Pattern.compile("(20\\d{6})");
    private static final Pattern SHA256_LINE_PATTERN =
            Pattern.compile("^([0-9a-fA-F]{64})\\s+\\*?(.+)$");

    /**
     * Fetches releases from GitHub and returns the latest non-draft release matching
     * {@code targetBranch} (e.g. "23.2"), or null if none match.
     */
    public ReleaseInfo fetchLatestReleaseForBranch(String targetBranch)
            throws IOException, JSONException {
        String body = httpGetText(RELEASES_API_URL, "application/vnd.github+json");
        JSONArray releases = new JSONArray(body);

        for (int i = 0; i < releases.length(); i++) {
            JSONObject obj = releases.getJSONObject(i);
            if (obj.optBoolean("draft", false)) {
                continue;
            }
            String tag = obj.optString("tag_name", "");
            if (!matchesBranch(tag, targetBranch)) {
                continue;
            }
            return parseRelease(obj, targetBranch);
        }
        return null;
    }

    static boolean matchesBranch(String tagName, String targetBranch) {
        if (tagName == null || targetBranch == null || targetBranch.isEmpty()) {
            return false;
        }
        String lowerTag = tagName.toLowerCase(Locale.US);
        String lowerBranch = targetBranch.toLowerCase(Locale.US);
        return lowerTag.startsWith("lineage-" + lowerBranch)
                || lowerTag.startsWith("v" + lowerBranch)
                || lowerTag.contains("-" + lowerBranch + "-")
                || lowerTag.equals(lowerBranch);
    }

    private ReleaseInfo parseRelease(JSONObject obj, String targetBranch)
            throws IOException, JSONException {
        String tagName = obj.optString("tag_name", "");
        String title = obj.optString("name", tagName);
        if (title.isEmpty()) {
            title = tagName;
        }
        String publishedAt = obj.optString("published_at", "");
        String notes = obj.optString("body", "").trim();
        boolean prerelease = obj.optBoolean("prerelease", false);
        String buildDate = extractDate(tagName, publishedAt);

        JSONArray rawAssets = obj.optJSONArray("assets");
        List<ReleaseInfo.Asset> assets = new ArrayList<>();
        ReleaseInfo.Asset sha256Asset = null;
        ReleaseInfo.Asset payloadAsset = null;
        ReleaseInfo.Asset payloadPropsAsset = null;
        ReleaseInfo.Asset dsuAsset = null;
        ReleaseInfo.Asset superAsset = null;

        if (rawAssets != null) {
            for (int i = 0; i < rawAssets.length(); i++) {
                JSONObject a = rawAssets.getJSONObject(i);
                String name = a.optString("name", "");
                String url = a.optString("browser_download_url", "");
                long size = a.optLong("size", -1L);
                String contentType = a.optString("content_type", "");
                if (name.isEmpty() || !url.startsWith("https://")) {
                    continue;
                }
                ReleaseInfo.Asset asset = new ReleaseInfo.Asset(name, url, size, contentType);
                assets.add(asset);

                String lower = name.toLowerCase(Locale.US);
                if (lower.equals("sha256sums") || lower.equals("sha256sums.txt")) {
                    sha256Asset = asset;
                } else if (lower.equals("payload.bin") || lower.endsWith("-payload.bin")) {
                    payloadAsset = asset;
                } else if (lower.equals("payload_properties.txt")
                        || lower.endsWith("-payload_properties.txt")) {
                    payloadPropsAsset = asset;
                } else if (lower.startsWith("super_lineage") && lower.endsWith(".img")) {
                    superAsset = asset;
                } else if (isDsuSystemImage(lower, targetBranch)) {
                    // Prefer compressed .img.gz over raw .img for DSU downloads
                    if (dsuAsset == null || lower.endsWith(".img.gz")) {
                        dsuAsset = asset;
                    }
                }
            }
        }

        Map<String, String> sha256Map = new HashMap<>();
        if (sha256Asset != null) {
            String sumsText = httpGetText(sha256Asset.downloadUrl, "text/plain");
            parseSha256Sums(sumsText, sha256Map);
        } else {
            // Fallback: check individual *.sha256 sidecar files if SHA256SUMS is absent
            for (ReleaseInfo.Asset asset : assets) {
                if (asset.name.toLowerCase(Locale.US).endsWith(".sha256")) {
                    String sidecar = httpGetText(asset.downloadUrl, "text/plain");
                    parseSha256Sums(sidecar, sha256Map);
                }
            }
        }

        return new ReleaseInfo(
                tagName,
                title,
                buildDate,
                publishedAt,
                notes,
                prerelease,
                assets,
                sha256Asset,
                payloadAsset,
                payloadPropsAsset,
                dsuAsset,
                superAsset,
                sha256Map);
    }

    private static boolean isDsuSystemImage(String lowerName, String targetBranch) {
        if (lowerName.startsWith("vbmeta") || lowerName.startsWith("super_")) {
            return false;
        }
        boolean isSystemName =
                lowerName.startsWith("lineage-" + targetBranch.toLowerCase(Locale.US))
                        || lowerName.startsWith("system");
        boolean isSupportedExt =
                lowerName.endsWith(".img.gz")
                        || lowerName.endsWith(".img.xz")
                        || lowerName.endsWith(".img");
        return isSystemName && isSupportedExt;
    }

    static void parseSha256Sums(String text, Map<String, String> outMap) {
        if (text == null) {
            return;
        }
        String[] lines = text.split("\\r?\\n");
        for (String rawLine : lines) {
            String line = rawLine.trim();
            if (line.isEmpty() || line.startsWith("#")) {
                continue;
            }
            Matcher m = SHA256_LINE_PATTERN.matcher(line);
            if (m.matches()) {
                String hash = m.group(1).toLowerCase(Locale.US);
                String filename = m.group(2).trim();
                // Strip leading "./" if present
                if (filename.startsWith("./")) {
                    filename = filename.substring(2);
                }
                int slash = filename.lastIndexOf('/');
                if (slash >= 0) {
                    filename = filename.substring(slash + 1);
                }
                outMap.put(filename, hash);
            }
        }
    }

    private static String extractDate(String tagName, String publishedAt) {
        Matcher m = DATE_PATTERN.matcher(tagName);
        if (m.find()) {
            return m.group(1);
        }
        if (publishedAt != null && publishedAt.length() >= 10) {
            String compact = publishedAt.substring(0, 10).replace("-", "");
            if (DATE_PATTERN.matcher(compact).matches()) {
                return compact;
            }
        }
        return "00000000";
    }

    public String httpGetText(String urlString, String acceptHeader) throws IOException {
        if (!urlString.startsWith("https://")) {
            throw new IOException("Refusing non-HTTPS URL: " + urlString);
        }
        HttpURLConnection conn = (HttpURLConnection) new URL(urlString).openConnection();
        conn.setInstanceFollowRedirects(true);
        conn.setConnectTimeout(CONNECT_TIMEOUT_MS);
        conn.setReadTimeout(READ_TIMEOUT_MS);
        conn.setRequestProperty("User-Agent", USER_AGENT);
        if (acceptHeader != null) {
            conn.setRequestProperty("Accept", acceptHeader);
        }
        try {
            int code = conn.getResponseCode();
            if (code < 200 || code >= 300) {
                throw new IOException("HTTP " + code + " fetching " + urlString);
            }
            try (InputStream is = conn.getInputStream();
                    BufferedReader reader =
                            new BufferedReader(new InputStreamReader(is, StandardCharsets.UTF_8))) {
                StringBuilder sb = new StringBuilder();
                String line;
                while ((line = reader.readLine()) != null) {
                    sb.append(line).append('\n');
                }
                return sb.toString();
            }
        } finally {
            conn.disconnect();
        }
    }
}
