#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FW_DIR="${REPO_ROOT}/R04A_62_3_32_4inch_M404_M_20250711"
WORK_DIR="${REPO_ROOT}/work"
UNPACK_DIR="${WORK_DIR}/unpacked"
EXTRACTED_DIR="${WORK_DIR}/extracted"
REPORT="${WORK_DIR}/firmware_report.txt"

mkdir -p "${UNPACK_DIR}" "${EXTRACTED_DIR}/vendor_selinux" "${EXTRACTED_DIR}/overlays" "${EXTRACTED_DIR}/keylayouts"

echo "[1/4] Converting sparse super.img -> raw super.raw.img..."
if [[ ! -f "${UNPACK_DIR}/super.raw.img" ]]; then
    simg2img "${FW_DIR}/super.img" "${UNPACK_DIR}/super.raw.img"
fi

echo "[2/4] Dumping super.raw.img dynamic partition metadata..."
lpdump "${UNPACK_DIR}/super.raw.img" > "${WORK_DIR}/lpdump_stock.txt"

echo "[3/4] Unpacking dynamic partitions (vendor_a, system_a, product_a)..."
if [[ ! -f "${UNPACK_DIR}/vendor_a.img" ]]; then
    lpunpack "${UNPACK_DIR}/super.raw.img" "${UNPACK_DIR}"
fi

ls -lh "${UNPACK_DIR}"/*.img

dump_file() {
    local img="$1"
    local inner="$2"
    debugfs -R "cat ${inner}" "${img}" 2>/dev/null || true
}

ls_dir() {
    local img="$1"
    local inner="$2"
    debugfs -R "ls -p ${inner}" "${img}" 2>/dev/null || true
}

echo "[4/4] Extracting properties, VINTF, audio, keylayouts, overlays, and vendor SELinux CIL..."
{
    echo "=== VENDOR_A build.prop ==="
    dump_file "${UNPACK_DIR}/vendor_a.img" "/build.prop"
    echo ""
    echo "=== VENDOR_A default.prop ==="
    dump_file "${UNPACK_DIR}/vendor_a.img" "/default.prop"
    echo ""
    echo "=== SYSTEM_A /system/build.prop ==="
    dump_file "${UNPACK_DIR}/system_a.img" "/system/build.prop"
    echo ""
    echo "=== PRODUCT_A /etc/build.prop ==="
    dump_file "${UNPACK_DIR}/product_a.img" "/etc/build.prop"
    echo ""
    echo "=== VENDOR_A /etc/vintf/manifest.xml ==="
    dump_file "${UNPACK_DIR}/vendor_a.img" "/etc/vintf/manifest.xml"
    echo ""
    echo "=== VENDOR_A /etc/vintf/manifest/ listing ==="
    ls_dir "${UNPACK_DIR}/vendor_a.img" "/etc/vintf/manifest"
    echo ""
    echo "=== VENDOR_A /usr/keylayout/ listing ==="
    ls_dir "${UNPACK_DIR}/vendor_a.img" "/usr/keylayout"
    echo ""
    echo "=== SYSTEM_A /system/usr/keylayout/ listing ==="
    ls_dir "${UNPACK_DIR}/system_a.img" "/system/usr/keylayout"
    echo ""
    echo "=== VENDOR_A /overlay/ listing ==="
    ls_dir "${UNPACK_DIR}/vendor_a.img" "/overlay"
    echo ""
    echo "=== PRODUCT_A /overlay/ listing ==="
    ls_dir "${UNPACK_DIR}/product_a.img" "/overlay"
    echo ""
    echo "=== VENDOR_A /etc/selinux/ listing ==="
    ls_dir "${UNPACK_DIR}/vendor_a.img" "/etc/selinux"
    echo ""
    echo "=== VENDOR_A /etc/fstab* ==="
    ls_dir "${UNPACK_DIR}/vendor_a.img" "/etc" | grep -i fstab || true
    echo ""
    echo "=== VENDOR_A /etc/audio* ==="
    ls_dir "${UNPACK_DIR}/vendor_a.img" "/etc" | grep -i audio || true
} > "${REPORT}"

# Extract vendor SELinux files for offline secilc verification
for f in vendor_sepolicy.cil plat_pub_versioned.cil plat_sepolicy_vers.txt precompiled_sepolicy; do
    debugfs -R "dump /etc/selinux/${f} ${EXTRACTED_DIR}/vendor_selinux/${f}" "${UNPACK_DIR}/vendor_a.img" 2>/dev/null || true
done

# Extract vendor keylayouts
for kl in $(debugfs -R "ls -p /usr/keylayout" "${UNPACK_DIR}/vendor_a.img" 2>/dev/null | awk -F/ '$6 ~ /\.kl$/ {print $6}'); do
    debugfs -R "dump /usr/keylayout/${kl} ${EXTRACTED_DIR}/keylayouts/vendor_${kl}" "${UNPACK_DIR}/vendor_a.img" 2>/dev/null || true
done

# Extract vendor & product overlay APKs for inspection
for apk in $(debugfs -R "ls -p /overlay" "${UNPACK_DIR}/vendor_a.img" 2>/dev/null | awk -F/ '$6 ~ /\.apk$/ {print $6}'); do
    debugfs -R "dump /overlay/${apk} ${EXTRACTED_DIR}/overlays/vendor_${apk}" "${UNPACK_DIR}/vendor_a.img" 2>/dev/null || true
done
for apk in $(debugfs -R "ls -p /overlay" "${UNPACK_DIR}/product_a.img" 2>/dev/null | awk -F/ '$6 ~ /\.apk$/ {print $6}'); do
    debugfs -R "dump /overlay/${apk} ${EXTRACTED_DIR}/overlays/product_${apk}" "${UNPACK_DIR}/product_a.img" 2>/dev/null || true
done

# Extract key vendor configs
for f in audio_policy_configuration.xml fstab.mt6765 fstab.mt6762; do
    debugfs -R "dump /etc/${f} ${EXTRACTED_DIR}/${f}" "${UNPACK_DIR}/vendor_a.img" 2>/dev/null || true
done

echo "Done! Report written to ${REPORT}"
echo "Extracted vendor_selinux:"
ls -la "${EXTRACTED_DIR}/vendor_selinux"
echo "Extracted keylayouts:"
ls -la "${EXTRACTED_DIR}/keylayouts"
echo "Extracted overlays:"
ls -la "${EXTRACTED_DIR}/overlays"
