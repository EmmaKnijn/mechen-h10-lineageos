#!/usr/bin/env bash
# Deep offline edge-case verification for MECHEN H10 LineageOS images.
# Read-only against dist/ images; uses a temporary working directory that is
# automatically cleaned up on exit.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="${DIST_DIR:-${REPO_ROOT}/dist}"
LINEAGE_VER="${LINEAGE_VER:-23.2}"
LINEAGE_MAJOR="${LINEAGE_VER%%.*}"
SYS_VARIANT="${SYS_VARIANT:-bvN4}"
SYS_IMG="${SYS_IMG:-${DIST_DIR}/lineage-${LINEAGE_VER}-mechen-h10-arm64-${SYS_VARIANT}.img}"
SUPER_IMG="${SUPER_IMG:-${DIST_DIR}/super_lineage${LINEAGE_MAJOR}.img}"
VBMETA_IMG="${VBMETA_IMG:-${DIST_DIR}/vbmeta_disabled.img}"
VBMETA_SYS_IMG="${VBMETA_SYS_IMG:-${DIST_DIR}/vbmeta_system_disabled.img}"
SHA256_FILE="${SHA256_FILE:-${DIST_DIR}/SHA256SUMS}"
MIN_HEADROOM_MIB="${MIN_HEADROOM_MIB:-512}"

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/mechen-h10-offline-qa.XXXXXX")"
trap 'rm -rf "${TMP_DIR}"' EXIT

PASS_COUNT=0
FAIL_COUNT=0
WARN_COUNT=0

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

section() {
    printf '\n=== %s ===\n' "$*"
}

require_cmd() {
    local missing=0
    for c in "$@"; do
        if ! command -v "${c}" >/dev/null 2>&1; then
            echo "ERROR: Required host tool '${c}' not found in PATH." >&2
            missing=1
        fi
    done
    (( missing == 0 )) || exit 2
}

# List exact directory entry names from an ext4 image via debugfs -R "ls -p <dir>".
# Format of `ls -p` lines: /inode/mode/uid/gid/name/size/
debugfs_ls_names() {
    local img="$1"
    local dir="$2"
    debugfs -R "ls -p ${dir}" "${img}" 2>/dev/null \
        | awk -F'/' 'NF >= 6 && $6 != "" && $6 != "." && $6 != ".." { print $6 }'
}

# Check ext4 features for Linux 4.19.191 compatibility
check_ext4_419_compat() {
    local img="$1"
    local label="$2"
    local file_out features state

    file_out="$(file "${img}")"
    if echo "${file_out}" | grep -qiE "EROFS|F2FS|Squashfs|Android sparse"; then
        fail "${label} uses unsupported filesystem/format for kernel 4.19.191: ${file_out}"
        return
    fi
    if echo "${file_out}" | grep -qiE "ext4|ext2.*extents"; then
        pass "${label} is ext4/ext2-with-extents (${file_out#*: })"
    else
        fail "${label} is NOT ext4: ${file_out}"
        return
    fi

    features="$(dumpe2fs -h "${img}" 2>/dev/null | awk -F':' '/^Filesystem features:/ {print $2}')"
    state="$(dumpe2fs -h "${img}" 2>/dev/null | awk -F':' '/^Filesystem state:/ {gsub(/^[ \t]+/, "", $2); print $2}')"

    if echo "${features}" | grep -qw "extent"; then
        pass "${label} ext4 has 'extent' feature"
    else
        fail "${label} ext4 missing 'extent' feature (features:${features})"
    fi

    # Linux 5.x+ ext4 features not supported by stock MTK kernel 4.19.191
    local bad_feats
    bad_feats="$(echo "${features}" | grep -oE '\b(verity|casefold|orphan_file|fast_commit)\b' || true)"
    if [[ -z "${bad_feats}" ]]; then
        pass "${label} has no unsupported 5.x+ ext4 features (verity/casefold/orphan_file/fast_commit)"
    else
        fail "${label} has ext4 features unsupported on kernel 4.19.191: ${bad_feats}"
    fi

    if [[ "${state}" == "clean" ]]; then
        pass "${label} ext4 filesystem state is clean"
    else
        warn "${label} ext4 filesystem state is '${state}' (expected 'clean')"
    fi

    if e2fsck -fn "${img}" >/dev/null 2>&1; then
        pass "${label} passed e2fsck -fn with 0 errors"
    else
        fail "${label} failed e2fsck -fn integrity check"
    fi
}

require_cmd debugfs dumpe2fs e2fsck file unzip readelf strings avbtool simg2img lpdump sha256sum awk grep

echo "============================================================"
echo " MECHEN H10 LineageOS ${LINEAGE_VER} Offline Edge-Case QA"
echo "============================================================"
echo "  SYS_IMG   : ${SYS_IMG}"
echo "  SUPER_IMG : ${SUPER_IMG}"
echo "  VBMETA_IMG: ${VBMETA_IMG}"

if [[ ! -f "${SYS_IMG}" ]]; then
    echo "ERROR: System image not found: ${SYS_IMG}" >&2
    exit 2
fi

# Extract shared build.prop once
BUILD_PROP="${TMP_DIR}/system_build.prop"
debugfs -R "cat /system/build.prop" "${SYS_IMG}" > "${BUILD_PROP}" 2>/dev/null

# ------------------------------------------------------------------
section "1. Kernel 4.19.191 Compatibility (ext4-only & UFFD GC)"
# ------------------------------------------------------------------
check_ext4_419_compat "${SYS_IMG}" "system.img"

# Unpack Bluetooth APEX/CAPEX and verify inner apex_payload.img is also ext4 (not EROFS)
BT_TMP="${TMP_DIR}/bt_apex"
mkdir -p "${BT_TMP}"
BT_APEX_PATH=""
if debugfs_ls_names "${SYS_IMG}" "/system/apex" | grep -qx "com.android.bt.capex"; then
    BT_APEX_PATH="/system/apex/com.android.bt.capex"
    debugfs -R "dump ${BT_APEX_PATH} ${BT_TMP}/bt.capex" "${SYS_IMG}" 2>/dev/null
    unzip -q "${BT_TMP}/bt.capex" original_apex -d "${BT_TMP}"
    unzip -q "${BT_TMP}/original_apex" apex_payload.img -d "${BT_TMP}"
    pass "Unpacked ${BT_APEX_PATH} -> original_apex -> apex_payload.img"
elif debugfs_ls_names "${SYS_IMG}" "/system/apex" | grep -qx "com.android.bt.apex"; then
    BT_APEX_PATH="/system/apex/com.android.bt.apex"
    debugfs -R "dump ${BT_APEX_PATH} ${BT_TMP}/bt.apex" "${SYS_IMG}" 2>/dev/null
    unzip -q "${BT_TMP}/bt.apex" apex_payload.img -d "${BT_TMP}"
    pass "Unpacked ${BT_APEX_PATH} -> apex_payload.img"
else
    fail "Neither com.android.bt.capex nor com.android.bt.apex found in /system/apex"
fi

if [[ -f "${BT_TMP}/apex_payload.img" ]]; then
    check_ext4_419_compat "${BT_TMP}/apex_payload.img" "com.android.bt apex_payload.img"
fi

if grep -qx 'ro\.dalvik\.vm\.enable_uffd_gc=false' "${BUILD_PROP}"; then
    pass "ro.dalvik.vm.enable_uffd_gc=false set (kernel 4.19.191 lacks CONFIG_USERFAULTFD)"
else
    fail "ro.dalvik.vm.enable_uffd_gc=false missing from /system/build.prop"
fi

# ------------------------------------------------------------------
section "2. Bluetooth MediaTek MT6762 Binary & Config Edge Cases"
# ------------------------------------------------------------------
if [[ -f "${BT_TMP}/apex_payload.img" ]]; then
    if debugfs_ls_names "${BT_TMP}/apex_payload.img" "/lib64" | grep -qx "libbluetooth_jni.so"; then
        debugfs -R "dump /lib64/libbluetooth_jni.so ${BT_TMP}/libbluetooth_jni.so" "${BT_TMP}/apex_payload.img" 2>/dev/null
        BT_JNI="${BT_TMP}/libbluetooth_jni.so"
        if file "${BT_JNI}" | grep -q "ARM aarch64"; then
            pass "libbluetooth_jni.so exists in com.android.bt and is AArch64 ELF"
        else
            fail "libbluetooth_jni.so is not AArch64 ELF: $(file "${BT_JNI}")"
        fi

        # Dump strings once to avoid SIGPIPE under `set -o pipefail`
        BT_JNI_STRINGS="${BT_TMP}/libbluetooth_jni.strings"
        strings "${BT_JNI}" > "${BT_JNI_STRINGS}"

        # Check HIDL 1.1 linkage (dynamic DT_NEEDED or statically linked HIDL 1.1 interface descriptor)
        if readelf -d "${BT_JNI}" 2>/dev/null | grep -q 'android\.hardware\.bluetooth@1\.1' \
            || grep -q 'android\.hardware\.bluetooth@1\.1::IBluetoothHci' "${BT_JNI_STRINGS}"; then
            pass "libbluetooth_jni.so supports android.hardware.bluetooth@1.1 (HIDL 1.1 for MT6762 vendor)"
        else
            fail "libbluetooth_jni.so missing android.hardware.bluetooth@1.1 HIDL 1.1 support!"
        fi

        # Check controller_impl.cc / controller.cc guard string
        if grep -qF "invalid command complete view" "${BT_JNI_STRINGS}"; then
            pass "libbluetooth_jni.so contains controller_impl.cc 'invalid command complete view' guard"
        else
            fail "libbluetooth_jni.so missing 'invalid command complete view' guard (MTK connac1x crash risk!)"
        fi
    else
        fail "/lib64/libbluetooth_jni.so missing inside com.android.bt apex_payload.img"
    fi
fi

if grep -qx 'persist\.bluetooth\.system_audio_hal\.enabled=true' "${BUILD_PROP}"; then
    pass "persist.bluetooth.system_audio_hal.enabled=true is set"
else
    fail "persist.bluetooth.system_audio_hal.enabled=true missing from /system/build.prop"
fi

BT_NAME_LINE="$(grep '^bluetooth\.device\.default_name=' "${BUILD_PROP}" | tail -n 1 || true)"
if [[ "${BT_NAME_LINE}" == "bluetooth.device.default_name=MECHEN H10" ]]; then
    pass "bluetooth.device.default_name=MECHEN H10 (not truncated by GNU Make)"
elif [[ "${BT_NAME_LINE}" == "bluetooth.device.default_name=MECHEN" ]]; then
    fail "bluetooth.device.default_name was truncated to 'MECHEN' (missing ' H10' — GNU Make whitespace bug!)"
else
    fail "bluetooth.device.default_name mismatch: got '${BT_NAME_LINE:-<missing>}', expected 'bluetooth.device.default_name=MECHEN H10'"
fi

# ------------------------------------------------------------------
section "3. Identity & Prop Truncation Edge Cases"
# ------------------------------------------------------------------
check_prop_exact() {
    local key="$1"
    local expected="$2"
    local actual
    actual="$(grep "^${key}=" "${BUILD_PROP}" | tail -n 1 || true)"
    if [[ "${actual}" == "${key}=${expected}" ]]; then
        pass "${key}=${expected}"
    else
        fail "${key} mismatch: got '${actual:-<missing>}', expected '${key}=${expected}'"
    fi
}

check_prop_exact "ro.product.system.model" "MECHEN H10"
check_prop_exact "ro.product.marketname" "MECHEN H10"
check_prop_exact "ro.product.system.brand" "MECHEN"
check_prop_exact "ro.product.system.manufacturer" "MECHEN"
check_prop_exact "ro.hardware.vibrator.disabled" "true"
check_prop_exact "ro.battery.design_capacity_uah" "2940000"
check_prop_exact "ro.audio.usb.period_us" "16000"
check_prop_exact "ro.radio.noril" "yes"
check_prop_exact "ro.telephony.disable-call" "true"
check_prop_exact "qemu.hw.mainkeys" "0"

# Guard against any MECHEN H10 prop accidentally truncated to "MECHEN" on model/marketname keys
if grep -qE '^(ro\.product(\.system)?\.model|ro\.product\.marketname|bluetooth\.device\.default_name)=MECHEN$' "${BUILD_PROP}"; then
    fail "Detected truncated '=MECHEN' value on a model/marketname/BT name property!"
else
    pass "No truncated '=MECHEN' values on model/marketname/BT name properties"
fi

# Check rw-system.sh MECHEN H10 identity override
RW_SYS="${TMP_DIR}/rw-system.sh"
debugfs -R "cat /system/bin/rw-system.sh" "${SYS_IMG}" > "${RW_SYS}" 2>/dev/null || true
if [[ -s "${RW_SYS}" ]] \
    && grep -q 'k62v1_64_bsp' "${RW_SYS}" \
    && grep -q 'resetprop_phh ro\.product\.model "MECHEN H10"' "${RW_SYS}" \
    && grep -q 'resetprop_phh ro\.product\.system\.model "MECHEN H10"' "${RW_SYS}"; then
    pass "/system/bin/rw-system.sh contains k62v1_64_bsp -> 'MECHEN H10' identity override"
else
    fail "/system/bin/rw-system.sh missing k62v1_64_bsp MECHEN H10 identity override"
fi

# Check Generic.kl media button remapping
GENERIC_KL="${TMP_DIR}/Generic.kl"
debugfs -R "cat /system/usr/keylayout/Generic.kl" "${SYS_IMG}" > "${GENERIC_KL}" 2>/dev/null || true
if grep -qE '^key 100[[:space:]]+MEDIA_PLAY_PAUSE' "${GENERIC_KL}" \
    && grep -qE '^key 103[[:space:]]+MEDIA_PREVIOUS' "${GENERIC_KL}" \
    && grep -qE '^key 108[[:space:]]+MEDIA_NEXT' "${GENERIC_KL}"; then
    pass "Generic.kl remaps ODM scancodes 100/103/108 to MEDIA_PLAY_PAUSE/PREVIOUS/NEXT"
else
    fail "Generic.kl missing expected media button remappings (keys 100/103/108)"
fi

# ------------------------------------------------------------------
section "4. DAP Hardware Exclusion Edge Cases"
# ------------------------------------------------------------------
WIFI_ONLY_XML="${TMP_DIR}/mechen_h10_wifi_only.xml"
WIFI_ONLY_PATH=""
for p in /system/product/etc/permissions/mechen_h10_wifi_only.xml /system/etc/permissions/mechen_h10_wifi_only.xml; do
    debugfs -R "cat ${p}" "${SYS_IMG}" > "${WIFI_ONLY_XML}" 2>/dev/null || true
    if [[ -s "${WIFI_ONLY_XML}" ]]; then
        WIFI_ONLY_PATH="${p}"
        break
    fi
done

if [[ -n "${WIFI_ONLY_PATH}" ]]; then
    pass "Found ${WIFI_ONLY_PATH}"
    REQUIRED_UNAVAILABLE_FEATURES=(
        "android.hardware.telephony"
        "android.hardware.telephony.gsm"
        "android.hardware.telephony.ims"
        "android.hardware.telephony.calling"
        "android.hardware.telephony.data"
        "android.hardware.telephony.messaging"
        "android.hardware.telephony.radio.access"
        "android.hardware.telephony.subscription"
        "android.hardware.camera"
        "android.hardware.camera.any"
        "android.hardware.camera.front"
        "android.hardware.camera.autofocus"
        "android.hardware.camera.flash"
        "android.hardware.sensor.light"
        "android.hardware.sensor.proximity"
    )
    MISSING_FEATS=()
    for feat in "${REQUIRED_UNAVAILABLE_FEATURES[@]}"; do
        if ! grep -q "<unavailable-feature name=\"${feat}\"" "${WIFI_ONLY_XML}"; then
            MISSING_FEATS+=("${feat}")
        fi
    done
    if (( ${#MISSING_FEATS[@]} == 0 )); then
        pass "All ${#REQUIRED_UNAVAILABLE_FEATURES[@]} DAP unavailable-feature declarations present (telephony.*, camera*/flash, light, proximity)"
    else
        fail "Missing unavailable-feature declarations in ${WIFI_ONLY_PATH}: ${MISSING_FEATS[*]}"
    fi
else
    fail "mechen_h10_wifi_only.xml not found in /system/product/etc/permissions/ or /system/etc/permissions/"
fi

# Check unwanted smartphone/camera apps across all 6 system app roots using exact entry name match
# (avoids false positives on ContactsProvider, TelephonyProvider, etc.)
APP_DIRS=(
    /system/app
    /system/priv-app
    /system/product/app
    /system/product/priv-app
    /system/system_ext/app
    /system/system_ext/priv-app
)
UNWANTED_APPS=(Aperture Dialer Contacts Etar Messaging messaging)
FOUND_UNWANTED=()

for d in "${APP_DIRS[@]}"; do
    entries="$(debugfs_ls_names "${SYS_IMG}" "${d}" || true)"
    [[ -z "${entries}" ]] && continue
    for app in "${UNWANTED_APPS[@]}"; do
        if echo "${entries}" | grep -qx "${app}"; then
            FOUND_UNWANTED+=("${d}/${app}")
        fi
    done
done

if (( ${#FOUND_UNWANTED[@]} == 0 )); then
    pass "All excluded DAP apps (${UNWANTED_APPS[*]}) absent across all 6 system app directories (exact-name check; ContactsProvider ignored)"
else
    fail "Unwanted smartphone/camera apps still present: ${FOUND_UNWANTED[*]}"
fi

# ------------------------------------------------------------------
section "5. SELinux & init Edge Cases (Kernel 4.19 + VNDK 31 Vendor)"
# ------------------------------------------------------------------
INIT_BIN="${TMP_DIR}/init"
debugfs -R "dump /system/bin/init ${INIT_BIN}" "${SYS_IMG}" 2>/dev/null || true
if [[ -s "${INIT_BIN}" ]] && file "${INIT_BIN}" | grep -q "ARM aarch64"; then
    pass "/system/bin/init extracted (AArch64 ELF)"
    INIT_STRINGS="${TMP_DIR}/init.strings"
    strings "${INIT_BIN}" > "${INIT_STRINGS}"
    if grep -qF "security_setenforce(" "${INIT_STRINGS}"; then
        pass "/system/bin/init contains security_setenforce() handler string (selinux.cpp)"
    else
        fail "/system/bin/init missing security_setenforce() string"
    fi
else
    fail "Could not extract valid AArch64 /system/bin/init"
fi

# Verify 31.0.cil SELinux mappings for stock Android 12 VNDK 31 vendor_a
for cil in \
    /system/etc/selinux/plat_sepolicy.cil \
    /system/etc/selinux/mapping/31.0.cil \
    /system/system_ext/etc/selinux/mapping/31.0.cil \
    /system/product/etc/selinux/mapping/31.0.cil; do
    if debugfs -R "stat ${cil}" "${SYS_IMG}" 2>/dev/null | grep -q "Type: regular"; then
        pass "SELinux policy/mapping present: ${cil}"
    else
        fail "SELinux policy/mapping missing: ${cil}"
    fi
done

# Verify VNDK v31 APEX for Android 12 vendor_a
if debugfs_ls_names "${SYS_IMG}" "/system/system_ext/apex" | grep -q 'vndk\.v31'; then
    pass "com.android.vndk.v31 APEX present in /system/system_ext/apex"
else
    fail "com.android.vndk.v31 APEX missing from /system/system_ext/apex"
fi

# Verify no duplicate fuseblk vfat genfscon in system_ext_sepolicy.cil (conflicts with vendor_sepolicy.cil)
SYS_EXT_CIL="${TMP_DIR}/system_ext_sepolicy.cil"
debugfs -R "cat /system/system_ext/etc/selinux/system_ext_sepolicy.cil" "${SYS_IMG}" > "${SYS_EXT_CIL}" 2>/dev/null || true
if [[ -s "${SYS_EXT_CIL}" ]] && grep -qE 'genfscon[[:space:]]+fuseblk[[:space:]]+"/"[[:space:]]+\(u[[:space:]]+object_r[[:space:]]+vfat' "${SYS_EXT_CIL}"; then
    fail "Duplicate genfscon fuseblk vfat rule found in system_ext_sepolicy.cil (will break secilc merge with vendor_a!)"
else
    pass "No conflicting genfscon fuseblk vfat rule in system_ext_sepolicy.cil"
fi

# ------------------------------------------------------------------
section "6. Super Partition, vbmeta & SHA256SUMS Geometry Edge Cases"
# ------------------------------------------------------------------
if [[ -f "${SUPER_IMG}" ]]; then
    SUPER_RAW="${TMP_DIR}/super.raw.img"
    LPDUMP_OUT="${TMP_DIR}/lpdump.txt"
    simg2img "${SUPER_IMG}" "${SUPER_RAW}"
    lpdump "${SUPER_RAW}" > "${LPDUMP_OUT}"
    rm -f "${SUPER_RAW}"

    if grep -q 'Size: 4976541696 bytes' "${LPDUMP_OUT}"; then
        pass "super image size matches stock geometry (4976541696 bytes)"
    else
        fail "super image size mismatch in lpdump output!"
    fi

    if grep -q 'Name: system_a' "${LPDUMP_OUT}" && grep -q 'Name: vendor_a' "${LPDUMP_OUT}"; then
        pass "super image contains both system_a and vendor_a dynamic partitions"
    else
        fail "super image missing system_a or vendor_a partition!"
    fi

    # Parse main_a group max size (skip `default` group which has Maximum size: 0)
    # and sum of partition sector counts from `Super partition layout:`
    GROUP_MAX="$(awk '/Name: main_a/{f=1; next} f && /Maximum size:/{print $3; exit}' "${LPDUMP_OUT}")"
    USED_SECTORS="$(sed -n 's/^super: .*(\([0-9][0-9]*\) sectors).*/\1/p' "${LPDUMP_OUT}" | awk '{sum += $1} END {print sum+0}')"
    USED_BYTES=$(( USED_SECTORS * 512 ))
    if [[ -n "${GROUP_MAX}" && "${GROUP_MAX}" -gt 0 && "${USED_SECTORS}" -gt 0 ]]; then
        HEADROOM_BYTES=$(( GROUP_MAX - USED_BYTES ))
        HEADROOM_MIB=$(( HEADROOM_BYTES / 1048576 ))
        if (( HEADROOM_MIB >= MIN_HEADROOM_MIB )); then
            pass "super headroom is ${HEADROOM_MIB} MiB (>= ${MIN_HEADROOM_MIB} MiB required; used ${USED_BYTES} / ${GROUP_MAX} bytes)"
        else
            fail "super headroom is only ${HEADROOM_MIB} MiB (< ${MIN_HEADROOM_MIB} MiB minimum!)"
        fi
    else
        fail "Could not parse main_a group Maximum size (${GROUP_MAX:-empty}) or used sectors (${USED_SECTORS:-0}) from lpdump output"
    fi
else
    fail "Super image not found: ${SUPER_IMG}"
fi

if [[ -f "${VBMETA_IMG}" ]]; then
    if avbtool info_image --image "${VBMETA_IMG}" 2>/dev/null | grep -qE '^Flags:[[:space:]]+3([[:space:]]|$)'; then
        pass "$(basename "${VBMETA_IMG}") has AVB + dm-verity disabled (Flags: 3)"
    else
        fail "$(basename "${VBMETA_IMG}") does NOT have Flags: 3!"
    fi
else
    fail "vbmeta image not found: ${VBMETA_IMG}"
fi

if [[ -f "${VBMETA_SYS_IMG}" ]]; then
    if avbtool info_image --image "${VBMETA_SYS_IMG}" 2>/dev/null | grep -qE '^Flags:[[:space:]]+3([[:space:]]|$)'; then
        pass "$(basename "${VBMETA_SYS_IMG}") has AVB + dm-verity disabled (Flags: 3)"
    else
        fail "$(basename "${VBMETA_SYS_IMG}") does NOT have Flags: 3!"
    fi
fi

if [[ -f "${SHA256_FILE}" ]]; then
    if (cd "${DIST_DIR}" && sha256sum -c "$(basename "${SHA256_FILE}")" >/dev/null 2>&1); then
        pass "All checksums in $(basename "${SHA256_FILE}") verified OK"
    else
        fail "SHA256SUMS verification failed in ${DIST_DIR}!"
    fi
else
    fail "SHA256SUMS not found: ${SHA256_FILE}"
fi

# ------------------------------------------------------------------
echo ""
echo "============================================================"
printf " SUMMARY: %d passed, %d failed, %d warnings\n" "${PASS_COUNT}" "${FAIL_COUNT}" "${WARN_COUNT}"
echo "============================================================"
(( FAIL_COUNT == 0 ))
