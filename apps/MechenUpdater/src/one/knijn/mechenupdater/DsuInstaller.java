package one.knijn.mechenupdater;

import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;

import java.io.File;
import java.io.IOException;
import java.io.RandomAccessFile;
import java.util.Locale;

/**
 * Installs a verified system image (.img.gz / .img) via Android's built-in
 * Dynamic System Updates ({@code com.android.dynsystem}).
 *
 * Safety properties on MECHEN H10:
 * - Never touches super, vendor_a, boot_a, vbmeta, preloader, lk, tee, nvram, or nvdata.
 * - Allocates the new system image on /data/gsi/dsu/ and boots it atop the active slot.
 * - Single reboot rolls back cleanly to the installed LineageOS in super.
 */
public final class DsuInstaller implements UpdateInstaller {

    private static final String DYNSYSTEM_PKG = "com.android.dynsystem";
    private static final String DYNSYSTEM_ACTIVITY = "com.android.dynsystem.VerificationActivity";
    private static final String ACTION_START_INSTALL = "com.android.dynsystem.ACTION_START_INSTALL";

    private static final String KEY_SYSTEM_SIZE = "KEY_SYSTEM_SIZE";
    private static final String KEY_USERDATA_SIZE = "KEY_USERDATA_SIZE";
    private static final String KEY_ENABLE_WHEN_COMPLETED = "KEY_ENABLE_WHEN_COMPLETED";

    // Default allocations sized for MECHEN H10 (~2.5-3.0 GiB LineageOS ext4 system + 2 GiB DSU userdata)
    private static final long DEFAULT_SYSTEM_SIZE_BYTES = 3_221_225_472L; // 3.0 GiB
    private static final long DEFAULT_USERDATA_SIZE_BYTES = 2_147_483_648L; // 2.0 GiB
    private static final long MIN_SYSTEM_SIZE_BYTES = 1_073_741_824L; // 1.0 GiB
    private static final long MAX_SYSTEM_SIZE_BYTES = 4_294_967_296L; // 4.0 GiB

    @Override
    public String getName() {
        return "Dynamic System Updates (DSU)";
    }

    @Override
    public String checkAvailability(Context context, DeviceInfo deviceInfo) {
        PackageManager pm = context.getPackageManager();
        Intent probe = new Intent(ACTION_START_INSTALL);
        probe.setComponent(new ComponentName(DYNSYSTEM_PKG, DYNSYSTEM_ACTIVITY));
        if (pm.resolveActivity(probe, 0) == null) {
            return "DynamicSystemInstallationService (com.android.dynsystem) is not present on this build.";
        }
        long freeBytes = UpdateInstaller.getDataFreeBytes();
        long required = DEFAULT_SYSTEM_SIZE_BYTES + DEFAULT_USERDATA_SIZE_BYTES;
        if (freeBytes < required) {
            return String.format(
                    Locale.US,
                    "Insufficient /data free space for DSU (%.2f GiB available, need ~5.0 GiB).",
                    freeBytes / (1024.0 * 1024.0 * 1024.0));
        }
        return null;
    }

    @Override
    public void install(Context context, InstallRequest request, Callback callback) {
        File imageFile = request.verifiedImageOrPayload;
        if (imageFile == null || !imageFile.exists() || imageFile.length() <= 0L) {
            callback.onError("Verified system image is missing or empty.");
            return;
        }

        // Make readable by com.android.dynsystem
        //noinspection ResultOfMethodCallIgnored
        imageFile.setReadable(true, false);

        long systemSizeBytes = estimateUncompressedSystemSize(imageFile);
        callback.onLog(
                String.format(
                        Locale.US,
                        "Launching DSU installer for %s (uncompressed size ~%.2f GiB)...",
                        imageFile.getName(),
                        systemSizeBytes / (1024.0 * 1024.0 * 1024.0)));

        Intent intent = new Intent(ACTION_START_INSTALL);
        intent.setComponent(new ComponentName(DYNSYSTEM_PKG, DYNSYSTEM_ACTIVITY));
        intent.setData(Uri.fromFile(imageFile));
        intent.putExtra(KEY_SYSTEM_SIZE, systemSizeBytes);
        intent.putExtra(KEY_USERDATA_SIZE, DEFAULT_USERDATA_SIZE_BYTES);
        intent.putExtra(KEY_ENABLE_WHEN_COMPLETED, true);
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);

        try {
            context.startActivity(intent);
            callback.onProgress("Handed off to Android DSU service", 100);
            callback.onLog(
                    "DSU installation started! Monitor progress in the system notification shade, "
                            + "then tap Restart when DSU finishes. Rebooting again returns to your "
                            + "installed LineageOS safely.");
        } catch (Exception e) {
            callback.onError("Failed to launch DSU installer: " + e.getMessage());
        }
    }

    /**
     * Estimates uncompressed ext4 system image size:
     * - For raw .img: exact file length.
     * - For .img.gz: reads the 32-bit little-endian ISIZE trailer (valid for images < 4 GiB).
     * - Falls back to 3.0 GiB if out of expected bounds.
     */
    static long estimateUncompressedSystemSize(File file) {
        String lower = file.getName().toLowerCase(Locale.US);
        if (lower.endsWith(".img")) {
            return clampSystemSize(file.length());
        }
        if (lower.endsWith(".gz") && file.length() > 18) {
            try (RandomAccessFile raf = new RandomAccessFile(file, "r")) {
                raf.seek(file.length() - 4);
                int b0 = raf.read();
                int b1 = raf.read();
                int b2 = raf.read();
                int b3 = raf.read();
                if (b0 >= 0 && b1 >= 0 && b2 >= 0 && b3 >= 0) {
                    long isize =
                            ((long) b0)
                                    | (((long) b1) << 8)
                                    | (((long) b2) << 16)
                                    | (((long) b3) << 24);
                    if (isize >= MIN_SYSTEM_SIZE_BYTES && isize <= MAX_SYSTEM_SIZE_BYTES) {
                        return isize;
                    }
                }
            } catch (IOException ignored) {
                // Fall back to safe default
            }
        }
        return DEFAULT_SYSTEM_SIZE_BYTES;
    }

    private static long clampSystemSize(long size) {
        if (size < MIN_SYSTEM_SIZE_BYTES || size > MAX_SYSTEM_SIZE_BYTES) {
            return DEFAULT_SYSTEM_SIZE_BYTES;
        }
        return size;
    }
}
