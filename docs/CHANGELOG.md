# Changelog — MECHEN H10 (`m404`) LineageOS

All notable builds, device fixes, and verification milestones across the MECHEN H10 (`MT6762` / `MT6765`, `k62v1_64_bsp`) LineageOS branches are documented in this file.

> See [`process.md`](process.md) for the complete engineering, reverse-engineering, and flashing log.

---

## `lineage-23` — LineageOS 23.2 (Android 16 QPR2 / API 36.1)

### `23.2-20261201-VANILLA-EXT4-GSI` (`BP4A.251205.006`) — Final v1.0 Release (`lineage23-build-v1`)
- **Bundled FOSS Store & Material You Updater**:
  - Added prebuilt **Droid-ify `v0.7.8`** (`com.looker.droidify`) via [`overlay/mechen-h10/prebuilts/Droidify/`](../overlay/mechen-h10/prebuilts/Droidify/) to `/system/product/app/Droidify/Droidify.apk`.
  - Built and bundled **MechenUpdater** (`one.knijn.mechenupdater`, v1.0.0) from [`apps/MechenUpdater/`](../apps/MechenUpdater/) into `/system/system_ext/priv-app/MechenUpdater/MechenUpdater.apk` with [`privapp-permissions-mechen-updater.xml`](../apps/MechenUpdater/privapp-permissions-mechen-updater.xml) at `/system/system_ext/etc/permissions/`, supporting GitHub Releases discovery, strict SHA-256 verification, zero-risk `.img.gz` DSU testing, Virtual A/B `update_engine` OTAs, and offline fastboot export.
- **Automated Offline & Live QA Suites**:
  - Added [`scripts/test_edgecases_offline.sh`](../scripts/test_edgecases_offline.sh) (47 checks covering Linux `4.19.191` ext4 compatibility, `com.android.bt.capex` inner `apex_payload.img`, `libbluetooth_jni.so` HIDL 1.1 & `controller_impl.cc` guard, identity/prop truncation, `Generic.kl`, 15 DAP unavailable features, excluded apps, SELinux `31.0.cil`, `super` geometry/headroom, `vbmeta` `Flags: 3`, and `SHA256SUMS`) — **47/47 PASSED** (`0` failed, `0` warnings).
  - Added [`scripts/test_live_device.sh`](../scripts/test_live_device.sh) for live ADB post-flash regression checks (boot completion, zero tombstones/crashes, Bluetooth toggle & HCI, identity/DAP properties, SELinux, vendor HALs, and NVRAM/NVDATA mounts).
- **Compressed GitHub Release Assets (< 2 GiB limit)**:
  - Packaged `.img.xz` archives (`< 1 GiB` each) for all `super_lineage{20,21,22,23}.img` and raw system images, plus `lineage-23.2-mechen-h10-arm64-bvN4.img.gz` (`1.2 GiB`) for zero-risk `MechenUpdater` DSU testing.
- **Final v1.0 Artifacts (`dist/SHA256SUMS` & Compressed Release Archives)**:
  - `lineage-23.2-mechen-h10-arm64-bvN4.img` (`2,702,639,104` B / `2.6 GiB` ext4): `daba9f9cab7b719e69b992b54d35a515a5253008db6288efdc51f7907950e696`
  - `lineage-23.2-mechen-h10-arm64-bvN4.img.xz` (`1,018,002,496` B / `971 MiB`): `5b887309e806f02147b36c4be6e1bc2043cfcc682f4664fd377f0daac54f0422`
  - `lineage-23.2-mechen-h10-arm64-bvN4.img.gz` (`1,242,176,461` B / `1.2 GiB`, DSU): `91a2d6ac99ac5d1ba76f6df7c442fdc52950776850a82da4a8c1661323938043`
  - `super_lineage23.img` (`3,001,340,692` B / `2.8 GiB` sparse, `1,814 MiB` headroom): `8aa806376379a2c6d95e98bb1ddd21000249046809eb6eaefd0cb8fc21d39b8f`
  - `super_lineage23.img.xz` (`1,052,612,828` B / `1,004 MiB`): `8788ed4c871641834fa6baa09de168ba8ca474131e12bb296ffdc40c4055d59d`
  - `vbmeta_disabled.img` / `vbmeta_system_disabled.img` (`4,096` B, `Flags: 3`): `f2f8e86ff804ec03806e03a73b9f0a56ce01256b76b5e7fc24d5b5a410db0c09`

### `23.2-20261201-VANILLA-EXT4-GSI` (`BP4A.251205.006`) — Bluetooth HCI Fix Rebuild (`lineage23-build-btfix`, *Live-Verified Working*)
- **Bluetooth HCI `UNKNOWN_HCI_COMMAND` Fix (`packages/modules/Bluetooth/system/gd/hci/hci_layer.cc`)**:
  - Added step `# 4a.` in [`scripts/remote_build_lineage23.sh`](../scripts/remote_build_lineage23.sh) to drop the `is_vendor_specific &&` guard on `ErrorCode::UNKNOWN_HCI_COMMAND` (marking `is_vendor_specific` `[[maybe_unused]]` for `-Werror,-Wunused-variable`).
  - Resolves the `8/8` `SIGABRT` `com.android.bluetooth` crash-loop seen on `23.2-20261130` where MediaTek MT6762/MT6765 returns `CommandStatus(UNKNOWN_HCI_COMMAND)` instead of `CommandComplete` for standard opcode `READ_DEFAULT_ERRONEOUS_DATA_REPORTING (0x0c5a)`, allowing it to fall through to Android's synthetic `CommandComplete` handler (guarded safely by `controller_impl.cc`).
- **DAP Package Cleanup**:
  - Stripped leftover lowercase `messaging` package alongside `Dialer`, `Contacts`, `Etar`, `Messaging`, and `Aperture`.
- **Build & Verification**:
  - Incremental rebuild (`lineage23-build-btfix`): `23,592 / 23,592` targets in `38m 46s`.
  - Passed 6/6 offline checks (`e2fsck -fn` `0` errors, `debugfs` verification confirming `Aperture`/`Dialer`/`Contacts`/`Etar`/`messaging` absent, `1,833 MiB` `super` headroom, `avbtool`, `lpdump`, and Android 16 `secilc` merge against stock `VNDK 31` `vendor_a`).
  - Confirmed updated `libbluetooth_jni.so` (`884954fc...`, changed from `9cdcfc2f...`) inside `com.android.bt.capex`.
- **Live Hardware Verification**:
  - Dirty-flashing `23.2-20261201` over `23.2-20261130` triggered RescueParty and required a Factory Data Reset; after the Factory Data Reset, `23.2-20261201-VANILLA-EXT4-GSI` booted cleanly and **Bluetooth is live-verified working** on the MECHEN H10.
- **Artifacts (`dist/SHA256SUMS`)**:
  - `lineage-23.2-mechen-h10-arm64-bvN4.img` (`2,683,506,688` B / `2.5 GiB` ext4): `83a3164954132ccc632bcaf2ce5628355e9d45a43c0a67eeeb59322975ddc712`
  - `super_lineage23.img` (`2,982,236,880` B / `2.8 GiB` sparse): `4bab25813e40cba89d6810c88e270225723b6668b6d2798400f74f201a2a11ca`
  - `vbmeta_disabled.img` / `vbmeta_system_disabled.img` (`4,096` B, `Flags: 3`): `f2f8e86ff804ec03806e03a73b9f0a56ce01256b76b5e7fc24d5b5a410db0c09`

### `23.2-20261130-VANILLA-EXT4-GSI` (`BP4A.251205.006`) — Initial Android 16 QPR2 Bring-Up
- **Upstream & Build Pipeline**:
  - Upgraded to `MisterZtr/LineageOS_gsi` (`lineage-23.2` + `trebledroid-staging`, `lineage_arm64_bvN4-bp4a-userdebug`) and compiled 100% in RAM (`197,623 / 197,623` targets in `3h 25m 18s`).
  - Solved Android 16 Soong's relative `OUT_DIR=out` requirement by mounting `tmpfs` at `/build/out`.
  - Switched `vendor/hardware_overlay/TrebleApp/Android.mk` to prebuilt `app.apk`.
- **Device & DAP Customizations**:
  - Updated `connac1x` `CommandCompleteView` validation guard for `packages/modules/Bluetooth/system/gd/hci/controller_impl.cc`.
  - Added Android 15/16's 5 granular `telephony.*` `<unavailable-feature>` entries (`calling`, `data`, `messaging`, `radio.access`, `subscription`) to [`overlay/mechen-h10/permissions/mechen_h10_wifi_only.xml`](../overlay/mechen-h10/permissions/mechen_h10_wifi_only.xml).
  - Appended a `k62v1_64_bsp` override to `device/phh/treble/rw-system.sh` so `MECHEN` / `MECHEN H10` identity survives boot-time vendor property copying.
  - Stripped `Dialer`, `Contacts`, `Etar`, `Messaging`, and `Aperture` (`PRODUCT_NO_CAMERA := true`).
- **Live Triage**:
  - Booted cleanly on-device (`0` non-BT crashes; display, touch, accelerometer, 32-bit PCM audio, 2.4/5 GHz Wi-Fi, battery design capacity, and ADB working).
  - Isolated `hci_layer.cc:280` `READ_DEFAULT_ERRONEOUS_DATA_REPORTING (0x0c5a)` Bluetooth crash-loop and leftover `messaging` package (fixed in `23.2-20261201`).
- **Initial Artifacts**:
  - `lineage-23.2-mechen-h10-arm64-bvN4.img`: `ff1b25d09e1d3a4af0610379c6356498618f08e837158e22a5638ec1409e3246`
  - `super_lineage23.img`: `26625568e1e6232860420a01560d22db4a786e0ed7c5efacd92945e2daea4fcb`

---

## `lineage-22` — LineageOS 22.2 (Android 15 QPR2 / API 35)

### `22.2-20261130-VANILLA-EXT4-GSI` (`BP1A.250505.005`) — Fully Verified Daily Driver
- **Upstream Transition (`MisterZtr/LineageOS_gsi`)**:
  - Transitioned from `AndyCGYan` to `MisterZtr/LineageOS_gsi` (`lineage-22.2`, `lineage_arm64_bvN4-bp1a-userdebug`, native Vanilla + EXT4).
  - Added [`scripts/remote_build_lineage22.sh`](../scripts/remote_build_lineage22.sh) skipping `vendor/gapps` and implementing smart missing-project `repo sync` retries.
  - Proactively patched `packages/modules/Bluetooth/system/gd/hci/controller.cc` (`log::error("invalid command complete view")`), enabling zero-crash Bluetooth + LDAC on first boot.
- **MECHEN H10 Dedicated DAP Polish**:
  - Set `MECHEN` / `MECHEN H10` / `m404` device identity and added [`overlay/mechen-h10/system.prop`](../overlay/mechen-h10/system.prop) (`ro.product.marketname=MECHEN H10`, `bluetooth.device.default_name=MECHEN H10`).
  - Added [`overlay/mechen-h10/permissions/mechen_h10_wifi_only.xml`](../overlay/mechen-h10/permissions/mechen_h10_wifi_only.xml) and RRO config overrides to strip non-existent telephony, ambient light/proximity sensors, and all 9 camera/flash features (`PRODUCT_NO_CAMERA := true` excludes `Aperture` and hides the Flashlight QS tile).
  - Disabled non-existent notification/battery LEDs (`config_deviceLightCapabilities=0`, `config_intrusiveNotificationLed=false`).
  - Patched `VibratorManagerService.java` (`ro.hardware.vibrator.disabled=true`) so `hasVibrator()` returns `false` with zero HAL wait.
  - Patched `BatteryService.java` (`ro.battery.design_capacity_uah=2940000`) to fix the stock MT6357 kernel's `10×` typo (`294000` µAh -> `2,940 mAh`).
  - Wired `WITH_ADB_INSECURE` (`ro.adb.secure=0`).
- **Build & Verification**:
  - Clean build (`184,649` targets in `2h 46m 03s`, plus incremental polish rebuilds `23m 57s` and `7m 33s`).
  - Passed 6/6 offline checks (`1,889 MiB` `super` headroom, `secilc` `0` errors) and full live hardware verification on-device (`0` crashes, Bluetooth/LDAC, 2.4/5 GHz Wi-Fi, 32-bit PCM audio, microSD, USB-C DAC, `2,940 mAh` battery capacity, `0` vibrators).
- **Artifacts (`dist/SHA256SUMS`)**:
  - `lineage-22.2-mechen-h10-arm64-bvN4.img` (`2,624,835,584` B / `2.5 GiB` ext4): `368e2c8a32547e749957667aeee01721b817636ff2f85f8392b1acf33a5611a4`
  - `super_lineage22.img` (`2,955,610,472` B / `2.8 GiB` sparse): `5b964365abccd3bc18f3eba49860abf954ef753ed590a3d5693dc30850b28444`

---

## `lineage-21` — LineageOS 21.0 (Android 14 / API 34)

### `21.0-20261130-UNOFFICIAL-arm64_bvN` (`AP2A.240905.003`) — Android 14 Upgrade & BT Fix
- **Upstream & Overlay Updates**:
  - Upgraded to `AndyCGYan/lineage_build_unified` (`lineage-21-td`, `lineage_arm64_bvN-ap2a-userdebug`) via [`scripts/remote_build_lineage21.sh`](../scripts/remote_build_lineage21.sh).
  - Removed deprecated `config_wifi_tcp_buffers` from [`overlay/mechen-h10/res/values/config.xml`](../overlay/mechen-h10/res/values/config.xml) (`0` `idmap` warnings) and added `ro.dalvik.vm.enable_uffd_gc=false` in [`overlay/mechen-h10/mechen_h10.mk`](../overlay/mechen-h10/mechen_h10.mk).
- **Android 14 Bluetooth Fix**:
  - Diagnosed and fixed `com.android.bluetooth` `controller.cc:454` (`assertion 'was_validated_' failed` in `read_default_erroneous_data_reporting_handler()`) on MediaTek `connac1x`.
- **Build & Verification**:
  - Initial build (`179,030 / 179,030` targets in `2h 14m 30s`) + incremental BT fix rebuild (~9m).
  - Passed 6/6 offline checks (`2,047 MiB` `super` headroom, `secilc` `0` errors) and live verification (`0` crashes, Bluetooth/LDAC, 2.4/5 GHz Wi-Fi, 32-bit PCM audio, 3.5mm jack, microSD, external USB-C DAC).
- **Artifacts (`dist/SHA256SUMS`)**:
  - `lineage-21.0-mechen-h10-arm64-bvN.img` (`2,458,247,168` B / `2.3 GiB` ext4): `68e4757f5da7da3b45f7d1d28e9f3314968e414b9d5d1f95e7cb7cb7d5b26b1f`
  - `super_lineage21.img` (`2,791,504,316` B / `2.6 GiB` sparse): `04cc33d9a3533bb2c6bdfd720ab13a5983dea46d6a432c89e8fa4da20ccea282`

---

## `lineage-20` — LineageOS 20.0 (Android 13 / API 33)

### `20.0-20261129-UNOFFICIAL-arm64_bvN` (`TQ3A.230901.001`) — Initial Bring-Up
- **Firmware Reverse-Engineering & Architecture**:
  - Analyzed stock `R04A_62_3_32_4inch_M404_M_20250711/` (`MT6762` / `MT6765`, `k62v1_64_bsp`, Linux `4.19.191`, Android 12 `VNDK 31` `vendor_a`) via [`scripts/inspect_firmware.sh`](../scripts/inspect_firmware.sh).
  - Built Vanilla LineageOS 20.0 (`AndyCGYan/lineage-20-td`, `lineage_arm64_bvN-userdebug`) via [`scripts/remote_build_lineage20.sh`](../scripts/remote_build_lineage20.sh) in an Ubuntu 22.04 Docker container (`161,947 / 161,947` targets in `1h 41m 32s`).
- **Foundational Compatibility Fixes**:
  - Created [`overlay/mechen-h10/`](../overlay/mechen-h10/) static RRO (`ro.product.vendor.device=k62v1_64_bsp`) preserving `config_useDevInputEventForAudioJack`, `config_showNavigationBar`, `config_setColorTransformAccelerated`, `config_unplugTurnsOnScreen`, `qemu.hw.mainkeys=0`, `ro.audio.usb.period_us=16000`, and `persist.sys.fuse.passthrough.enable=true`.
  - Preserved stock `Generic.kl` scancodes `100`/`103`/`108` (`MEDIA_PLAY_PAUSE`/`MEDIA_PREVIOUS`/`MEDIA_NEXT`).
  - Enforced `BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE := ext4` (stock kernel disables EROFS/F2FS) and omitted `product_a`/`product_b` in [`scripts/package_images.sh`](../scripts/package_images.sh).
  - Removed conflicting `genfscon fuseblk` rule from `device/lineage/sepolicy/common/private/genfs_contexts` (caught by offline `secilc` merge check in [`scripts/verify_images.sh`](../scripts/verify_images.sh)).
  - Patched `system/core/init/selinux.cpp` (`PLOG(FATAL)` -> `PLOG(ERROR)`) so `security_setenforce()` `EINVAL` on the strictly-enforcing stock `4.19.191` kernel does not abort `init`.
  - Documented LK bootloader `fastboot` (`0e8d:201c`) workaround (stock `fastbootd` lacks USB enumeration) and `mtkclient` BROM backup/unbrick workflow.
- **Artifacts (`dist/SHA256SUMS`)**:
  - `lineage-20.0-mechen-h10-arm64-bvN.img` (`2,264,313,856` B / `2.2 GiB` ext4): `fa57e559e8518ee211d90c9b5a4fdddd344bf395346383648504b27227e6c027`
  - `super_lineage20.img` (`2,597,529,932` B / `2.5 GiB` sparse): `3e4c27c5d00966ee99204a6865c5376544c7a4e7c1405d52f45ab6a56a72ea0c`
