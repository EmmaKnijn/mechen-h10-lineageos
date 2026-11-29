#!/usr/bin/env bash
set -euo pipefail

# Runs INSIDE the lineage20-builder:ubuntu22.04 Docker container on root@192.168.106.9
# Mounts:
#   /build        -> /mnt/lineage-src/lineage-20   (persistent ext4 on /dev/sda1)
#   /out          -> /mnt/lineage-out              (140 GiB RAM tmpfs)
#   /ccache       -> /mnt/lineage-src/ccache       (persistent ext4 on /dev/sda1)
#   /config       -> /mnt/lineage-src/m404-config  (read-only overlay & scripts)
#   /out-dist     -> /mnt/lineage-src/out-dist     (persistent output staging)

STAGE="${1:-all}"
JOBS="${JOBS:-32}"
SYNC_JOBS="${SYNC_JOBS:-16}"

export USE_CCACHE=1
export CCACHE_EXEC=/usr/bin/ccache
export CCACHE_DIR=/ccache
export OUT_DIR=/out
export BUILD_USERNAME=builder
export BUILD_HOSTNAME=m404

git config --global user.name "MECHEN H10 Builder"
git config --global user.email "builder@m404.local"
git config --global color.ui false
git lfs install >/dev/null 2>&1 || true

ccache -M 35G || true
cd /build

do_sync() {
    echo "=== [SYNC 1/3] Initializing LineageOS 20.0 repo (shallow --depth=1) ==="
    if [[ ! -d /build/.repo/manifests ]]; then
        repo init -u https://github.com/LineageOS/android.git -b lineage-20.0 --git-lfs --depth=1
    fi

    echo "=== [SYNC 2/3] Cloning AndyCGYan lineage_build_unified & lineage_patches_unified (lineage-20-td) ==="
    if [[ ! -d /build/lineage_build_unified ]]; then
        git clone --depth=1 -b lineage-20-td https://github.com/AndyCGYan/lineage_build_unified /build/lineage_build_unified
    else
        git -C /build/lineage_build_unified pull --ff-only || true
    fi

    if [[ ! -d /build/lineage_patches_unified ]]; then
        git clone --depth=1 -b lineage-20-td https://github.com/AndyCGYan/lineage_patches_unified /build/lineage_patches_unified
    else
        git -C /build/lineage_patches_unified pull --ff-only || true
    fi

    mkdir -p /build/.repo/local_manifests
    cp -f /build/lineage_build_unified/local_manifests_treble/*.xml /build/.repo/local_manifests/

    echo "=== [SYNC 3/3] Running repo sync (-j${SYNC_JOBS}) ==="
    repo sync -c --force-sync --optimized-fetch --no-tags --no-clone-bundle --prune -j"${SYNC_JOBS}"
    echo "Sync complete! Disk usage:"
    du -sh /build
}

do_patch() {
    echo "=== [PATCH 1/4] Applying AndyCGYan lineage-20-td patch groups ==="
    local log_file="/out-dist/patch_apply.log"
    : > "${log_file}"

    for group in patches_treble_prerequisite patches_treble_td patches_platform patches_treble; do
        echo "--- Applying patch group: ${group} ---" | tee -a "${log_file}"
        local gdir="/build/lineage_patches_unified/${group}"
        shopt -s nullglob
        for proj_dir in "${gdir}"/*; do
            [[ -d "${proj_dir}" ]] || continue
            local project
            project="$(basename "${proj_dir}")"
            if [[ "${group}" == "patches_treble" && "${project}" == "treble_app" ]]; then
                echo "[SKIP] ${group}/${project} (using prebuilt vendor/hardware_overlay/TrebleApp/app.apk)" | tee -a "${log_file}"
                continue
            fi
            local p
            p="$(tr _ / <<<"${project}" | sed -e 's;platform/;;g')"
            [[ "${p}" == "build" ]] && p="build/make"
            [[ "${p}" == "frameworks/proto/logging" ]] && p="frameworks/proto_logging"
            [[ "${p}" == "treble/app" ]] && p="treble_app"
            [[ "${p}" == "vendor/hardware/overlay" ]] && p="vendor/hardware_overlay"
            [[ "${p}" == "vendor/partner/gms" ]] && p="vendor/partner_gms"
            pushd "/build/${p}" >/dev/null
            git clean -fdx >/dev/null
            git reset --hard >/dev/null
            local log_subjects
            log_subjects="$(git log -n 300 --format=%s)"
            for patch in "${proj_dir}"/*.patch; do
                local subj
                subj="$(git mailinfo /dev/null /dev/null < "${patch}" 2>/dev/null | sed -n 's/^Subject: //p' | head -n 1)"
                if [[ -n "${subj}" ]] && grep -Fq "${subj}" <<<"${log_subjects}"; then
                    echo "[ALREADY] ${p}: $(basename "${patch}")" | tee -a "${log_file}"
                elif git apply --check "${patch}" >/dev/null 2>&1; then
                    git am "${patch}" 2>&1 | tee -a "${log_file}"
                elif git apply -R --check "${patch}" >/dev/null 2>&1; then
                    echo "[ALREADY] ${p}: $(basename "${patch}")" | tee -a "${log_file}"
                elif patch -f -p1 --dry-run < "${patch}" >/dev/null 2>&1; then
                    git am "${patch}" || true
                    patch -f -p1 < "${patch}"
                    git add -u
                    git am --continue 2>&1 | tee -a "${log_file}"
                else
                    echo "Failed applying ${patch} in ${p}" | tee -a "${log_file}"
                    exit 1
                fi
            done
            popd >/dev/null
        done
        shopt -u nullglob
    done

    echo "=== [PATCH 2/4] Applying MECHEN H10 physical media keylayout & SELinux vendor compat ==="
    local gkl="/build/frameworks/base/data/keyboards/Generic.kl"
    sed -i -E \
        -e 's/^(key 100[[:space:]]+).*/\1MEDIA_PLAY_PAUSE/' \
        -e 's/^(key 103[[:space:]]+).*/\1MEDIA_PREVIOUS/' \
        -e 's/^(key 108[[:space:]]+).*/\1MEDIA_NEXT/' \
        "${gkl}"
    echo "Updated Generic.kl lines:" | tee -a "${log_file}"
    grep -E '^key (100|103|108) ' "${gkl}" | tee -a "${log_file}"

    # Avoid genfscon fuseblk conflict with stock MTK Android 12 vendor_sepolicy.cil
    # (stock vendor defines: genfscon fuseblk / u:object_r:fuseblk:s0)
    local lineage_genfs="/build/device/lineage/sepolicy/common/private/genfs_contexts"
    if [[ -f "${lineage_genfs}" ]] && grep -q '^genfscon fuseblk ' "${lineage_genfs}"; then
        sed -i '/^genfscon fuseblk /s/^/# [MECHEN H10 vendor compat] /' "${lineage_genfs}"
        echo "Commented out conflicting genfscon fuseblk in ${lineage_genfs}" | tee -a "${log_file}"
    fi

    # Stock MECHEN H10 kernel 4.19.191 has CONFIG_SECURITY_SELINUX_DEVELOP disabled and
    # returns EINVAL on writes to /sys/fs/selinux/enforce; do not fatal-reboot init on it.
    local init_selinux="/build/system/core/init/selinux.cpp"
    if [[ -f "${init_selinux}" ]] && grep -q 'PLOG(FATAL) << "security_setenforce("' "${init_selinux}"; then
        sed -i 's/PLOG(FATAL) << "security_setenforce("/PLOG(ERROR) << "security_setenforce("/' "${init_selinux}"
        echo "Patched init/selinux.cpp to log error instead of fatal on security_setenforce EINVAL" | tee -a "${log_file}"
    fi

    echo "=== [PATCH 3/4] Injecting MECHEN H10 RRO overlay & board/product config ==="
    rm -rf /build/vendor/hardware_overlay/Mechen/H10
    mkdir -p /build/vendor/hardware_overlay/Mechen/H10
    cp -rv /config/overlay/mechen-h10/* /build/vendor/hardware_overlay/Mechen/H10/
    rm -f /build/vendor/hardware_overlay/Mechen/H10/Android.bp

    local treble_mk="/build/device/phh/treble/base.mk"
    if ! grep -q 'mechen_h10.mk' "${treble_mk}"; then
        cat >> "${treble_mk}" <<'MK_EOF'

# MECHEN H10 (MT6762/MT6765 k62v1_64_bsp) device customizations
$(call inherit-product, vendor/hardware_overlay/Mechen/H10/mechen_h10.mk)
MK_EOF
    fi

    local board_mk="/build/device/phh/treble/board-base.mk"
    if ! grep -q 'BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE' "${board_mk}"; then
        cat >> "${board_mk}" <<'BMK_EOF'

# Stock MECHEN H10 kernel 4.19.191 only supports ext4 (no EROFS/F2FS)
BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE := ext4
BMK_EOF
    fi

    echo "=== [PATCH 4/4] Generating LineageOS TrebleDroid product makefiles ==="
    (cd /build/device/phh/treble && bash generate.sh lineage)
    echo "Patching complete!"
}

do_build() {
    echo "=== [BUILD 1/3] Setting up LineageOS 20 environment (lineage_arm64_bvN-userdebug) ==="
    set +u
    source /build/build/envsetup.sh
    lunch lineage_arm64_bvN-userdebug

    echo "=== [BUILD 2/3] Compiling systemimage (-j${JOBS}, WITH_ADB_INSECURE=true) ==="
    local start_ts
    start_ts="$(date +%s)"
    WITH_ADB_INSECURE=true m -j"${JOBS}" systemimage
    local end_ts
    end_ts="$(date +%s)"
    set -u
    echo "Build completed in $((end_ts - start_ts)) seconds ($(((end_ts - start_ts)/60))m $(((end_ts - start_ts)%60))s)!"

    echo "=== [BUILD 3/3] Staging raw ext4 system.img to /out-dist ==="
    local built_img
    built_img="$(find /out/target/product -maxdepth 2 -name system.img | head -n 1)"
    if [[ -z "${built_img}" || ! -f "${built_img}" ]]; then
        echo "ERROR: system.img not found under /out/target/product!" >&2
        exit 1
    fi

    local out_img="/out-dist/lineage-20.0-mechen-h10-arm64-bvN.img"
    if file "${built_img}" | grep -qi "Android sparse image"; then
        echo "Converting sparse ${built_img} -> raw ext4 ${out_img}..."
        /out/host/linux-x86/bin/simg2img "${built_img}" "${out_img}"
    else
        echo "Copying raw ${built_img} -> ${out_img}..."
        cp -f "${built_img}" "${out_img}"
    fi

    ls -lh "${out_img}"
    file "${out_img}"
    sha256sum "${out_img}" | tee "${out_img}.sha256"
}

case "${STAGE}" in
    sync)  do_sync ;;
    patch) do_patch ;;
    build) do_build ;;
    all)   do_sync && do_patch && do_build ;;
    *)     echo "Usage: $0 {sync|patch|build|all}" >&2; exit 2 ;;
esac
