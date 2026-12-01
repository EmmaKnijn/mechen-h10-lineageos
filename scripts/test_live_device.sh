#!/usr/bin/env bash
# Live ADB post-flash regression & edge-case verification for MECHEN H10 LineageOS.
# Usage:
#   ./scripts/test_live_device.sh
#   ADB_SERIAL=<serial> ./scripts/test_live_device.sh
set -euo pipefail

ADB_CMD=(adb)
if [[ -n "${ADB_SERIAL:-}" ]]; then
    ADB_CMD=(adb -s "${ADB_SERIAL}")
fi

PASS_COUNT=0
FAIL_COUNT=0
WARN_COUNT=0
INFO_COUNT=0

pass() {
    PASS_COUNT=$((PASS_COUNT + 1))
    printf '  [PASS] %s\n' "$*"
}

fail() {
    FAIL_COUNT=$((FAIL_COUNT + 1))
    printf '  [FAIL] %s\n' "$*" >&2
}

warn() {
    WARN_COUNT=$((WARN_COUNT + 1))
    printf '  [WARN] %s\n' "$*" >&2
}

info() {
    INFO_COUNT=$((INFO_COUNT + 1))
    printf '  [INFO] %s\n' "$*"
}

section() {
    printf '\n=== %s ===\n' "$*"
}

adbs() {
    "${ADB_CMD[@]}" shell "$@" 2>/dev/null | tr -d '\r'
}

get_prop() {
    adbs getprop "$1" | tail -n 1
}

if ! command -v adb >/dev/null 2>&1; then
    echo "ERROR: 'adb' not found in PATH." >&2
    exit 2
fi

echo "============================================================"
echo " MECHEN H10 LineageOS Live Device Post-Flash QA"
echo "============================================================"

# ------------------------------------------------------------------
section "1. ADB Connection & Boot Completion"
# ------------------------------------------------------------------
ADB_STATE="$("${ADB_CMD[@]}" get-state 2>/dev/null | tr -d '\r' || true)"
if [[ "${ADB_STATE}" == "device" ]]; then
    pass "ADB device connected (state: ${ADB_STATE})"
else
    fail "No ADB device in 'device' state (got: '${ADB_STATE:-none}')"
    echo "Aborting: cannot run live tests without an active ADB connection." >&2
    exit 1
fi

BOOT_COMPLETED="$(get_prop sys.boot_completed)"
if [[ "${BOOT_COMPLETED}" == "1" ]]; then
    pass "sys.boot_completed=1"
else
    fail "Device has not finished booting (sys.boot_completed='${BOOT_COMPLETED}')"
fi

ANDROID_REL="$(get_prop ro.build.version.release)"
ANDROID_SDK="$(get_prop ro.build.version.sdk)"
LINEAGE_VER="$(get_prop ro.lineage.version)"
KERNEL_VER="$(adbs uname -r)"
UPTIME_STR="$(adbs uptime)"
info "Android ${ANDROID_REL} (SDK ${ANDROID_SDK}) | LineageOS ${LINEAGE_VER:-unknown} | Kernel ${KERNEL_VER}"
info "Uptime: ${UPTIME_STR}"

# ------------------------------------------------------------------
section "2. Crash Audit (Tombstones, Crash Buffer, am_crash)"
# ------------------------------------------------------------------
TOMBSTONE_LIST="$(adbs 'ls -1 /data/tombstones 2>/dev/null || su 0 ls -1 /data/tombstones 2>/dev/null || true' | grep -E '^tombstone_' || true)"
if [[ -z "${TOMBSTONE_LIST}" ]]; then
    pass "Zero tombstones in /data/tombstones"
else
    TS_COUNT="$(printf '%s\n' "${TOMBSTONE_LIST}" | wc -l)"
    fail "Found ${TS_COUNT} tombstone(s) in /data/tombstones: $(printf '%s' "${TOMBSTONE_LIST}" | tr '\n' ' ')"
fi

CRASH_LOG="$(adbs 'logcat -b crash -d' || true)"
FATAL_SIG_COUNT="$(printf '%s\n' "${CRASH_LOG}" | grep -c 'Fatal signal' || true)"
if [[ "${FATAL_SIG_COUNT}" -eq 0 ]]; then
    pass "Zero 'Fatal signal' native crashes in logcat -b crash"
else
    fail "Found ${FATAL_SIG_COUNT} 'Fatal signal' native crash(es) in logcat -b crash!"
    printf '%s\n' "${CRASH_LOG}" | grep -E 'Fatal signal|Build fingerprint|pid:|Abort message' | head -n 20 >&2
fi

BT_CRASH_LOG_COUNT="$(printf '%s\n' "${CRASH_LOG}" | grep -ci 'com\.android\.bluetooth' || true)"
if [[ "${BT_CRASH_LOG_COUNT}" -eq 0 ]]; then
    pass "Zero com.android.bluetooth entries in logcat -b crash"
else
    fail "Found ${BT_CRASH_LOG_COUNT} com.android.bluetooth crash log line(s) in logcat -b crash!"
fi

EVENTS_LOG="$(adbs 'logcat -b events -d' || true)"
AM_CRASH_LINES="$(printf '%s\n' "${EVENTS_LOG}" | grep 'am_crash' || true)"
if [[ -z "${AM_CRASH_LINES}" ]]; then
    pass "Zero am_crash events in logcat -b events"
else
    AM_CRASH_COUNT="$(printf '%s\n' "${AM_CRASH_LINES}" | wc -l)"
    fail "Found ${AM_CRASH_COUNT} am_crash event(s) in logcat -b events:"
    printf '%s\n' "${AM_CRASH_LINES}" | head -n 10 >&2
fi

BT_AM_CRASH_COUNT="$(printf '%s\n' "${AM_CRASH_LINES}" | grep -c 'com\.android\.bluetooth' || true)"
if [[ "${BT_AM_CRASH_COUNT}" -eq 0 ]]; then
    pass "com.android.bluetooth am_crash count == 0"
else
    fail "com.android.bluetooth am_crash count == ${BT_AM_CRASH_COUNT}!"
fi

# ------------------------------------------------------------------
section "3. Bluetooth Live Toggle & MT6762 HCI Edge Cases"
# ------------------------------------------------------------------
adbs 'cmd bluetooth_manager enable >/dev/null 2>&1 || svc bluetooth enable >/dev/null 2>&1' || true

BT_STATE=""
BT_DUMP=""
for _ in $(seq 1 10); do
    BT_DUMP="$(adbs 'dumpsys bluetooth_manager' || true)"
    BT_STATE="$(printf '%s\n' "${BT_DUMP}" | awk -F': ' '/^[[:space:]]*state:/ {print $2; exit}')"
    if [[ "${BT_STATE}" == "ON" ]]; then
        break
    fi
    sleep 1
done

if [[ "${BT_STATE}" == "ON" ]]; then
    pass "Bluetooth enabled cleanly (state: ON)"
else
    fail "Bluetooth failed to reach state: ON within 10s (current state: '${BT_STATE:-unknown}')"
fi

BT_ADDR="$(printf '%s\n' "${BT_DUMP}" | awk -F': ' '/^[[:space:]]*address:/ {print $2; exit}')"
if [[ "${BT_ADDR}" =~ ^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$ && "${BT_ADDR}" != "00:00:00:00:00:00" ]]; then
    pass "Bluetooth address is valid and non-null (${BT_ADDR})"
else
    fail "Bluetooth address is missing/invalid/null: '${BT_ADDR:-<empty>}'"
fi

BT_NAME="$(printf '%s\n' "${BT_DUMP}" | awk -F': ' '/^[[:space:]]*name:/ {print $2; exit}')"
if [[ "${BT_NAME}" == "MECHEN H10" ]]; then
    pass "Bluetooth adapter name == 'MECHEN H10' (not truncated)"
else
    fail "Bluetooth adapter name mismatch: got '${BT_NAME:-<empty>}', expected 'MECHEN H10'"
fi

BT_CRASH_LINE="$(printf '%s\n' "${BT_DUMP}" | grep -iE 'Bluetooth crashed [0-9]+ times|crashes:' | head -n 1 || true)"
if [[ -n "${BT_CRASH_LINE}" ]]; then
    if echo "${BT_CRASH_LINE}" | grep -qE 'crashed 0 times|crashes:[[:space:]]*0'; then
        pass "dumpsys bluetooth_manager reports 0 crashes (${BT_CRASH_LINE})"
    else
        fail "dumpsys bluetooth_manager reports non-zero crashes: ${BT_CRASH_LINE}"
    fi
else
    info "No explicit crash counter line found in dumpsys bluetooth_manager (crash buffer already checked)"
fi

MAIN_LOG="$(adbs 'logcat -d' || true)"
HCI_FATAL="$(printf '%s\n' "${MAIN_LOG}" | grep -E 'UNKNOWN_HCI_COMMAND.*(Abort|FATAL|Check failed)|was_validated_.*failed|Assertion.*was_validated_' || true)"
if [[ -z "${HCI_FATAL}" ]]; then
    pass "Zero UNKNOWN_HCI_COMMAND / was_validated_ fatal aborts in logcat"
else
    fail "Detected fatal MTK Bluetooth HCI abort in logcat!"
    printf '%s\n' "${HCI_FATAL}" | head -n 10 >&2
fi

if printf '%s\n' "${MAIN_LOG}" | grep -qF "invalid command complete view"; then
    info "controller_impl.cc guard triggered and safely handled MT6762 CommandComplete view"
fi

# ------------------------------------------------------------------
section "4. Identity & DAP Properties"
# ------------------------------------------------------------------
check_live_prop() {
    local key="$1"
    local expected="$2"
    local actual
    actual="$(get_prop "${key}")"
    if [[ "${actual}" == "${expected}" ]]; then
        pass "${key}=${actual}"
    else
        fail "${key} mismatch: got '${actual:-<empty>}', expected '${expected}'"
    fi
}

check_live_prop "ro.product.model" "MECHEN H10"
check_live_prop "ro.product.system.model" "MECHEN H10"
check_live_prop "ro.product.marketname" "MECHEN H10"
check_live_prop "ro.product.brand" "MECHEN"
check_live_prop "ro.product.manufacturer" "MECHEN"
check_live_prop "ro.hardware.vibrator.disabled" "true"
check_live_prop "ro.battery.design_capacity_uah" "2940000"
check_live_prop "ro.radio.noril" "yes"
check_live_prop "ro.audio.usb.period_us" "16000"
check_live_prop "ro.dalvik.vm.enable_uffd_gc" "false"

# ------------------------------------------------------------------
section "5. Hardware & DAP Exclusion Edge Cases"
# ------------------------------------------------------------------
# 5a. Vibrator (MECHEN H10 has no vibration motor)
VIB_DUMP="$(adbs 'dumpsys vibrator_manager' || true)"
if printf '%s\n' "${VIB_DUMP}" | grep -qE 'Vibrator\[[0-9]+\]|vibratorIds:[[:space:]]*\[[0-9]'; then
    fail "dumpsys vibrator_manager reports active vibrator(s) despite ro.hardware.vibrator.disabled=true!"
else
    pass "dumpsys vibrator_manager reports 0 vibrators"
fi

# 5b. Battery
BAT_DUMP="$(adbs 'dumpsys battery' || true)"
BAT_LEVEL="$(printf '%s\n' "${BAT_DUMP}" | awk -F': ' '/^[[:space:]]*level:/ {print $2; exit}')"
BAT_VOLT="$(printf '%s\n' "${BAT_DUMP}" | awk -F': ' '/^[[:space:]]*voltage:/ {print $2; exit}')"
BAT_TEMP="$(printf '%s\n' "${BAT_DUMP}" | awk -F': ' '/^[[:space:]]*temperature:/ {print $2; exit}')"
if [[ "${BAT_LEVEL}" =~ ^[0-9]+$ ]] && (( BAT_LEVEL >= 0 && BAT_LEVEL <= 100 )); then
    pass "Battery level sane: ${BAT_LEVEL}%"
else
    fail "Battery level invalid: '${BAT_LEVEL:-<empty>}'"
fi
if [[ "${BAT_VOLT}" =~ ^[0-9]+$ ]] && ( (( BAT_VOLT >= 2800 && BAT_VOLT <= 4600 )) || (( BAT_VOLT >= 2800000 && BAT_VOLT <= 4600000 )) ); then
    pass "Battery voltage sane: ${BAT_VOLT} (temp=${BAT_TEMP:-?} tenths-C)"
else
    fail "Battery voltage out of range: '${BAT_VOLT:-<empty>}'"
fi

# 5c. Wi-Fi
WIFI_DUMP="$(adbs 'dumpsys wifi' || true)"
WIFI_STATE_LINE="$(printf '%s\n' "${WIFI_DUMP}" | grep -E '^Wi-Fi is ' | head -n 1 || true)"
WIFI_LINK_LINE="$(printf '%s\n' "${WIFI_DUMP}" | grep -E 'Link speed:|mWifiInfo ' | head -n 1 || true)"
if [[ -n "${WIFI_STATE_LINE}" ]]; then
    pass "Wi-Fi service active (${WIFI_STATE_LINE})"
    [[ -n "${WIFI_LINK_LINE}" ]] && info "Wi-Fi link: ${WIFI_LINK_LINE}"
else
    warn "Could not determine Wi-Fi state from dumpsys wifi"
fi

# 5d. Audio HAL
AUDIOSERVER_PID="$(adbs 'pidof audioserver' || true)"
AUDIO_DUMP="$(adbs 'dumpsys audio' || true)"
if [[ -n "${AUDIOSERVER_PID}" && -n "${AUDIO_DUMP}" ]]; then
    pass "Audio HAL / audioserver active (pid=${AUDIOSERVER_PID})"
else
    fail "audioserver or dumpsys audio is not active!"
fi

# 5e. microSD / external storage (informational if no card inserted)
SM_VOLUMES="$(adbs 'sm list-volumes' || true)"
PUBLIC_VOL="$(printf '%s\n' "${SM_VOLUMES}" | grep '^public:' || true)"
if [[ -n "${PUBLIC_VOL}" ]]; then
    if echo "${PUBLIC_VOL}" | grep -q 'mounted'; then
        pass "microSD external storage mounted (${PUBLIC_VOL})"
    else
        warn "microSD volume detected but not mounted: ${PUBLIC_VOL}"
    fi
else
    info "No microSD card detected in sm list-volumes (informational)"
fi

# 5f. USB-C audio / MTP / ADB gadget state
USB_CONFIG="$(get_prop sys.usb.config)"
USB_STATE="$(get_prop sys.usb.state)"
if [[ -n "${USB_STATE}" ]]; then
    pass "USB gadget active (sys.usb.config='${USB_CONFIG}', sys.usb.state='${USB_STATE}')"
else
    warn "sys.usb.state is empty (sys.usb.config='${USB_CONFIG}')"
fi

# 5g. Unwanted phone/camera/SMS/calendar packages
PKG_LIST="$(adbs 'pm list packages' | sed 's/^package://' || true)"
UNWANTED_PKGS=(
    "org.lineageos.aperture"
    "com.android.dialer"
    "com.google.android.dialer"
    "com.android.contacts"
    "org.lineageos.etar"
    "ws.xsoh.etar"
    "com.android.messaging"
)
FOUND_PKGS=()
for pkg in "${UNWANTED_PKGS[@]}"; do
    if printf '%s\n' "${PKG_LIST}" | grep -qx "${pkg}"; then
        FOUND_PKGS+=("${pkg}")
    fi
done
if (( ${#FOUND_PKGS[@]} == 0 )); then
    pass "No unwanted DAP-excluded packages installed (Aperture, Dialer, Contacts, Etar, Messaging)"
else
    fail "Unwanted smartphone/camera packages still installed: ${FOUND_PKGS[*]}"
fi

# 5h. Unavailable hardware features
FEAT_LIST="$(adbs 'pm list features' | sed 's/^feature://' | cut -d'=' -f1 || true)"
UNWANTED_FEATS=(
    "android.hardware.telephony"
    "android.hardware.telephony.calling"
    "android.hardware.camera"
    "android.hardware.camera.flash"
    "android.hardware.sensor.light"
    "android.hardware.sensor.proximity"
)
FOUND_FEATS=()
for feat in "${UNWANTED_FEATS[@]}"; do
    if printf '%s\n' "${FEAT_LIST}" | grep -qx "${feat}"; then
        FOUND_FEATS+=("${feat}")
    fi
done
if (( ${#FOUND_FEATS[@]} == 0 )); then
    pass "Phantom smartphone features excluded from pm list features (telephony, camera/flash, light, proximity)"
else
    fail "Phantom hardware features still advertised by PackageManager: ${FOUND_FEATS[*]}"
fi

# ------------------------------------------------------------------
section "6. SELinux, Vendor HALs & NVRAM/NVDATA Mounts"
# ------------------------------------------------------------------
SELINUX_MODE="$(adbs getenforce || true)"
if [[ "${SELINUX_MODE}" == "Enforcing" || "${SELINUX_MODE}" == "Permissive" ]]; then
    pass "SELinux active (getenforce=${SELINUX_MODE})"
else
    fail "Unexpected SELinux state: '${SELINUX_MODE:-<empty>}'"
fi

LSHAL_OUT="$(adbs 'lshal 2>/dev/null || su 0 lshal 2>/dev/null || true')"
if [[ -n "${LSHAL_OUT}" ]]; then
    if printf '%s\n' "${LSHAL_OUT}" | grep -q 'android\.hardware\.bluetooth@1\.1::IBluetoothHci'; then
        pass "lshal: android.hardware.bluetooth@1.1::IBluetoothHci vendor HAL registered"
    else
        fail "lshal: android.hardware.bluetooth@1.1::IBluetoothHci vendor HAL NOT found!"
    fi
    if printf '%s\n' "${LSHAL_OUT}" | grep -q 'android\.hardware\.audio@'; then
        pass "lshal: android.hardware.audio vendor HAL registered"
    else
        warn "lshal: android.hardware.audio HIDL HAL not listed (may be AIDL-only or permission-restricted)"
    fi
else
    warn "lshal returned empty output (may require root/adb root)"
fi

NV_ERRS="$(printf '%s\n' "${MAIN_LOG}" | grep -iE '(nvram|nvdata).*(mount.*fail|failed to mount|I/O error|corrupt)' || true)"
if [[ -z "${NV_ERRS}" ]]; then
    pass "Zero nvram/nvdata mount errors in logcat"
else
    fail "Detected nvram/nvdata mount errors in logcat!"
    printf '%s\n' "${NV_ERRS}" | head -n 10 >&2
fi

# ------------------------------------------------------------------
echo ""
echo "============================================================"
printf " SUMMARY: %d passed, %d failed, %d warnings, %d info\n" "${PASS_COUNT}" "${FAIL_COUNT}" "${WARN_COUNT}" "${INFO_COUNT}"
echo "============================================================"
(( FAIL_COUNT == 0 ))
