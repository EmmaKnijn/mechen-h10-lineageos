#!/usr/bin/env bash
set -euo pipefail

STAGE="${1:-all}"
JOBS="${JOBS:-32}"
LINEAGE_BRANCH="lineage-23.2"
MISTERZTR_BRANCH="lineage-23.2"
TARGET_BASE="lineage_arm64_bvN4"
OUT_NAME="lineage-23.2-mechen-h10-arm64-bvN4.img"

export USE_CCACHE=1
export CCACHE_EXEC=/usr/bin/ccache
export CCACHE_DIR=/ccache
export CCACHE_COMPRESS=1
export OUT_DIR=out

ccache -M 45G

do_sync() {
    echo "=== [SYNC 1/3] Initializing LineageOS ${LINEAGE_BRANCH} repo (shallow, git-lfs) ==="
    cd /build
    git config --global user.name "MECHEN H10 Builder"
    git config --global user.email "builder@m404.local"
    git config --global color.ui false
    git lfs install --skip-repo

    # Always run repo init to switch branch cleanly (works both fresh and when seeded from lineage-22/.repo)
    repo init -u https://github.com/LineageOS/android.git -b "${LINEAGE_BRANCH}" --git-lfs --depth=1 </dev/null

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
    local sync_jobs=8
    while (( attempt <= max_attempts )); do
        local missing_projects=()
        if (( attempt > 1 )) && [[ -f /build/.repo/project.list ]]; then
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
                && repo sync -l -j16 --force-sync; then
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
    echo "=== [PATCH 1/4] Applying MisterZtr TrebleDroid + staging + LineageOS 23.2 patches ==="
    cd /build
    git config --global user.name "MECHEN H10 Builder"
    git config --global user.email "builder@m404.local"

    if [[ ! -f /build/LineageOS_gsi/patches/apply-patches.sh ]]; then
        echo "ERROR: /build/LineageOS_gsi/patches/apply-patches.sh missing!" >&2
        exit 1
    fi

    local log_file="/out-dist/patch_lineage23.log"
    : > "${log_file}"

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

    echo "=== [PATCH 2/4] Applying MECHEN H10 device fixes & dedicated DAP cleanup ==="

    # 1. Stock Generic.kl parity (ODM carryover scancodes 100/103/108)
    local kl_file="/build/frameworks/base/data/keyboards/Generic.kl"
    if [[ -f "${kl_file}" ]]; then
        sed -i \
            -e 's/^key 100   ALT_RIGHT$/key 100   MEDIA_PLAY_PAUSE/' \
            -e 's/^key 103   DPAD_UP$/key 103   MEDIA_PREVIOUS/' \
            -e 's/^key 108   DPAD_DOWN$/key 108   MEDIA_NEXT/' \
            "${kl_file}"
        grep -E '^key (100|103|108) ' "${kl_file}" | tee -a "${log_file}" || true
    fi

    # 2. Remove duplicate genfscon fuseblk rule if present
    local genfs_file="/build/device/lineage/sepolicy/common/private/genfs_contexts"
    if [[ -f "${genfs_file}" ]]; then
        sed -i 's|^genfscon fuseblk / u:object_r:vfat:s0$|# MECHEN H10: vendor_sepolicy.cil already defines genfscon fuseblk\n# genfscon fuseblk / u:object_r:vfat:s0|' "${genfs_file}"
        grep -n 'fuseblk' "${genfs_file}" | tee -a "${log_file}" || true
    fi

    # 3. Stock 4.19.191 kernel returns EINVAL on /sys/fs/selinux/enforce writes; log instead of aborting init
    local selinux_cpp="/build/system/core/init/selinux.cpp"
    if [[ -f "${selinux_cpp}" ]]; then
        sed -i 's/PLOG(FATAL) << "security_setenforce(/PLOG(ERROR) << "security_setenforce(/' "${selinux_cpp}"
        grep -n 'security_setenforce(' "${selinux_cpp}" | tee -a "${log_file}" || true
    fi

    # 4. Guard MediaTek connac1x Bluetooth crash (assertion 'was_validated_' failed) in controller.cc / controller_impl.cc
    for bt_ctrl in \
        /build/packages/modules/Bluetooth/system/gd/hci/controller.cc \
        /build/packages/modules/Bluetooth/system/gd/hci/controller_impl.cc; do
        if [[ -f "${bt_ctrl}" ]] && grep -q 'READ_DEFAULT_ERRONEOUS_DATA_REPORTING' "${bt_ctrl}"; then
            if grep -q 'ASSERT(view.GetCommandOpCode() == OpCode::READ_DEFAULT_ERRONEOUS_DATA_REPORTING);' "${bt_ctrl}" \
                && ! grep -B 3 'READ_DEFAULT_ERRONEOUS_DATA_REPORTING);' "${bt_ctrl}" | grep -q 'view.IsValid()'; then
                local log_call='LOG_ERROR("invalid command complete view");'
                if grep -q 'log::error(' "${bt_ctrl}"; then
                    log_call='log::error("invalid command complete view");'
                fi
                sed -i "s/ASSERT(view.GetCommandOpCode() == OpCode::READ_DEFAULT_ERRONEOUS_DATA_REPORTING);/if (!view.IsValid()) { ${log_call} return; }\n    ASSERT(view.GetCommandOpCode() == OpCode::READ_DEFAULT_ERRONEOUS_DATA_REPORTING);/" "${bt_ctrl}"
                echo "Patched ${bt_ctrl} to validate CommandCompleteView before GetCommandOpCode" | tee -a "${log_file}"
            fi
            grep -n -C 3 'read_default_erroneous_data_reporting_handler' "${bt_ctrl}" | tee -a "${log_file}" || true
        fi
    done

    # 4a. Handle MediaTek MT6762 CommandStatus(UNKNOWN_HCI_COMMAND) for standard opcodes expecting
    #     CommandComplete (e.g. READ_DEFAULT_ERRONEOUS_DATA_REPORTING 0x0c5a) instead of aborting.
    local hci_layer="/build/packages/modules/Bluetooth/system/gd/hci/hci_layer.cc"
    if [[ -f "${hci_layer}" ]] && grep -q 'if ((is_vendor_specific && (is_status && waiting_for == WaitingFor::COMPLETE) &&' "${hci_layer}"; then
        sed -i \
            -e 's/bool is_vendor_specific =/[[maybe_unused]] bool is_vendor_specific =/' \
            -e 's/if ((is_vendor_specific && (is_status && waiting_for == WaitingFor::COMPLETE) &&/if (((is_status \&\& waiting_for == WaitingFor::COMPLETE) \&\&/' \
            "${hci_layer}"
        echo "Patched ${hci_layer} to handle UNKNOWN_HCI_COMMAND CommandStatus for non-vendor opcodes" | tee -a "${log_file}"
        grep -n -C 3 'UNKNOWN_HCI_COMMAND' "${hci_layer}" | tee -a "${log_file}" || true
    fi

    # 4b. Use prebuilt vendor/hardware_overlay/TrebleApp/app.apk (avoid requiring separate Gradle build)
    local treble_app_mk="/build/vendor/hardware_overlay/TrebleApp/Android.mk"
    if [[ -f "${treble_app_mk}" && -f /build/vendor/hardware_overlay/TrebleApp/app.apk ]]; then
        sed -i 's|LOCAL_SRC_FILES := ../../../treble_app/TrebleApp.apk|LOCAL_SRC_FILES := app.apk|' "${treble_app_mk}"
    fi

    # 4c. Keep MECHEN H10 identity after rw-system.sh vendor prop copy
    local rw_sys="/build/device/phh/treble/rw-system.sh"
    if [[ -f "${rw_sys}" ]] && ! grep -q 'MECHEN H10 identity override' "${rw_sys}"; then
        cat >> "${rw_sys}" <<'RW_EOF'

# MECHEN H10 identity override (prevent alps / k62v1_64_bsp from replacing MECHEN H10)
if [ "$(getprop ro.product.vendor.device)" = "k62v1_64_bsp" ]; then
    resetprop_phh ro.product.brand "MECHEN"
    resetprop_phh ro.product.system.brand "MECHEN"
    resetprop_phh ro.product.manufacturer "MECHEN"
    resetprop_phh ro.product.system.manufacturer "MECHEN"
    resetprop_phh ro.product.model "MECHEN H10"
    resetprop_phh ro.product.system.model "MECHEN H10"
    resetprop_phh ro.product.system_ext.model "MECHEN H10"
    resetprop_phh ro.product.product.model "MECHEN H10"
fi
RW_EOF
    fi

    # 5. Disable non-existent LineageOS notification/battery LED capabilities
    local lineage_cfg="/build/lineage-sdk/lineage/res/res/values/config.xml"
    if [[ -f "${lineage_cfg}" ]]; then
        sed -i 's|<integer name="config_deviceLightCapabilities">[^<]*</integer>|<integer name="config_deviceLightCapabilities">0</integer>|' "${lineage_cfg}"
        grep -n 'config_deviceLightCapabilities' "${lineage_cfg}" | tee -a "${log_file}" || true
    fi

    # 6. Honor ro.hardware.vibrator.disabled=true in VibratorManagerService (no vibration motor)
    local vib_svc="/build/frameworks/base/services/core/java/com/android/server/vibrator/VibratorManagerService.java"
    if [[ -f "${vib_svc}" ]] && ! grep -q 'ro.hardware.vibrator.disabled' "${vib_svc}"; then
        sed -i 's|int\[\] vibratorIds = mNativeWrapper.getVibratorIds();|int[] vibratorIds = android.os.SystemProperties.getBoolean("ro.hardware.vibrator.disabled", false) ? null : mNativeWrapper.getVibratorIds();|' "${vib_svc}"
        grep -n 'ro.hardware.vibrator.disabled' "${vib_svc}" | tee -a "${log_file}" || true
    fi

    # 7. Honor ro.battery.design_capacity_uah in BatteryService (stock MT6357 reports 294000 instead of 2940000)
    local bat_svc="/build/frameworks/base/services/core/java/com/android/server/BatteryService.java"
    if [[ -f "${bat_svc}" ]] && ! grep -q 'ro.battery.design_capacity_uah' "${bat_svc}"; then
        sed -i 's|mHealthInfo.batteryFullChargeDesignCapacityUah|android.os.SystemProperties.getInt("ro.battery.design_capacity_uah", mHealthInfo.batteryFullChargeDesignCapacityUah)|g' "${bat_svc}"
        grep -n 'ro.battery.design_capacity_uah' "${bat_svc}" | tee -a "${log_file}" || true
    fi

    # 8. Dedicated DAP: cleanly strip Phone (Dialer), Contacts, Calendar (Etar), and SMS (Messaging)
    python3 - <<'PY_EOF' | tee -a "${log_file}"
import glob, os, re

remove_pkgs = {"Dialer", "Contacts", "Etar", "Messaging", "messaging"}
patterns = [
    "/build/vendor/lineage/config/*.mk",
    "/build/build/make/target/product/*.mk",
    "/build/device/phh/treble/*.mk",
]
for pat in patterns:
    for path in sorted(glob.glob(pat)):
        with open(path, "r", encoding="utf-8", errors="ignore") as f:
            lines = f.readlines()
        new_lines = []
        changed = False
        for line in lines:
            m = re.match(r'^(\s*)([A-Za-z0-9_.-]+)(\s*\\?\s*)$', line)
            if m and m.group(2) in remove_pkgs:
                # Replace with empty continuation comment-safe: if line ended with \, keep empty continuation or strip cleanly
                if m.group(3).strip() == '\\':
                    # Remove this entry while preserving continuation from previous line
                    changed = True
                    continue
                else:
                    # Last entry in a multi-line += block: strip trailing \ from previous line if present
                    if new_lines and new_lines[-1].rstrip().endswith('\\'):
                        new_lines[-1] = re.sub(r'\s*\\\s*$', '\n', new_lines[-1])
                    changed = True
                    continue
            new_lines.append(line)
        if changed:
            with open(path, "w", encoding="utf-8") as f:
                f.writelines(new_lines)
            print(f"Stripped DAP-excluded packages from {path}")
PY_EOF

    # 9. Set MECHEN H10 device identity and PRODUCT_NO_CAMERA := true (excludes Aperture)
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

    echo "=== [PATCH 3/4] Injecting MECHEN H10 RRO overlay, MechenUpdater & EXT4/ADB board config ==="
    rm -rf /build/vendor/hardware_overlay/Mechen/H10
    mkdir -p /build/vendor/hardware_overlay/Mechen/H10
    cp -rv /config/overlay/mechen-h10/* /build/vendor/hardware_overlay/Mechen/H10/
    if [[ -d /config/apps/MechenUpdater ]]; then
        mkdir -p /build/vendor/hardware_overlay/Mechen/H10/apps/MechenUpdater
        cp -rv /config/apps/MechenUpdater/* /build/vendor/hardware_overlay/Mechen/H10/apps/MechenUpdater/
    fi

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
    local release_tag="bp4a"
    if [[ -f /build/vendor/lineage/vars/aosp_target_release ]]; then
        source /build/vendor/lineage/vars/aosp_target_release
        release_tag="${aosp_target_release:-bp4a}"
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
    built_img="$(find "${OUT_DIR}/target/product" -maxdepth 2 -name system.img | head -n 1)"
    if [[ -z "${built_img}" || ! -f "${built_img}" ]]; then
        echo "ERROR: system.img not found under ${OUT_DIR}/target/product!" >&2
        exit 1
    fi

    local out_img="/out-dist/${OUT_NAME}"
    if file "${built_img}" | grep -qi "Android sparse image"; then
        echo "Converting sparse ${built_img} -> raw ext4 ${out_img}..."
        "${OUT_DIR}/host/linux-x86/bin/simg2img" "${built_img}" "${out_img}"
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
