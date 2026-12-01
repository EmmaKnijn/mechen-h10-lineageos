package one.knijn.mechenupdater;

import android.content.Context;
import android.os.PowerManager;
import android.os.UpdateEngine;
import android.os.UpdateEngineCallback;

import java.io.File;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/**
 * Applies verified Virtual A/B OTA payloads (payload.bin + payload_properties.txt)
 * via Android's native {@link android.os.UpdateEngine}.
 *
 * Safety properties on MECHEN H10:
 * - super is 4.63 GiB with virtual_ab_device metadata; update_engine writes COW
 *   snapshots to /data and merges into super only after the new slot boots cleanly.
 * - Automatic bootloader + Virtual A/B rollback if the new slot fails to boot.
 * - Rejects payloads if Virtual A/B is disabled, /data headroom is insufficient,
 *   or payload_properties.txt is incomplete or references any forbidden partition.
 */
public final class UpdateEngineInstaller implements UpdateInstaller {

    private UpdateEngine activeEngine;
    private boolean readyForReboot = false;

    @Override
    public String getName() {
        return "Virtual A/B update_engine";
    }

    @Override
    public String checkAvailability(Context context, DeviceInfo deviceInfo) {
        if (!deviceInfo.virtualAbEnabled) {
            return "Virtual A/B (ro.virtual_ab.enabled) is not enabled on this build.";
        }
        long freeBytes = UpdateInstaller.getDataFreeBytes();
        if (freeBytes < MIN_FREE_DATA_BYTES) {
            return String.format(
                    Locale.US,
                    "Insufficient /data free space (%.2f GiB available, need at least 3.00 GiB for Virtual A/B COW).",
                    freeBytes / (1024.0 * 1024.0 * 1024.0));
        }
        return null;
    }

    @Override
    public void install(Context context, InstallRequest request, Callback callback) {
        readyForReboot = false;
        File payloadFile = request.verifiedImageOrPayload;
        if (payloadFile == null || !payloadFile.exists() || payloadFile.length() <= 0L) {
            callback.onError("Verified payload.bin file is missing or empty.");
            return;
        }
        if (request.payloadProperties == null || request.payloadProperties.length == 0) {
            callback.onError("Missing payload_properties.txt headers required by update_engine.");
            return;
        }

        // Safety check: validate required update_engine properties and forbid dangerous partition keys
        String validationError = validateProperties(request.payloadProperties);
        if (validationError != null) {
            callback.onError(validationError);
            return;
        }

        // Ensure payload.bin is readable by update_engine (chmod o+r if in app/cache dir)
        //noinspection ResultOfMethodCallIgnored
        payloadFile.setReadable(true, false);

        String payloadUri = "file://" + payloadFile.getAbsolutePath();
        callback.onLog("Binding to android.os.UpdateEngine...");
        callback.onLog("Payload URI: " + payloadUri + " (" + payloadFile.length() + " bytes)");

        try {
            UpdateEngine engine = new UpdateEngine();
            activeEngine = engine;

            boolean bound =
                    engine.bind(
                            new UpdateEngineCallback() {
                                @Override
                                public void onStatusUpdate(int status, float percent) {
                                    int pct = Math.max(0, Math.min(100, Math.round(percent * 100f)));
                                    String label = statusToString(status);
                                    callback.onProgress(label, pct);
                                    if (status == UpdateEngine.UpdateStatusConstants.UPDATED_NEED_REBOOT) {
                                        readyForReboot = true;
                                        callback.onReadyToReboot(
                                                "Virtual A/B OTA staged cleanly. Reboot to switch slots.");
                                    }
                                }

                                @Override
                                public void onPayloadApplicationComplete(int errorCode) {
                                    if (errorCode == UpdateEngine.ErrorCodeConstants.SUCCESS) {
                                        readyForReboot = true;
                                        callback.onLog("update_engine completed with SUCCESS.");
                                        callback.onReadyToReboot(
                                                "Virtual A/B OTA complete. Tap Reboot to boot the new build.");
                                    } else {
                                        callback.onError(
                                                "update_engine failed with error code "
                                                        + errorCode
                                                        + " ("
                                                        + errorCodeToString(errorCode)
                                                        + ")");
                                    }
                                }
                            });

            if (!bound) {
                callback.onError("Failed to bind to UpdateEngine service (check SELinux / privapp permissions).");
                return;
            }

            callback.onLog("Invoking applyPayload() via Virtual A/B...");
            engine.applyPayload(payloadUri, 0L, payloadFile.length(), request.payloadProperties);
        } catch (SecurityException se) {
            callback.onError("Permission denied calling UpdateEngine: " + se.getMessage());
        } catch (Exception e) {
            callback.onError("UpdateEngine error: " + e.getMessage());
        }
    }

    public boolean isReadyForReboot() {
        return readyForReboot;
    }

    public void rebootToApply(Context context) {
        if (!readyForReboot) {
            throw new IllegalStateException("No completed OTA ready for reboot.");
        }
        PowerManager pm = context.getSystemService(PowerManager.class);
        if (pm != null) {
            pm.reboot(null);
        }
    }

    /**
     * Parses raw payload_properties.txt text into the key=value array expected by UpdateEngine.
     */
    public static String[] parsePayloadProperties(String text) {
        if (text == null) {
            return new String[0];
        }
        List<String> lines = new ArrayList<>();
        for (String raw : text.split("\\r?\\n")) {
            String trimmed = raw.trim();
            if (!trimmed.isEmpty() && !trimmed.startsWith("#") && trimmed.contains("=")) {
                lines.add(trimmed);
            }
        }
        return lines.toArray(new String[0]);
    }

    private static String validateProperties(String[] props) {
        boolean hasFileHash = false;
        boolean hasFileSize = false;
        boolean hasMetaHash = false;
        boolean hasMetaSize = false;

        for (String prop : props) {
            String lower = prop.toLowerCase(Locale.US);
            for (String forbidden : FORBIDDEN_PARTITIONS) {
                if (lower.contains(forbidden)) {
                    return "SAFETY ABORT: payload properties reference forbidden partition '"
                            + forbidden
                            + "'.";
                }
            }
            if (prop.startsWith("FILE_HASH=")) hasFileHash = true;
            if (prop.startsWith("FILE_SIZE=")) hasFileSize = true;
            if (prop.startsWith("METADATA_HASH=")) hasMetaHash = true;
            if (prop.startsWith("METADATA_SIZE=")) hasMetaSize = true;
        }

        if (!hasFileHash || !hasFileSize || !hasMetaHash || !hasMetaSize) {
            return "Invalid payload_properties.txt: missing FILE_HASH/FILE_SIZE/METADATA_HASH/METADATA_SIZE.";
        }
        return null;
    }

    private static String statusToString(int status) {
        switch (status) {
            case UpdateEngine.UpdateStatusConstants.IDLE:
                return "Idle";
            case UpdateEngine.UpdateStatusConstants.CHECKING_FOR_UPDATE:
                return "Checking";
            case UpdateEngine.UpdateStatusConstants.UPDATE_AVAILABLE:
                return "Update available";
            case UpdateEngine.UpdateStatusConstants.DOWNLOADING:
                return "Applying Virtual A/B payload";
            case UpdateEngine.UpdateStatusConstants.VERIFYING:
                return "Verifying payload";
            case UpdateEngine.UpdateStatusConstants.FINALIZING:
                return "Finalizing Virtual A/B snapshot";
            case UpdateEngine.UpdateStatusConstants.UPDATED_NEED_REBOOT:
                return "Ready to reboot";
            case UpdateEngine.UpdateStatusConstants.REPORTING_ERROR_EVENT:
                return "Reporting error";
            case UpdateEngine.UpdateStatusConstants.ATTEMPTING_ROLLBACK:
                return "Rolling back";
            default:
                return "Status " + status;
        }
    }

    private static String errorCodeToString(int code) {
        switch (code) {
            case UpdateEngine.ErrorCodeConstants.SUCCESS:
                return "SUCCESS";
            case UpdateEngine.ErrorCodeConstants.ERROR:
                return "GENERIC_ERROR";
            case UpdateEngine.ErrorCodeConstants.FILESYSTEM_COPIER_ERROR:
                return "FILESYSTEM_COPIER_ERROR";
            case UpdateEngine.ErrorCodeConstants.POST_INSTALL_RUNNER_ERROR:
                return "POST_INSTALL_RUNNER_ERROR";
            case UpdateEngine.ErrorCodeConstants.PAYLOAD_MISMATCHED_TYPE_ERROR:
                return "PAYLOAD_MISMATCHED_TYPE_ERROR";
            case UpdateEngine.ErrorCodeConstants.INSTALL_DEVICE_OPEN_ERROR:
                return "INSTALL_DEVICE_OPEN_ERROR";
            case UpdateEngine.ErrorCodeConstants.KERNEL_DEVICE_OPEN_ERROR:
                return "KERNEL_DEVICE_OPEN_ERROR";
            case UpdateEngine.ErrorCodeConstants.DOWNLOAD_TRANSFER_ERROR:
                return "DOWNLOAD_TRANSFER_ERROR";
            case UpdateEngine.ErrorCodeConstants.PAYLOAD_HASH_MISMATCH_ERROR:
                return "PAYLOAD_HASH_MISMATCH_ERROR";
            case UpdateEngine.ErrorCodeConstants.PAYLOAD_SIZE_MISMATCH_ERROR:
                return "PAYLOAD_SIZE_MISMATCH_ERROR";
            case UpdateEngine.ErrorCodeConstants.DOWNLOAD_PAYLOAD_VERIFICATION_ERROR:
                return "DOWNLOAD_PAYLOAD_VERIFICATION_ERROR";
            case UpdateEngine.ErrorCodeConstants.NOT_ENOUGH_SPACE:
                return "NOT_ENOUGH_SPACE";
            default:
                return "CODE_" + code;
        }
    }
}
