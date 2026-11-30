#!/usr/bin/env bash
set -euo pipefail

STAGE="${1:-all}"
JOBS="${JOBS:-32}"
LINEAGE_BRANCH="lineage-22.2"
MISTERZTR_BRANCH="lineage-22.2"
TARGET_BASE="lineage_arm64_bvN4"
OUT_NAME="lineage-22.2-mechen-h10-arm64-bvN4.img"

export USE_CCACHE=1
export CCACHE_EXEC=/usr/bin/ccache
export CCACHE_DIR=/ccache
export CCACHE_COMPRESS=1
export OUT_DIR=/out

ccache -M 45G

do_sync() {
    echo "=== [SYNC 1/3] Initializing LineageOS ${LINEAGE_BRANCH} repo (shallow, git-lfs) ==="
    cd /build
    git config --global user.name "MECHEN H10 Builder"
    git config --global user.email "builder@m404.local"
    git config --global color.ui false
    git lfs install --skip-repo

    if [[ ! -d /build/.repo/manifests ]]; then
        repo init -u https://github.com/LineageOS/android.git -b "${LINEAGE_BRANCH}" --git-lfs --depth=1 </dev/null
    fi

    echo "=== [SYNC 2/3] Installing MisterZtr TrebleDroid local manifest (${MISTERZTR_BRANCH}, Vanilla) ==="
    rm -rf /build/.repo/local_manifests
    git clone --depth=1 -b "${MISTERZTR_BRANCH}" \
        https://github.com/MisterZtr/treble_manifest.git \
        /build/.repo/local_manifests

    # Skip vendor/gapps (unused for Vanilla lineage_arm64_bvN4; saves multi-GB GitLab download)
    sed -i '/vendor\/gapps/d' /build/.repo/local_manifests/manifest.xml
    cat /build/.repo/local_manifests/manifest.xml

    echo "=== [SYNC 3/3] Syncing source tree (with smart missing-project resume & rate-limit retry) ==="
    local attempt=1
    local max_attempts=12
    local sync_jobs=6
    while (( attempt <= max_attempts )); do
        local missing_projects=()
        if [[ -f /build/.repo/project.list ]]; then
            while IFS= read -r p; do
                [[ -z "${p}" ]] && continue
                if [[ ! -d "/build/${p}/.git" && ! -f "/build/${p}/.git" ]]; then
                    missing_projects+=("${p}")
                fi
            done < /build/.repo/project.list
        fi

        if (( ${#missing_projects[@]} > 0 && ${#missing_projects[@]} < 500 )); then
            echo "--- repo sync attempt ${attempt}/${max_attempts} (-j1, ${#missing_projects[@]} missing projects) ---"
            if repo sync -c -j1 --force-sync --no-clone-bundle --no-tags --optimized-fetch --prune "${missing_projects[@]}" \
                && repo sync -l -j8 --force-sync; then
                echo "Sync complete!"
                return 0
            fi
        else
            echo "--- repo sync attempt ${attempt}/${max_attempts} (-j${sync_jobs}, full tree) ---"
            if repo sync -c -j"${sync_jobs}" --force-sync --no-clone-bundle --no-tags --optimized-fetch --prune; then
                echo "Sync complete!"
                return 0
            fi
        fi
        echo "WARNING: repo sync attempt ${attempt} failed (likely GitHub rate limit); cooling down 180s..."
        sleep 180
        sync_jobs=2
        (( attempt >= 3 )) && sync_jobs=1
        attempt=$((attempt + 1))
    done

    echo "ERROR: repo sync failed after ${max_attempts} attempts." >&2
    exit 1
}

do_patch() {
    echo "=== [PATCH 1/4] Applying MisterZtr TrebleDroid + LineageOS 22.2 patches ==="
    cd /build
    git config --global user.name "MECHEN H10 Builder"
    git config --global user.email "builder@m404.local"

    if [[ ! -f /build/LineageOS_gsi/patches/apply-patches.sh ]]; then
        echo "ERROR: /build/LineageOS_gsi/patches/apply-patches.sh missing!" >&2
        exit 1
    fi

    local log_file="/out-dist/patch_lineage22.log"
    : > "${log_file}"

    # Run MisterZtr apply-patches.sh once (idempotent if already applied)
    if [[ ! -f /build/device/phh/treble/lineage_arm64_bvN4.mk ]]; then
        bash /build/LineageOS_gsi/patches/apply-patches.sh . 2>&1 | tee -a "${log_file}"
        if grep -q '### FAILED APPLYING:' "${log_file}"; then
            echo "ERROR: One or more patches failed to apply! Check ${log_file}:" >&2
            grep '### FAILED APPLYING:' "${log_file}" >&2
            exit 1
        fi
    else
        echo "TrebleDroid + personal patches already applied; skipping apply-patches.sh." | tee -a "${log_file}"
    fi

    echo "=== [PATCH 2/4] Applying MECHEN H10 device fixes (Generic.kl, SELinux, init, Bluetooth, ADB) ==="

    # 1. Restore stock MECHEN H10 physical media keys (mtk-kpd scancodes 100/103/108)
    local kl_file="/build/frameworks/base/data/keyboards/Generic.kl"
    if [[ -f "${kl_file}" ]]; then
        sed -i \
            -e 's/^key 100   ALT_RIGHT$/key 100   MEDIA_PLAY_PAUSE/' \
            -e 's/^key 103   DPAD_UP$/key 103   MEDIA_PREVIOUS/' \
            -e 's/^key 108   DPAD_DOWN$/key 108   MEDIA_NEXT/' \
            "${kl_file}"
        grep -E '^key (100|103|108) ' "${kl_file}" | tee -a "${log_file}" || true
    fi

    # 2. Remove duplicate genfscon fuseblk rule conflicting with stock MediaTek vendor_sepolicy.cil
    local genfs_file="/build/device/lineage/sepolicy/common/private/genfs_contexts"
    if [[ -f "${genfs_file}" ]]; then
        sed -i 's|^genfscon fuseblk / u:object_r:vfat:s0$|# MECHEN H10: vendor_sepolicy.cil already defines genfscon fuseblk\n# genfscon fuseblk / u:object_r:vfat:s0|' "${genfs_file}"
        grep -n 'fuseblk' "${genfs_file}" | tee -a "${log_file}" || true
    fi

    # 3. Stock MECHEN H10 kernel 4.19.191 is built without CONFIG_SECURITY_SELINUX_DEVELOP
    #    and returns EINVAL on writes to /sys/fs/selinux/enforce; log error instead of aborting init.
    local selinux_cpp="/build/system/core/init/selinux.cpp"
    if [[ -f "${selinux_cpp}" ]]; then
        sed -i 's/PLOG(FATAL) << "security_setenforce(/PLOG(ERROR) << "security_setenforce(/' "${selinux_cpp}"
        grep -n 'security_setenforce(' "${selinux_cpp}" | tee -a "${log_file}" || true
    fi

    # 4. Guard MediaTek connac1x Bluetooth crash (assertion 'was_validated_' failed) if unpatched upstream
    local bt_ctrl="/build/packages/modules/Bluetooth/system/gd/hci/controller.cc"
    if [[ -f "${bt_ctrl}" ]] && grep -q 'READ_DEFAULT_ERRONEOUS_DATA_REPORTING' "${bt_ctrl}"; then
        if grep -q 'ASSERT(view.GetCommandOpCode() == OpCode::READ_DEFAULT_ERRONEOUS_DATA_REPORTING);' "${bt_ctrl}" \
            && ! grep -B 3 'READ_DEFAULT_ERRONEOUS_DATA_REPORTING);' "${bt_ctrl}" | grep -q 'view.IsValid()'; then
            local log_call='LOG_ERROR("invalid command complete view");'
            if grep -q 'log::error(' "${bt_ctrl}"; then
                log_call='log::error("invalid command complete view");'
            fi
            sed -i "s/ASSERT(view.GetCommandOpCode() == OpCode::READ_DEFAULT_ERRONEOUS_DATA_REPORTING);/if (!view.IsValid()) { ${log_call} return; }\n    ASSERT(view.GetCommandOpCode() == OpCode::READ_DEFAULT_ERRONEOUS_DATA_REPORTING);/" "${bt_ctrl}"
            echo "Patched Bluetooth controller.cc to validate CommandCompleteView before GetCommandOpCode" | tee -a "${log_file}"
        fi
        grep -n -C 4 'read_default_erroneous_data_reporting_handler' "${bt_ctrl}" | tee -a "${log_file}" || true
    fi

    # 5. MECHEN H10 hardware polish:
    #    - Disable non-existent LineageOS notification/battery LED capabilities
    local lineage_cfg="/build/lineage-sdk/lineage/res/res/values/config.xml"
    if [[ -f "${lineage_cfg}" ]]; then
        sed -i 's|<integer name="config_deviceLightCapabilities">[^<]*</integer>|<integer name="config_deviceLightCapabilities">0</integer>|' "${lineage_cfg}"
        grep -n 'config_deviceLightCapabilities' "${lineage_cfg}" | tee -a "${log_file}" || true
    fi

    #    - Honor ro.hardware.vibrator.disabled=true in VibratorManagerService (no vibration motor)
    local vib_svc="/build/frameworks/base/services/core/java/com/android/server/vibrator/VibratorManagerService.java"
    if [[ -f "${vib_svc}" ]] && ! grep -q 'ro.hardware.vibrator.disabled' "${vib_svc}"; then
        sed -i 's|int\[\] vibratorIds = mNativeWrapper.getVibratorIds();|int[] vibratorIds = android.os.SystemProperties.getBoolean("ro.hardware.vibrator.disabled", false) ? null : mNativeWrapper.getVibratorIds();|' "${vib_svc}"
        grep -n 'ro.hardware.vibrator.disabled' "${vib_svc}" | tee -a "${log_file}" || true
    fi

    #    - Honor ro.battery.design_capacity_uah in BatteryService (stock MT6357 reports bogus 294 mAh)
    local bat_svc="/build/frameworks/base/services/core/java/com/android/server/BatteryService.java"
    if [[ -f "${bat_svc}" ]] && ! grep -q 'ro.battery.design_capacity_uah' "${bat_svc}"; then
        sed -i 's|mHealthInfo.batteryFullChargeDesignCapacityUah|android.os.SystemProperties.getInt("ro.battery.design_capacity_uah", mHealthInfo.batteryFullChargeDesignCapacityUah)|g' "${bat_svc}"
        grep -n 'ro.battery.design_capacity_uah' "${bat_svc}" | tee -a "${log_file}" || true
    fi

    #    - Set MECHEN H10 device identity and PRODUCT_NO_CAMERA := true (excludes Aperture cleanly)
    local bvn4_mk="/build/device/phh/treble/lineage_arm64_bvN4.mk"
    if [[ -f "${bvn4_mk}" ]]; then
        if ! grep -q '^PRODUCT_NO_CAMERA :=' "${bvn4_mk}"; then
            sed -i '1i PRODUCT_NO_CAMERA := true' "${bvn4_mk}"
        fi
        sed -i \
            -e 's|^PRODUCT_BRAND := .*|PRODUCT_BRAND := MECHEN|' \
            -e 's|^PRODUCT_SYSTEM_BRAND := .*|PRODUCT_SYSTEM_BRAND := MECHEN|' \
            -e 's|^PRODUCT_MODEL := .*|PRODUCT_MODEL := MECHEN H10|' \
            "${bvn4_mk}"
        if ! grep -q '^PRODUCT_MANUFACTURER :=' "${bvn4_mk}"; then
            cat >> "${bvn4_mk}" <<'ID_EOF'

# MECHEN H10 device identity
PRODUCT_MANUFACTURER := MECHEN
PRODUCT_SYSTEM_MANUFACTURER := MECHEN
PRODUCT_SYSTEM_MODEL := MECHEN H10
PRODUCT_SYSTEM_NAME := m404
ID_EOF
        fi
    fi

    echo "=== [PATCH 3/4] Injecting MECHEN H10 RRO overlay & EXT4/ADB board config ==="
    rm -rf /build/vendor/hardware_overlay/Mechen/H10
    mkdir -p /build/vendor/hardware_overlay/Mechen/H10
    cp -rv /config/overlay/mechen-h10/* /build/vendor/hardware_overlay/Mechen/H10/

    local treble_mk="/build/device/phh/treble/base.mk"
    if ! grep -q 'mechen_h10.mk' "${treble_mk}"; then
        cat >> "${treble_mk}" <<'MK_EOF'

# MECHEN H10 (MT6762/MT6765 k62v1_64_bsp) device customizations
$(call inherit-product, vendor/hardware_overlay/Mechen/H10/mechen_h10.mk)
ifdef WITH_ADB_INSECURE
PRODUCT_SYSTEM_DEFAULT_PROPERTIES += ro.adb.secure=0
endif
MK_EOF
    fi

    local board_mk="/build/device/phh/treble/board-base.mk"
    if ! grep -q 'BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE' "${board_mk}"; then
        cat >> "${board_mk}" <<'BMK_EOF'

# Stock MECHEN H10 kernel 4.19.191 only supports ext4 (no EROFS/F2FS)
BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE := ext4
BMK_EOF
    fi

    echo "=== [PATCH 4/4] Verifying MisterZtr AndroidProducts.mk & lineage_arm64_bvN4 target ==="
    ls -la /build/device/phh/treble/AndroidProducts.mk /build/device/phh/treble/lineage_arm64_bvN4.mk
    echo "Patching complete!"
}

do_build() {
    echo "=== [BUILD 1/3] Setting up LineageOS ${LINEAGE_BRANCH} environment ==="
    cd /build
    set +u
    source /build/build/envsetup.sh
    local release_tag="bp1a"
    if [[ -f /build/vendor/lineage/vars/aosp_target_release ]]; then
        source /build/vendor/lineage/vars/aosp_target_release
        release_tag="${aosp_target_release:-bp1a}"
    fi
    local target="${TARGET_BASE}-${release_tag}-userdebug"
    echo "Lunch target: ${target}"
    lunch "${target}"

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

    local out_img="/out-dist/${OUT_NAME}"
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
