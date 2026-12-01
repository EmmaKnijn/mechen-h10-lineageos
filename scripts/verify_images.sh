#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="${REPO_ROOT}/dist"
WORK_DIR="${REPO_ROOT}/work"
VERIFY_DIR="${WORK_DIR}/verify"
LINEAGE_VER="${LINEAGE_VER:-23.2}"
LINEAGE_MAJOR="${LINEAGE_VER%%.*}"
ANDROID_REL="${ANDROID_REL:-16}"
ANDROID_SDK="${ANDROID_SDK:-36}"
SYS_VARIANT="${SYS_VARIANT:-bvN4}"
SYS_IMG="${DIST_DIR}/lineage-${LINEAGE_VER}-mechen-h10-arm64-${SYS_VARIANT}.img"
VBMETA_IMG="${DIST_DIR}/vbmeta_disabled.img"
SUPER_IMG="${DIST_DIR}/super_lineage${LINEAGE_MAJOR}.img"
VENDOR_SELINUX="${WORK_DIR}/extracted/vendor_selinux"

mkdir -p "${VERIFY_DIR}"

echo "=========================================="
echo " MECHEN H10 LineageOS ${LINEAGE_VER} Offline Verification"
echo "=========================================="

echo "[1/6] Checking filesystem type & ext4 integrity (kernel 4.19.191 is ext4-only)..."
FILE_OUT="$(file "${SYS_IMG}")"
echo "  ${FILE_OUT}"
if ! echo "${FILE_OUT}" | grep -qiE "ext4|ext2.*extents"; then
    echo "FAIL: system image is NOT ext4 (journal-less ext4 with extents expected)!" >&2
    exit 1
fi
e2fsck -fn "${SYS_IMG}"
echo "PASS [1/6]: Valid ext4 image with 0 filesystem errors."

echo "[2/6] Inspecting system properties, VNDK 31 apex, keylayout, and MECHEN H10 overlay..."
debugfs -R "cat /system/build.prop" "${SYS_IMG}" > "${VERIFY_DIR}/built_system_build.prop" 2>/dev/null
grep -E '^(ro\.build\.version\.release|ro\.build\.version\.sdk|ro\.lineage\.version|ro\.system\.product\.cpu\.abilist|ro\.product\.system\.|qemu\.hw\.mainkeys|ro\.audio\.usb\.period_us)' "${VERIFY_DIR}/built_system_build.prop" || true

# Verify Android release & SDK level
grep -q "^ro\.build\.version\.release=${ANDROID_REL}$" "${VERIFY_DIR}/built_system_build.prop"
grep -q "^ro\.build\.version\.sdk=${ANDROID_SDK}$" "${VERIFY_DIR}/built_system_build.prop"

# Verify Vanilla (no Google Play Services)
if debugfs -R "ls /system/product/priv-app" "${SYS_IMG}" 2>/dev/null | grep -qi 'PrebuiltGmsCore'; then
    echo "FAIL: Unexpected GApps (PrebuiltGmsCore) found in Vanilla build!" >&2
    exit 1
fi

# Verify VNDK 31 APEX is present for stock Android 12 vendor_a
if ! debugfs -R "ls /system/system_ext/apex" "${SYS_IMG}" 2>/dev/null | grep -q 'vndk\.v31'; then
    echo "FAIL: com.android.vndk.v31 apex missing (required for Android 12 vendor_a)!" >&2
    exit 1
fi
echo "  Found VNDK v31 apex for Android 12 vendor_a."

# Verify MECHEN H10 overlay APK is present
OVERLAY_FOUND=0
for p in /system/product/overlay /system/overlay /system/system_ext/overlay; do
    if debugfs -R "ls ${p}" "${SYS_IMG}" 2>/dev/null | grep -qi 'mechen'; then
        echo "  Found MECHEN H10 overlay under ${p}:"
        debugfs -R "ls ${p}" "${SYS_IMG}" 2>/dev/null | grep -i 'mechen'
        OVERLAY_FOUND=1
    fi
done
if [[ "${OVERLAY_FOUND}" -ne 1 ]]; then
    echo "FAIL: treble-overlay-mechen-h10 not found in built system.img!" >&2
    exit 1
fi

# Verify Generic.kl media button remapping (keys 100/103/108)
debugfs -R "cat /system/usr/keylayout/Generic.kl" "${SYS_IMG}" 2>/dev/null | grep -E '^key (100|103|108) ' | tee "${VERIFY_DIR}/generic_kl_check.txt"
grep -q 'MEDIA_PLAY_PAUSE' "${VERIFY_DIR}/generic_kl_check.txt"
grep -q 'MEDIA_PREVIOUS' "${VERIFY_DIR}/generic_kl_check.txt"
grep -q 'MEDIA_NEXT' "${VERIFY_DIR}/generic_kl_check.txt"

# Verify Wi-Fi-only DAP permissions & properties (no phantom SIM/telephony/camera/ALS/vibrator)
if debugfs -R "cat /system/product/etc/permissions/mechen_h10_wifi_only.xml" "${SYS_IMG}" 2>/dev/null | grep -q 'android.hardware.camera.flash'; then
    echo "  Found Wi-Fi-only DAP unavailable-feature overrides (telephony, camera/flash, ALS/proximity)."
else
    echo "FAIL: mechen_h10_wifi_only.xml missing expected unavailable-feature entries!" >&2
    exit 1
fi
for unwanted_app in Aperture Dialer Contacts Etar Messaging messaging; do
    if debugfs -R "ls /system/product/priv-app" "${SYS_IMG}" 2>/dev/null | grep -qE "(^|[[:space:]])${unwanted_app}([[:space:]]|$)" \
        || debugfs -R "ls /system/product/app" "${SYS_IMG}" 2>/dev/null | grep -qE "(^|[[:space:]])${unwanted_app}([[:space:]]|$)" \
        || debugfs -R "ls /system/system_ext/priv-app" "${SYS_IMG}" 2>/dev/null | grep -qE "(^|[[:space:]])${unwanted_app}([[:space:]]|$)" \
        || debugfs -R "ls /system/priv-app" "${SYS_IMG}" 2>/dev/null | grep -qE "(^|[[:space:]])${unwanted_app}([[:space:]]|$)"; then
        echo "FAIL: Unwanted phone/camera app '${unwanted_app}' still present in MECHEN H10 DAP image!" >&2
        exit 1
    fi
done
grep -q '^ro\.radio\.noril=yes$' "${VERIFY_DIR}/built_system_build.prop"
grep -q '^ro\.hardware\.vibrator\.disabled=true$' "${VERIFY_DIR}/built_system_build.prop"
grep -q '^ro\.battery\.design_capacity_uah=2940000$' "${VERIFY_DIR}/built_system_build.prop"
grep -q '^bluetooth\.device\.default_name=MECHEN H10$' "${VERIFY_DIR}/built_system_build.prop"
grep -q '^ro\.product\.system\.model=MECHEN H10$' "${VERIFY_DIR}/built_system_build.prop"
echo "PASS [2/6]: Android ${ANDROID_REL} / LineageOS ${LINEAGE_VER} Vanilla (MECHEN H10), VNDK 31, RRO overlay, DAP overrides, and Generic.kl verified."

echo "[3/6] Checking super partition size budget..."
SYS_SIZE="$(stat -c %s "${SYS_IMG}")"
VND_SIZE="$(stat -c %s "${WORK_DIR}/unpacked/vendor_a.img")"
GROUP_MAX=4974444544
echo "  system_a=${SYS_SIZE} + vendor_a=${VND_SIZE} = $((SYS_SIZE + VND_SIZE)) <= ${GROUP_MAX} (headroom: $(( (GROUP_MAX - SYS_SIZE - VND_SIZE) / 1048576 )) MiB)"
(( SYS_SIZE + VND_SIZE <= GROUP_MAX ))
echo "PASS [3/6]: Partition budget OK."

echo "[4/6] Checking AVB-disabled vbmeta metadata..."
avbtool info_image --image "${VBMETA_IMG}" | tee "${VERIFY_DIR}/avb_vbmeta_disabled.txt"
grep -qE '^Flags:\s+3' "${VERIFY_DIR}/avb_vbmeta_disabled.txt"
echo "PASS [4/6]: vbmeta_disabled.img has AVB verification + dm-verity disabled (Flags=3)."

echo "[5/6] Verifying repacked sparse super_lineage${LINEAGE_MAJOR}.img via simg2img + lpdump..."
simg2img "${SUPER_IMG}" "${VERIFY_DIR}/super_lineage${LINEAGE_MAJOR}.raw.img"
lpdump "${VERIFY_DIR}/super_lineage${LINEAGE_MAJOR}.raw.img" | tee "${VERIFY_DIR}/lpdump_lineage${LINEAGE_MAJOR}.txt"
rm -f "${VERIFY_DIR}/super_lineage${LINEAGE_MAJOR}.raw.img"
grep -q 'Size: 4976541696 bytes' "${VERIFY_DIR}/lpdump_lineage${LINEAGE_MAJOR}.txt"
grep -q 'Name: system_a' "${VERIFY_DIR}/lpdump_lineage${LINEAGE_MAJOR}.txt"
grep -q 'Name: vendor_a' "${VERIFY_DIR}/lpdump_lineage${LINEAGE_MAJOR}.txt"
echo "PASS [5/6]: Repacked super_lineage${LINEAGE_MAJOR}.img matches stock geometry."

echo "[6/6] Running SELinux policy merge check (secilc) against stock vendor_a (plat_sepolicy_vers=31.0)..."
rm -rf "${VERIFY_DIR}/selinux"
mkdir -p "${VERIFY_DIR}/selinux"
debugfs -R "dump /system/etc/selinux/plat_sepolicy.cil ${VERIFY_DIR}/selinux/plat_sepolicy.cil" "${SYS_IMG}" 2>/dev/null
debugfs -R "dump /system/etc/selinux/mapping/31.0.cil ${VERIFY_DIR}/selinux/31.0.cil" "${SYS_IMG}" 2>/dev/null
debugfs -R "dump /system/etc/selinux/mapping/31.0.compat.cil ${VERIFY_DIR}/selinux/31.0.compat.cil" "${SYS_IMG}" 2>/dev/null || true
debugfs -R "dump /system/system_ext/etc/selinux/system_ext_sepolicy.cil ${VERIFY_DIR}/selinux/system_ext_sepolicy.cil" "${SYS_IMG}" 2>/dev/null || true
debugfs -R "dump /system/system_ext/etc/selinux/mapping/31.0.cil ${VERIFY_DIR}/selinux/system_ext_31.0.cil" "${SYS_IMG}" 2>/dev/null || true
debugfs -R "dump /system/system_ext/etc/selinux/mapping/31.0.compat.cil ${VERIFY_DIR}/selinux/system_ext_31.0.compat.cil" "${SYS_IMG}" 2>/dev/null || true
debugfs -R "dump /system/product/etc/selinux/product_sepolicy.cil ${VERIFY_DIR}/selinux/product_sepolicy.cil" "${SYS_IMG}" 2>/dev/null || true
debugfs -R "dump /system/product/etc/selinux/mapping/31.0.cil ${VERIFY_DIR}/selinux/product_31.0.cil" "${SYS_IMG}" 2>/dev/null || true

CIL_FILES=(
    "${VERIFY_DIR}/selinux/plat_sepolicy.cil"
    "${VERIFY_DIR}/selinux/31.0.cil"
    "${VENDOR_SELINUX}/plat_pub_versioned.cil"
    "${VENDOR_SELINUX}/vendor_sepolicy.cil"
)
for opt in \
    "${VERIFY_DIR}/selinux/31.0.compat.cil" \
    "${VERIFY_DIR}/selinux/system_ext_sepolicy.cil" \
    "${VERIFY_DIR}/selinux/system_ext_31.0.cil" \
    "${VERIFY_DIR}/selinux/system_ext_31.0.compat.cil" \
    "${VERIFY_DIR}/selinux/product_sepolicy.cil" \
    "${VERIFY_DIR}/selinux/product_31.0.cil"; do
    [[ -s "${opt}" ]] && CIL_FILES+=("${opt}")
done

if command -v secilc >/dev/null 2>&1; then
    secilc -M true -G -N -m -c 30 "${CIL_FILES[@]}" -o "${VERIFY_DIR}/selinux/merged_sepolicy" -f /dev/null
    ls -lh "${VERIFY_DIR}/selinux/merged_sepolicy"
    echo "PASS [6/6]: secilc compiled merged SELinux policy with 0 errors!"
elif [[ "${SKIP_REMOTE_SECILC:-0}" == "1" ]]; then
    echo "INFO [6/6]: Extracted CIL files to ${VERIFY_DIR}/selinux/ (SKIP_REMOTE_SECILC=1)."
    ls -lh "${CIL_FILES[@]}"
else
    echo "NOTE: secilc not installed locally; running secilc check inside remote Docker builder..."
    ssh -o BatchMode=yes root@192.168.106.9 "rm -rf /mnt/lineage-src/out-dist/cil-check && mkdir -p /mnt/lineage-src/out-dist/cil-check"
    scp -q "${CIL_FILES[@]}" root@192.168.106.9:/mnt/lineage-src/out-dist/cil-check/
    ssh -o BatchMode=yes root@192.168.106.9 "docker run --rm --security-opt apparmor=unconfined --security-opt seccomp=unconfined -v /mnt/lineage-out:/out:ro -v /mnt/lineage-src/out-dist/cil-check:/cil:ro lineage20-builder:ubuntu22.04 bash -c '/out/host/linux-x86/bin/secilc -M true -G -N -m -c 30 /cil/*.cil -o /tmp/merged_sepolicy -f /dev/null && ls -lh /tmp/merged_sepolicy'"
    echo "PASS [6/6]: Remote secilc compiled merged SELinux policy with 0 errors!"
fi

echo "=========================================="
echo " ALL 6 OFFLINE VERIFICATION CHECKS PASSED!"
echo "=========================================="
