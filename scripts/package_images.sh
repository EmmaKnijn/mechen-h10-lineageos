#!/usr/bin/env bash
set -euo pipefail

REMOTE_HOST="${REMOTE_HOST:-root@192.168.106.9}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="${REPO_ROOT}/dist"
UNPACK_DIR="${REPO_ROOT}/work/unpacked"
SYS_NAME="lineage-20.0-mechen-h10-arm64-bvN.img"

mkdir -p "${DIST_DIR}"

echo "=== [1/4] Retrieving compiled system image from ${REMOTE_HOST} ==="
if [[ "${SKIP_FETCH:-0}" != "1" ]]; then
    rsync -avz --progress \
        "${REMOTE_HOST}:/mnt/lineage-src/out-dist/${SYS_NAME}" \
        "${REMOTE_HOST}:/mnt/lineage-src/out-dist/${SYS_NAME}.sha256" \
        "${DIST_DIR}/"
fi

echo "Verifying transfer checksum..."
(cd "${DIST_DIR}" && sha256sum -c <(awk '{print $1 "  '"${SYS_NAME}"'"}' "${SYS_NAME}.sha256"))

echo "=== [2/4] Generating AVB-disabled vbmeta images ==="
# Flags=2 disables verification; Flags=3 disables both hashtree (dm-verity) and verification
avbtool make_vbmeta_image \
    --flags 3 \
    --padding_size 4096 \
    --output "${DIST_DIR}/vbmeta_disabled.img"

avbtool make_vbmeta_image \
    --flags 3 \
    --padding_size 4096 \
    --output "${DIST_DIR}/vbmeta_system_disabled.img"

echo "=== [3/4] Repacking sparse super_lineage20.img (stock vendor_a + LineageOS 20 system_a) ==="
if [[ ! -f "${UNPACK_DIR}/vendor_a.img" ]]; then
    echo "ERROR: ${UNPACK_DIR}/vendor_a.img missing; run scripts/inspect_firmware.sh first." >&2
    exit 1
fi

SYS_SIZE="$(stat -c %s "${DIST_DIR}/${SYS_NAME}")"
VND_SIZE="$(stat -c %s "${UNPACK_DIR}/vendor_a.img")"
GROUP_MAX=4974444544
SUPER_SIZE=4976541696

echo "system_a size: ${SYS_SIZE} bytes"
echo "vendor_a size: ${VND_SIZE} bytes"
echo "combined size: $((SYS_SIZE + VND_SIZE)) / ${GROUP_MAX} bytes"

if (( SYS_SIZE + VND_SIZE > GROUP_MAX )); then
    echo "ERROR: system_a + vendor_a exceeds main_a group limit (${GROUP_MAX} bytes)!" >&2
    exit 1
fi

# Match stock super geometry from work/lpdump_stock.txt, OMITTING product_a/product_b
# because LineageOS 20 GSI symlinks /product -> /system/product (a 0-byte product_a
# causes first_stage_mount to fail mounting ext4 on /product!).
lpmake \
    --metadata-size 65536 \
    --super-name super \
    --metadata-slots 3 \
    --virtual-ab \
    --device "super:${SUPER_SIZE}" \
    --group "main_a:${GROUP_MAX}" \
    --group "main_b:${GROUP_MAX}" \
    --partition "system_a:readonly:${SYS_SIZE}:main_a" \
    --image "system_a=${DIST_DIR}/${SYS_NAME}" \
    --partition "vendor_a:readonly:${VND_SIZE}:main_a" \
    --image "vendor_a=${UNPACK_DIR}/vendor_a.img" \
    --partition "system_b:readonly:0:main_b" \
    --partition "vendor_b:readonly:0:main_b" \
    --sparse \
    --output "${DIST_DIR}/super_lineage20.img"

echo "=== [4/4] Writing dist/SHA256SUMS ==="
(
    cd "${DIST_DIR}"
    sha256sum \
        "${SYS_NAME}" \
        vbmeta_disabled.img \
        vbmeta_system_disabled.img \
        super_lineage20.img \
        > SHA256SUMS
    cat SHA256SUMS
)
ls -lh "${DIST_DIR}"
