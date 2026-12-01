package one.knijn.mechenupdater;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Locale;
import java.util.concurrent.CancellationException;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * Streaming HTTPS downloader with HTTP Range resume, cancellation, progress reporting,
 * and mandatory SHA-256 verification before returning a verified artifact.
 */
public final class UpdateDownloader {

    public interface ProgressListener {
        void onDownloadProgress(long downloadedBytes, long totalBytes);
        void onVerifying(String filename);
    }

    private static final String USER_AGENT = "MechenUpdater/1.0 (MECHEN-H10; LineageOS)";
    private static final int CONNECT_TIMEOUT_MS = 20_000;
    private static final int READ_TIMEOUT_MS = 30_000;
    private static final int BUFFER_SIZE = 64 * 1024;

    private final AtomicBoolean cancelled = new AtomicBoolean(false);

    public void cancel() {
        cancelled.set(true);
    }

    public void resetCancel() {
        cancelled.set(false);
    }

    public boolean isCancelled() {
        return cancelled.get();
    }

    /**
     * Downloads {@code asset} into {@code destDir}, resuming partial downloads if supported,
     * and strictly verifies its SHA-256 against {@code expectedSha256Hex}.
     *
     * @throws SecurityException if {@code expectedSha256Hex} is missing or does not match.
     */
    public File downloadAndVerify(
            ReleaseInfo.Asset asset,
            File destDir,
            String expectedSha256Hex,
            ProgressListener listener)
            throws IOException {
        if (expectedSha256Hex == null || expectedSha256Hex.length() != 64) {
            throw new SecurityException(
                    "Refusing unverified download: missing SHA-256 digest for " + asset.name);
        }
        if (!asset.downloadUrl.startsWith("https://")) {
            throw new SecurityException("Refusing non-HTTPS asset URL: " + asset.downloadUrl);
        }
        if (!destDir.exists() && !destDir.mkdirs()) {
            throw new IOException("Unable to create download directory: " + destDir);
        }

        File finalFile = new File(destDir, asset.name);
        if (finalFile.exists() && finalFile.isFile()) {
            if (listener != null) {
                listener.onVerifying(asset.name);
            }
            if (matchesSha256(finalFile, expectedSha256Hex)) {
                return finalFile;
            }
            // Existing file is stale or corrupt; remove it and re-download
            //noinspection ResultOfMethodCallIgnored
            finalFile.delete();
        }

        File partFile = new File(destDir, asset.name + ".part");
        long existingBytes = partFile.exists() ? partFile.length() : 0L;

        HttpURLConnection conn = openWithRedirects(asset.downloadUrl, existingBytes);
        try {
            int code = conn.getResponseCode();
            boolean append;
            long totalBytes;

            if (code == HttpURLConnection.HTTP_PARTIAL && existingBytes > 0L) {
                append = true;
                long remaining = conn.getContentLengthLong();
                totalBytes = remaining > 0 ? (existingBytes + remaining) : asset.sizeBytes;
            } else if (code == HttpURLConnection.HTTP_OK) {
                append = false;
                existingBytes = 0L;
                long contentLen = conn.getContentLengthLong();
                totalBytes = contentLen > 0 ? contentLen : asset.sizeBytes;
            } else if (code == 416 && existingBytes > 0L) {
                // Range not satisfiable; restart clean
                conn.disconnect();
                //noinspection ResultOfMethodCallIgnored
                partFile.delete();
                existingBytes = 0L;
                conn = openWithRedirects(asset.downloadUrl, 0L);
                if (conn.getResponseCode() != HttpURLConnection.HTTP_OK) {
                    throw new IOException("HTTP " + conn.getResponseCode() + " downloading " + asset.name);
                }
                append = false;
                long contentLen = conn.getContentLengthLong();
                totalBytes = contentLen > 0 ? contentLen : asset.sizeBytes;
            } else {
                throw new IOException("HTTP " + code + " downloading " + asset.name);
            }

            long downloaded = existingBytes;
            long lastNotifyMs = 0L;

            try (InputStream in = conn.getInputStream();
                    OutputStream out = new FileOutputStream(partFile, append)) {
                byte[] buf = new byte[BUFFER_SIZE];
                int read;
                while ((read = in.read(buf)) != -1) {
                    if (cancelled.get()) {
                        throw new CancellationException("Download cancelled by user");
                    }
                    out.write(buf, 0, read);
                    downloaded += read;

                    long now = System.currentTimeMillis();
                    if (listener != null && (now - lastNotifyMs >= 200 || downloaded == totalBytes)) {
                        listener.onDownloadProgress(downloaded, totalBytes);
                        lastNotifyMs = now;
                    }
                }
                out.flush();
            }
        } finally {
            conn.disconnect();
        }

        if (cancelled.get()) {
            throw new CancellationException("Download cancelled by user");
        }

        if (listener != null) {
            listener.onVerifying(asset.name);
        }

        String actualHash = computeSha256(partFile);
        if (!actualHash.equalsIgnoreCase(expectedSha256Hex)) {
            //noinspection ResultOfMethodCallIgnored
            partFile.delete();
            throw new SecurityException(
                    "SHA-256 mismatch for "
                            + asset.name
                            + "!\nExpected: "
                            + expectedSha256Hex
                            + "\nActual:   "
                            + actualHash);
        }

        if (finalFile.exists() && !finalFile.delete()) {
            throw new IOException("Failed to replace existing file: " + finalFile);
        }
        if (!partFile.renameTo(finalFile)) {
            throw new IOException("Failed to finalize verified file: " + finalFile);
        }
        return finalFile;
    }

    /**
     * Copies a verified file into an export directory (e.g. Downloads/MechenUpdater) for fastboot.
     */
    public File copyToExportDir(File verifiedFile, File exportDir) throws IOException {
        if (!exportDir.exists() && !exportDir.mkdirs()) {
            throw new IOException("Cannot create export directory: " + exportDir);
        }
        File target = new File(exportDir, verifiedFile.getName());
        if (target.getCanonicalPath().equals(verifiedFile.getCanonicalPath())) {
            return target;
        }
        try (InputStream in = new FileInputStream(verifiedFile);
                OutputStream out = new FileOutputStream(target)) {
            byte[] buf = new byte[BUFFER_SIZE];
            int read;
            while ((read = in.read(buf)) != -1) {
                if (cancelled.get()) {
                    throw new CancellationException("Export cancelled by user");
                }
                out.write(buf, 0, read);
            }
            out.flush();
        }
        return target;
    }

    private static HttpURLConnection openWithRedirects(String urlString, long rangeStart)
            throws IOException {
        String currentUrl = urlString;
        for (int hops = 0; hops < 6; hops++) {
            if (!currentUrl.startsWith("https://")) {
                throw new IOException("Redirected to non-HTTPS URL: " + currentUrl);
            }
            HttpURLConnection conn = (HttpURLConnection) new URL(currentUrl).openConnection();
            conn.setInstanceFollowRedirects(false);
            conn.setConnectTimeout(CONNECT_TIMEOUT_MS);
            conn.setReadTimeout(READ_TIMEOUT_MS);
            conn.setRequestProperty("User-Agent", USER_AGENT);
            if (rangeStart > 0L) {
                conn.setRequestProperty("Range", "bytes=" + rangeStart + "-");
            }
            int code = conn.getResponseCode();
            if (code == HttpURLConnection.HTTP_MOVED_PERM
                    || code == HttpURLConnection.HTTP_MOVED_TEMP
                    || code == HttpURLConnection.HTTP_SEE_OTHER
                    || code == 307
                    || code == 308) {
                String location = conn.getHeaderField("Location");
                conn.disconnect();
                if (location == null || location.isEmpty()) {
                    throw new IOException("Redirect without Location header");
                }
                currentUrl = location;
                continue;
            }
            return conn;
        }
        throw new IOException("Too many redirects downloading " + urlString);
    }

    public static boolean matchesSha256(File file, String expectedHex) throws IOException {
        return computeSha256(file).equalsIgnoreCase(expectedHex);
    }

    public static String computeSha256(File file) throws IOException {
        MessageDigest digest;
        try {
            digest = MessageDigest.getInstance("SHA-256");
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException("SHA-256 unavailable", e);
        }
        try (InputStream in = new FileInputStream(file)) {
            byte[] buf = new byte[BUFFER_SIZE];
            int read;
            while ((read = in.read(buf)) != -1) {
                digest.update(buf, 0, read);
            }
        }
        byte[] hash = digest.digest();
        StringBuilder sb = new StringBuilder(hash.length * 2);
        for (byte b : hash) {
            sb.append(String.format(Locale.US, "%02x", b & 0xff));
        }
        return sb.toString();
    }
}
