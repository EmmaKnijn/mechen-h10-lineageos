package one.knijn.mechenupdater;

import android.content.Context;
import android.os.StatFs;

import java.io.File;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashSet;
import java.util.Set;

/**
 * Common interface and safety guardrails for on-device update installers.
 *
 * CRITICAL SAFETY INVARIANT:
 * Never touch preloader, lk, tee, nvram, or nvdata. All on-device installs must go
 * through Virtual A/B update_engine or DynamicSystemInstallationService (DSU).
 */
public interface UpdateInstaller {

    /**
     * Partitions that must NEVER be modified by any OTA package or updater code.
     */
    Set<String> FORBIDDEN_PARTITIONS =
            Collections.unmodifiableSet(
                    new HashSet<>(
                            Arrays.asList(
                                    "preloader",
                                    "preloader_a",
                                    "preloader_b",
                                    "lk",
                                    "lk_a",
                                    "lk_b",
                                    "lk2",
                                    "tee",
                                    "tee1",
                                    "tee2",
                                    "tee_a",
                                    "tee_b",
                                    "nvram",
                                    "nvdata",
                                    "proinfo",
                                    "protect1",
                                    "protect2",
                                    "seccfg",
                                    "efuse")));

    /**
     * Minimum free headroom required on /data before launching Virtual A/B COW or DSU.
     */
    long MIN_FREE_DATA_BYTES = 3L * 1024L * 1024L * 1024L; // 3.0 GiB

    interface Callback {
        void onLog(String message);
        void onProgress(String stage, int percent);
        void onReadyToReboot(String summary);
        void onError(String message);
    }

    final class InstallRequest {
        public final File verifiedImageOrPayload;
        public final String[] payloadProperties; // non-null for UpdateEngineInstaller

        public InstallRequest(File verifiedImageOrPayload, String[] payloadProperties) {
            this.verifiedImageOrPayload = verifiedImageOrPayload;
            this.payloadProperties = payloadProperties;
        }
    }

    /** Human-readable backend name. */
    String getName();

    /** Returns null if supported on this device, or a human-readable reason if unavailable. */
    String checkAvailability(Context context, DeviceInfo deviceInfo);

    /** Applies the verified artifact asynchronously and reports status to {@code callback}. */
    void install(Context context, InstallRequest request, Callback callback);

    /** Checks available free bytes on /data. */
    static long getDataFreeBytes() {
        StatFs stat = new StatFs("/data");
        return stat.getAvailableBytes();
    }
}
