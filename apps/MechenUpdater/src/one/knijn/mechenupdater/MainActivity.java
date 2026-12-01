package one.knijn.mechenupdater;

import android.os.Bundle;
import android.os.Environment;
import android.os.Handler;
import android.os.Looper;
import android.view.View;
import android.widget.TextView;

import androidx.appcompat.app.AppCompatActivity;

import com.google.android.material.button.MaterialButton;
import com.google.android.material.color.DynamicColors;
import com.google.android.material.dialog.MaterialAlertDialogBuilder;
import com.google.android.material.progressindicator.LinearProgressIndicator;

import java.io.File;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;
import java.util.concurrent.CancellationException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Compact Material You (Material 3 + Monet Dynamic Colors + Day/Night) UI
 * tailored for the MECHEN H10 4-inch DAP screen.
 */
public final class MainActivity extends AppCompatActivity {

    private final ExecutorService executor = Executors.newSingleThreadExecutor();
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private final GitHubReleaseClient releaseClient = new GitHubReleaseClient();
    private final UpdateDownloader downloader = new UpdateDownloader();
    private final UpdateEngineInstaller updateEngineInstaller = new UpdateEngineInstaller();
    private final DsuInstaller dsuInstaller = new DsuInstaller();

    private DeviceInfo deviceInfo;
    private ReleaseInfo latestRelease;
    private boolean busy = false;

    private TextView txtDeviceSummary;
    private TextView txtReleaseTitle;
    private TextView txtReleaseMeta;
    private TextView txtReleaseNotes;
    private TextView txtProgressLabel;
    private LinearProgressIndicator progressBar;
    private MaterialButton btnCheckUpdates;
    private MaterialButton btnCancel;
    private MaterialButton btnInstallOta;
    private MaterialButton btnTestDsu;
    private MaterialButton btnExportFastboot;
    private MaterialButton btnReboot;
    private TextView txtStatusLog;

    private final StringBuilder logBuffer = new StringBuilder();
    private final SimpleDateFormat logTimeFmt = new SimpleDateFormat("HH:mm:ss", Locale.US);

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        DynamicColors.applyToActivityIfAvailable(this);
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_main);

        txtDeviceSummary = findViewById(R.id.txt_device_summary);
        txtReleaseTitle = findViewById(R.id.txt_release_title);
        txtReleaseMeta = findViewById(R.id.txt_release_meta);
        txtReleaseNotes = findViewById(R.id.txt_release_notes);
        txtProgressLabel = findViewById(R.id.txt_progress_label);
        progressBar = findViewById(R.id.progress_bar);
        btnCheckUpdates = findViewById(R.id.btn_check_updates);
        btnCancel = findViewById(R.id.btn_cancel);
        btnInstallOta = findViewById(R.id.btn_install_ota);
        btnTestDsu = findViewById(R.id.btn_test_dsu);
        btnExportFastboot = findViewById(R.id.btn_export_fastboot);
        btnReboot = findViewById(R.id.btn_reboot);
        txtStatusLog = findViewById(R.id.txt_status_log);

        deviceInfo = DeviceInfo.current();
        renderDeviceInfo();

        btnCheckUpdates.setOnClickListener(v -> checkForUpdates());
        btnCancel.setOnClickListener(v -> {
            downloader.cancel();
            appendLog("Cancellation requested...");
        });
        btnInstallOta.setOnClickListener(v -> confirmAndStartOta());
        btnTestDsu.setOnClickListener(v -> confirmAndStartDsu());
        btnExportFastboot.setOnClickListener(v -> startFastbootExport());
        btnReboot.setOnClickListener(v -> confirmAndReboot());

        updateButtonStates();
        appendLog("Ready. Branch filter: LineageOS " + deviceInfo.lineageBranch);
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        downloader.cancel();
        executor.shutdownNow();
    }

    private void renderDeviceInfo() {
        String vabStatus = deviceInfo.virtualAbEnabled ? "Virtual A/B ON" : "Virtual A/B OFF";
        String summary =
                String.format(
                        Locale.US,
                        "%s  •  Android %s (SDK %d)\nLineageOS %s\nSlot %s  •  %s",
                        deviceInfo.model,
                        deviceInfo.androidRelease,
                        deviceInfo.sdkInt,
                        deviceInfo.lineageVersion,
                        deviceInfo.slotSuffix,
                        vabStatus);
        txtDeviceSummary.setText(summary);
    }

    private void checkForUpdates() {
        if (busy) return;
        setBusy(true, getString(R.string.status_checking));
        setIndeterminateProgress(true);
        appendLog("Querying GitHub Releases for branch " + deviceInfo.lineageBranch + "...");

        executor.execute(
                () -> {
                    try {
                        ReleaseInfo rel =
                                releaseClient.fetchLatestReleaseForBranch(deviceInfo.lineageBranch);
                        mainHandler.post(
                                () -> {
                                    latestRelease = rel;
                                    setDeterminateProgress(0);
                                    setBusy(false, getString(R.string.status_idle));
                                    renderReleaseInfo(rel);
                                });
                    } catch (Exception e) {
                        mainHandler.post(
                                () -> {
                                    setDeterminateProgress(0);
                                    setBusy(false, getString(R.string.status_error));
                                    appendLog("Check failed: " + e.getMessage());
                                });
                    }
                });
    }

    private void renderReleaseInfo(ReleaseInfo rel) {
        if (rel == null) {
            txtReleaseTitle.setText(R.string.no_matching_release);
            txtReleaseMeta.setText("");
            txtReleaseNotes.setText("");
            appendLog("No published release matched branch " + deviceInfo.lineageBranch + ".");
            updateButtonStates();
            return;
        }

        boolean isNewer = deviceInfo.isNewerThanInstalled(rel.buildDateYyyymmdd);
        String badge = isNewer ? "UPDATE AVAILABLE" : "UP TO DATE";
        txtReleaseTitle.setText(rel.title + " (" + badge + ")");

        StringBuilder modes = new StringBuilder();
        if (rel.supportsVirtualAbOta()) modes.append("Virtual A/B OTA  ");
        if (rel.supportsDsu()) modes.append("DSU Test  ");
        if (rel.supportsFastbootExport()) modes.append("Fastboot Export");
        if (modes.length() == 0) modes.append("No SHA-256 verified assets");

        txtReleaseMeta.setText(
                String.format(
                        Locale.US,
                        "Tag: %s  •  Date: %s\nModes: %s",
                        rel.tagName,
                        rel.buildDateYyyymmdd,
                        modes.toString().trim()));
        txtReleaseNotes.setText(
                rel.releaseNotes.isEmpty() ? getString(R.string.no_release_notes) : rel.releaseNotes);

        appendLog(
                "Found "
                        + rel.tagName
                        + " ("
                        + rel.assets.size()
                        + " assets, "
                        + rel.sha256ByFilename.size()
                        + " SHA-256 digests).");
        updateButtonStates();
    }

    private void confirmAndStartOta() {
        if (busy || latestRelease == null || !latestRelease.supportsVirtualAbOta()) return;
        String availabilityErr = updateEngineInstaller.checkAvailability(this, deviceInfo);
        if (availabilityErr != null) {
            appendLog("OTA unavailable: " + availabilityErr);
            return;
        }
        new MaterialAlertDialogBuilder(this)
                .setTitle(R.string.dialog_ota_title)
                .setMessage(getString(R.string.dialog_ota_message, latestRelease.tagName))
                .setPositiveButton(R.string.action_install, (d, w) -> runVirtualAbOta())
                .setNegativeButton(android.R.string.cancel, null)
                .show();
    }

    private void runVirtualAbOta() {
        ReleaseInfo rel = latestRelease;
        if (rel == null) return;

        downloader.resetCancel();
        setBusy(true, "Downloading payload.bin...");
        appendLog("Starting Virtual A/B OTA for " + rel.tagName);

        executor.execute(
                () -> {
                    try {
                        String propsText =
                                releaseClient.httpGetText(
                                        rel.payloadPropertiesAsset.downloadUrl, "text/plain");
                        String[] props = UpdateEngineInstaller.parsePayloadProperties(propsText);

                        File stagingDir = new File(getFilesDir(), "ota");
                        String expectedSha = rel.expectedSha256(rel.payloadAsset.name);
                        File verifiedPayload =
                                downloader.downloadAndVerify(
                                        rel.payloadAsset,
                                        stagingDir,
                                        expectedSha,
                                        makeDownloadListener());

                        postLog("SHA-256 verified OK for " + verifiedPayload.getName());
                        UpdateInstaller.InstallRequest req =
                                new UpdateInstaller.InstallRequest(verifiedPayload, props);
                        updateEngineInstaller.install(this, req, makeInstallerCallback());
                    } catch (CancellationException ce) {
                        postFinished("Cancelled", "OTA download cancelled.");
                    } catch (Exception e) {
                        postFinished("Error", "OTA failed: " + e.getMessage());
                    }
                });
    }

    private void confirmAndStartDsu() {
        if (busy || latestRelease == null || !latestRelease.supportsDsu()) return;
        String availabilityErr = dsuInstaller.checkAvailability(this, deviceInfo);
        if (availabilityErr != null) {
            appendLog("DSU unavailable: " + availabilityErr);
            return;
        }
        new MaterialAlertDialogBuilder(this)
                .setTitle(R.string.dialog_dsu_title)
                .setMessage(getString(R.string.dialog_dsu_message, latestRelease.dsuSystemAsset.name))
                .setPositiveButton(R.string.action_start_dsu, (d, w) -> runDsuInstall())
                .setNegativeButton(android.R.string.cancel, null)
                .show();
    }

    private void runDsuInstall() {
        ReleaseInfo rel = latestRelease;
        if (rel == null) return;

        downloader.resetCancel();
        setBusy(true, "Downloading DSU system image...");
        appendLog("Starting verified DSU download: " + rel.dsuSystemAsset.name);

        executor.execute(
                () -> {
                    try {
                        File stagingDir = new File(getFilesDir(), "dsu");
                        String expectedSha = rel.expectedSha256(rel.dsuSystemAsset.name);
                        File verifiedImg =
                                downloader.downloadAndVerify(
                                        rel.dsuSystemAsset,
                                        stagingDir,
                                        expectedSha,
                                        makeDownloadListener());

                        postLog("SHA-256 verified OK for " + verifiedImg.getName());
                        UpdateInstaller.InstallRequest req =
                                new UpdateInstaller.InstallRequest(verifiedImg, null);
                        mainHandler.post(
                                () -> {
                                    dsuInstaller.install(this, req, makeInstallerCallback());
                                    setBusy(false, "Handed off to DSU");
                                });
                    } catch (CancellationException ce) {
                        postFinished("Cancelled", "DSU download cancelled.");
                    } catch (Exception e) {
                        postFinished("Error", "DSU failed: " + e.getMessage());
                    }
                });
    }

    private void startFastbootExport() {
        if (busy || latestRelease == null || !latestRelease.supportsFastbootExport()) return;
        ReleaseInfo rel = latestRelease;
        ReleaseInfo.Asset asset = rel.preferredFastbootAsset();

        downloader.resetCancel();
        setBusy(true, "Downloading " + asset.name + "...");
        appendLog("Exporting verified fastboot image: " + asset.name);

        executor.execute(
                () -> {
                    try {
                        File cacheDir = new File(getFilesDir(), "export");
                        String expectedSha = rel.expectedSha256(asset.name);
                        File verified =
                                downloader.downloadAndVerify(
                                        asset, cacheDir, expectedSha, makeDownloadListener());

                        File downloadsRoot =
                                Environment.getExternalStoragePublicDirectory(
                                        Environment.DIRECTORY_DOWNLOADS);
                        File exportDir = new File(downloadsRoot, "MechenUpdater");
                        File exported = downloader.copyToExportDir(verified, exportDir);
                        postFinished(
                                "Export complete",
                                "Verified image saved to: " + exported.getAbsolutePath());
                    } catch (CancellationException ce) {
                        postFinished("Cancelled", "Export cancelled.");
                    } catch (Exception e) {
                        postFinished("Error", "Export failed: " + e.getMessage());
                    }
                });
    }

    private void confirmAndReboot() {
        if (!updateEngineInstaller.isReadyForReboot()) return;
        new MaterialAlertDialogBuilder(this)
                .setTitle(R.string.dialog_reboot_title)
                .setMessage(R.string.dialog_reboot_message)
                .setPositiveButton(
                        R.string.action_reboot,
                        (d, w) -> updateEngineInstaller.rebootToApply(this))
                .setNegativeButton(android.R.string.cancel, null)
                .show();
    }

    private UpdateDownloader.ProgressListener makeDownloadListener() {
        return new UpdateDownloader.ProgressListener() {
            @Override
            public void onDownloadProgress(long downloadedBytes, long totalBytes) {
                mainHandler.post(
                        () -> {
                            if (totalBytes <= 0L) {
                                setIndeterminateProgress(true);
                            } else {
                                int pct = (int) Math.min(100L, (downloadedBytes * 100L) / totalBytes);
                                setDeterminateProgress(pct);
                                String label =
                                        String.format(
                                                Locale.US,
                                                "Downloading: %.1f / %.1f MiB (%d%%)",
                                                downloadedBytes / 1048576.0,
                                                totalBytes / 1048576.0,
                                                pct);
                                txtProgressLabel.setText(label);
                            }
                        });
            }

            @Override
            public void onVerifying(String filename) {
                mainHandler.post(
                        () -> {
                            setIndeterminateProgress(true);
                            txtProgressLabel.setText("Verifying SHA-256: " + filename);
                        });
            }
        };
    }

    private UpdateInstaller.Callback makeInstallerCallback() {
        return new UpdateInstaller.Callback() {
            @Override
            public void onLog(String message) {
                postLog(message);
            }

            @Override
            public void onProgress(String stage, int percent) {
                mainHandler.post(
                        () -> {
                            setDeterminateProgress(percent);
                            txtProgressLabel.setText(stage + " (" + percent + "%)");
                        });
            }

            @Override
            public void onReadyToReboot(String summary) {
                mainHandler.post(
                        () -> {
                            setDeterminateProgress(100);
                            setBusy(false, "Ready to reboot");
                            btnReboot.setVisibility(View.VISIBLE);
                            appendLog(summary);
                        });
            }

            @Override
            public void onError(String message) {
                postFinished("Error", message);
            }
        };
    }

    private void setIndeterminateProgress(boolean indeterminate) {
        if (progressBar.isIndeterminate() != indeterminate) {
            progressBar.setIndeterminate(indeterminate);
        }
    }

    private void setDeterminateProgress(int percent) {
        progressBar.setProgressCompat(percent, true);
    }

    private void setBusy(boolean isBusy, String statusLabel) {
        busy = isBusy;
        txtProgressLabel.setText(statusLabel);
        updateButtonStates();
    }

    private void updateButtonStates() {
        btnCheckUpdates.setEnabled(!busy);
        btnCancel.setVisibility(busy ? View.VISIBLE : View.GONE);
        btnInstallOta.setEnabled(!busy && latestRelease != null && latestRelease.supportsVirtualAbOta());
        btnTestDsu.setEnabled(!busy && latestRelease != null && latestRelease.supportsDsu());
        btnExportFastboot.setEnabled(
                !busy && latestRelease != null && latestRelease.supportsFastbootExport());
        btnReboot.setVisibility(updateEngineInstaller.isReadyForReboot() ? View.VISIBLE : View.GONE);
    }

    private void postLog(String message) {
        mainHandler.post(() -> appendLog(message));
    }

    private void postFinished(String status, String logMessage) {
        mainHandler.post(
                () -> {
                    setIndeterminateProgress(false);
                    setBusy(false, status);
                    appendLog(logMessage);
                });
    }

    private void appendLog(String message) {
        String ts = logTimeFmt.format(new Date());
        logBuffer.append('[').append(ts).append("] ").append(message).append('\n');
        txtStatusLog.setText(logBuffer.toString());
    }
}
