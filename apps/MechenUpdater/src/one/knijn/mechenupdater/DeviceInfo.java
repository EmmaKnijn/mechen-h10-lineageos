package one.knijn.mechenupdater;

import android.os.Build;
import android.os.SystemProperties;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;
import java.util.TimeZone;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Reads MECHEN H10 LineageOS build, slot, and Virtual A/B properties via platform SystemProperties.
 */
public final class DeviceInfo {

    private static final Pattern MAJOR_MINOR_PATTERN = Pattern.compile("^(\\d+\\.\\d+)");
    private static final Pattern DATE_YYYYMMDD_PATTERN = Pattern.compile("(20\\d{6})");

    public final String model;
    public final String lineageVersion;
    public final String lineageBranch; // e.g. "23.2"
    public final String androidRelease;
    public final int sdkInt;
    public final long buildDateUtc;
    public final String buildDateYyyymmdd;
    public final String slotSuffix;
    public final boolean virtualAbEnabled;

    private DeviceInfo(
            String model,
            String lineageVersion,
            String lineageBranch,
            String androidRelease,
            int sdkInt,
            long buildDateUtc,
            String buildDateYyyymmdd,
            String slotSuffix,
            boolean virtualAbEnabled) {
        this.model = model;
        this.lineageVersion = lineageVersion;
        this.lineageBranch = lineageBranch;
        this.androidRelease = androidRelease;
        this.sdkInt = sdkInt;
        this.buildDateUtc = buildDateUtc;
        this.buildDateYyyymmdd = buildDateYyyymmdd;
        this.slotSuffix = slotSuffix;
        this.virtualAbEnabled = virtualAbEnabled;
    }

    public static DeviceInfo current() {
        String model = SystemProperties.get("ro.product.marketname", Build.MODEL);
        if (model == null || model.isEmpty()) {
            model = "MECHEN H10";
        }
        String lineageVersion = SystemProperties.get("ro.lineage.version", "23.2-UNKNOWN");
        String branch = extractBranch(lineageVersion);
        String androidRelease = Build.VERSION.RELEASE;
        int sdkInt = Build.VERSION.SDK_INT;
        long buildDateUtc = SystemProperties.getLong("ro.build.date.utc", 0L);
        String yyyymmdd = extractBuildDate(lineageVersion, buildDateUtc);
        String slotSuffix = SystemProperties.get("ro.boot.slot_suffix", "_a");
        boolean virtualAb = SystemProperties.getBoolean("ro.virtual_ab.enabled", false);

        return new DeviceInfo(
                model,
                lineageVersion,
                branch,
                androidRelease,
                sdkInt,
                buildDateUtc,
                yyyymmdd,
                slotSuffix,
                virtualAb);
    }

    static String extractBranch(String lineageVersion) {
        if (lineageVersion == null) {
            return "23.2";
        }
        Matcher m = MAJOR_MINOR_PATTERN.matcher(lineageVersion.trim());
        if (m.find()) {
            return m.group(1);
        }
        return "23.2";
    }

    private static String extractBuildDate(String lineageVersion, long buildDateUtc) {
        if (lineageVersion != null) {
            Matcher m = DATE_YYYYMMDD_PATTERN.matcher(lineageVersion);
            if (m.find()) {
                return m.group(1);
            }
        }
        if (buildDateUtc > 0L) {
            SimpleDateFormat fmt = new SimpleDateFormat("yyyyMMdd", Locale.US);
            fmt.setTimeZone(TimeZone.getTimeZone("UTC"));
            return fmt.format(new Date(buildDateUtc * 1000L));
        }
        return "00000000";
    }

    /**
     * Returns true if a release date (YYYYMMDD) is strictly newer than the installed build.
     */
    public boolean isNewerThanInstalled(String releaseYyyymmdd) {
        if (releaseYyyymmdd == null || releaseYyyymmdd.length() != 8) {
            return false;
        }
        return releaseYyyymmdd.compareTo(buildDateYyyymmdd) > 0;
    }
}
