# GitHub Release Metadata
- **Tag**: `lineage-23.2-20261201`
- **Title**: `LineageOS 23.2 (Android 16 QPR2) for MECHEN H10 — v1.0 (2026-12-01)`

---

# LineageOS `23.2` (Android `16 QPR2`) for MECHEN H10 (`m404` / `k62v1_64_bsp`)

Source-built **Vanilla EXT4** LineageOS `23.2` (`23.2-20261201-VANILLA-EXT4-GSI`, `BP4A.251205.006`, Security Patch `2026-11-01`, release build `lineage23-build-v1`) with TrebleDroid (`MisterZtr/LineageOS_gsi` + `trebledroid-staging`) patches, bespoke MECHEN H10 DAP customizations, **Droid-ify `v0.7.8`**, and **MechenUpdater**, running over the stock Android 12 (`VNDK 31`) `vendor_a` and stock ARM64 Linux `4.19.191` `boot.img`.

> **Repository**: [`EmmaKnijn/mechen-h10-lineageos`](https://github.com/EmmaKnijn/mechen-h10-lineageos)  
> **Documentation**: [`docs/process.md`](https://github.com/EmmaKnijn/mechen-h10-lineageos/blob/main/docs/process.md) · [`docs/CHANGELOG.md`](https://github.com/EmmaKnijn/mechen-h10-lineageos/blob/main/docs/CHANGELOG.md)

---

## What's Changed
- Upgraded to LineageOS 23.2 (Android 16 QPR2 / SDK 36 / SDK_FULL 36.1, `BP4A.251205.006`, security patch `2026-11-01`) with `trebledroid-staging` legacy `4.19` kernel patches (`NetBpfLoad`, `bpfloader`, `StripXpermsCil`, `plat_sepolicy_genfs_202404.cil`, `sdcardfs`, `vndk`).
- **Bundled FOSS Store & On-Device Updater (`v1.0`)**:
  - **Droid-ify `v0.7.8`** (`com.looker.droidify`, installed at `/system/product/app/Droidify`) — prebuilt F-Droid client for installing open-source music players and utilities out of the box without Google Play Services.
  - **MechenUpdater** (`one.knijn.mechenupdater`, v1.0.0, installed at `/system/system_ext/priv-app/MechenUpdater` with `/system/system_ext/etc/permissions/privapp-permissions-mechen-updater.xml`) — dedicated Material You (`Theme.Material3.DynamicColors`) updater app supporting GitHub Releases discovery, strict SHA-256 verification against `SHA256SUMS`, zero-risk `.img.gz` DSU testing via `DynamicSystemInstallationService`, Virtual A/B `update_engine` OTAs (with a strict allowlist forbidding `preloader`, `lk`, `tee`, `nvram`, `nvdata`, etc.), and offline fastboot export.
- **Live-Verified Bluetooth Fix (`connac1x` / Android 16)**:
  - Updated `packages/modules/Bluetooth/system/gd/hci/controller_impl.cc` `CommandCompleteView` validation guard.
  - Patched `packages/modules/Bluetooth/system/gd/hci/hci_layer.cc` to drop the `is_vendor_specific &&` guard on `ErrorCode::UNKNOWN_HCI_COMMAND` (marking `is_vendor_specific` `[[maybe_unused]]` for `-Werror,-Wunused-variable`), allowing standard opcode `READ_DEFAULT_ERRONEOUS_DATA_REPORTING (0x0c5a)` on MediaTek MT6762/MT6765 to fall through to Android's synthetic `CommandComplete` handler instead of aborting.
  - Live-verified working on-device after flashing `23.2-20261201-VANILLA-EXT4-GSI` + Factory Data Reset.
- **Expanded Dedicated DAP Cleanup**:
  - Added Android 15/16's 5 granular `telephony.*` `<unavailable-feature>` entries (`calling`, `data`, `messaging`, `radio.access`, `subscription`) to `mechen_h10_wifi_only.xml`.
  - Appended a `k62v1_64_bsp` override in `device/phh/treble/rw-system.sh` so `MECHEN` / `MECHEN H10` identity survives boot-time vendor property copying.
  - Stripped non-DAP phone/PIM/camera packages (`Dialer`, `Contacts`, `Etar`, `Messaging`/`messaging`, and `Aperture` via `PRODUCT_NO_CAMERA := true`).
  - Carried forward `2,940 mAh` battery capacity fix (`BatteryService.java`), `0` vibrators (`VibratorManagerService.java`), `0` notification/battery LEDs (`config_deviceLightCapabilities=0`), `ext4` root/system, `Generic.kl` parity (`100`/`103`/`108`), and `init/selinux.cpp` `security_setenforce` fix.
- Built from branch `lineage-23` (`lineage_arm64_bvN4-bp4a-userdebug`, `lineage23-build-v1`), `WITH_ADB_INSECURE=true`.
- Verified with all 6 offline checks (`e2fsck`, `debugfs`, `super` size budget with **`1,814 MiB`** headroom, `avbtool`, `lpdump`, and Android 16 `secilc` policy merge against stock `VNDK 31` `vendor_a` with `0` errors), **47/47 offline edge-case QA checks** (`scripts/test_edgecases_offline.sh`), and live hardware testing.

---

## Hardware Status

| Feature | Status | Notes |
| :--- | :---: | :--- |
| Boot & Stability | ✅ | Boots cleanly on-device (`23.2-20261201`); **47/47** offline edge-case QA + 6/6 core checks pass *(note: dirty-flashing over `23.2-20261130` triggered RescueParty and required a Factory Data Reset)* |
| Display & Touchscreen | ✅ | `480×800 @ 210 dpi`, `mtk-tpd`, `leds-mt65xx` brightness (`0–255`) |
| Accelerometer | ✅ | MTK `ACCELEROMETER` active (`sensor.light` & `sensor.proximity` stripped; manual brightness works) |
| Speaker & 3.5mm Audio | ✅ | 32-bit PCM @ `48 kHz` (`audio@7.0`), `mt63xx-accdet` 3.5mm jack detection |
| Physical Buttons | ✅ | Power, Volume Up/Down |
| Wi-Fi (2.4 & 5 GHz) | ✅ | `wlan0` UP |
| Bluetooth | ✅ | **Live-verified working** on `23.2-20261201` with `hci_layer.cc` (`UNKNOWN_HCI_COMMAND`) + `controller_impl.cc` patches (`00:00:46:00:00:01` default MTK MAC) |
| microSD Card Storage | ✅ | Verified on LineageOS 21/22 (`sdcardfs` fallback included in 23.2) |
| USB-C OTG / External DAC | ✅ | Verified on LineageOS 21/22 (`ro.audio.usb.period_us=16000`) |
| Battery & Charging | ✅ | `eta696x` / `mt6357`, design capacity fixed to **`2,940 mAh`** (`2940000` µAh) |
| USB MTP / ADB | ✅ | `0e8d:201d` (MTP+ADB) / `0e8d:201c` (ADB / LK fastboot), `WITH_ADB_INSECURE=true` |
| Dedicated DAP Cleanup | ✅ | `MECHEN H10` identity, `0` vibrators, Phone/Contacts/Calendar/Camera/Flashlight/ALS/LED stripped; Droid-ify `v0.7.8` & MechenUpdater bundled |
| 3.5mm Inline Remote / Mic | 🧪 | Headset button controls & TRRS microphone yet to be tested |
| Deep Sleep & Standby Drain | 🧪 | Overnight suspend / wakelock behavior yet to be measured |
| Offline Charging Mode | 🧪 | Power-off battery charging UI (`healthd`) yet to be tested |

> Hardware not physically present on the MECHEN H10 (SIM/cellular modem, camera/flash, notification/battery LED, vibration motor, ambient light & proximity sensors) is intentionally disabled/stripped.

---

## Release Assets

> [!NOTE]
> Because GitHub Releases enforces a **2 GiB** per-file upload limit, `super_lineage23.img` and `lineage-23.2-mechen-h10-arm64-bvN4.img` are published as `.img.xz` archives (under `1 GiB` each), alongside `.img.gz` for zero-risk `MechenUpdater` DSU testing. Decompress `super_lineage23.img.xz` with `xz -d` before `fastboot` flashing.

| File | Size | Description |
| :--- | :--- | :--- |
| `super_lineage23.img.xz` | `1,004 MiB` (`1,052,612,828` B) | Compressed repacked sparse `super` image (decompresses to `super_lineage23.img`, `2.8 GiB` / `3,001,340,692` B sparse: stock `vendor_a` + LineageOS `23.2` `system_a`; `1,814 MiB` headroom) |
| `lineage-23.2-mechen-h10-arm64-bvN4.img.gz` | `1.2 GiB` (`1,242,176,461` B) | Gzip-compressed raw `ext4` system image for zero-risk **`MechenUpdater` DSU** testing |
| `lineage-23.2-mechen-h10-arm64-bvN4.img.xz` | `971 MiB` (`1,018,002,496` B) | XZ-compressed raw `ext4` system image (decompresses to `lineage-23.2-mechen-h10-arm64-bvN4.img`, `2.6 GiB` / `2,702,639,104` B) |
| `vbmeta_disabled.img` | `4.0 KiB` (`4,096` B) | AVB 2.0 `vbmeta` with `Flags: 3` (verification + dm-verity disabled) |
| `vbmeta_system_disabled.img` | `4.0 KiB` (`4,096` B) | AVB 2.0 `vbmeta_system` with `Flags: 3` |
| `SHA256SUMS` | `370` B | SHA-256 checksums for the decompressed `23.2-20261201` images and AVB files |

---

## Flashing Instructions

> [!CAUTION]
> **CRITICAL — DO NOT TOUCH BOOTLOADER OR CALIBRATION PARTITIONS**  
> **NEVER** flash, erase, or overwrite `preloader`, `lk`, `tee`, `nvram`, `nvdata`, `nvcfg`, `protect1`, `protect2`, `proinfo`, or `seccfg` (and **never** use *Format All* in SP Flash Tool). Overwriting these partitions can permanently brick the device or wipe unique board/RF calibration data.

> [!WARNING]
> **Upgrading from `23.2-20261130` to `23.2-20261201`**: Dirty-flashing `23.2-20261201` over `23.2-20261130` triggered Android RescueParty on-device and required a Factory Data Reset (`userdata` wipe). Back up your data and use the **Clean Flash** steps below (or perform a Factory Data Reset after flashing).

### Prerequisites
1. **Unlocked Bootloader** (`unlocked: yes` in LK bootloader `fastboot`).
2. **Pre-flash backup (strongly recommended before leaving stock)** via [`mtkclient`](https://github.com/bkerler/mtkclient):
   ```bash
   mtk.py r nvram,nvdata,nvcfg,protect1,protect2,proinfo,seccfg,para backup_unique/ \
     --preloader R04A_62_3_32_4inch_M404_M_20250711/preloader_k62v1_64_bsp.bin
   ```
3. **Important Quirks**:
   - Stock `fastbootd` does **not** enumerate over USB — select **Reboot to bootloader** on-screen (or run `adb reboot bootloader`) to enter **LK bootloader `fastboot`** (`0e8d:201c`).
   - Do **not** pass `--disable-verity --disable-verification` when flashing `vbmeta_disabled.img` (it already has `Flags: 3` baked in).
   - Verify checksums before flashing (after `xz -d`, `sha256sum -c SHA256SUMS` checks the decompressed images and `vbmeta*.img`).

### Clean Flash (Coming from Stock, Switching Major Versions, or Upgrading from `23.2-20261130`)
*Requires stock `userdata.img` from `R04A_62_3_32_4inch_M404_M_20250711/` for clean FBE initialization.*

```bash
xz -d super_lineage23.img.xz
sha256sum -c SHA256SUMS --ignore-missing
fastboot flash vbmeta_a vbmeta_disabled.img
fastboot flash vbmeta_system_a vbmeta_system_disabled.img
fastboot flash super super_lineage23.img
fastboot flash userdata R04A_62_3_32_4inch_M404_M_20250711/userdata.img
fastboot erase md_udc
fastboot erase metadata
fastboot reboot
```
> First boot with fresh `userdata` takes ~**2m 40s – 2m 55s** before Android/ADB finishes initializing.

### Dirty Update (Future `23.2` Builds on Compatible `userdata`)
*Preserves `/data` (apps and local files). Back up important data first — do not dirty-flash over `23.2-20261130`.*

```bash
xz -d super_lineage23.img.xz
fastboot flash vbmeta_a vbmeta_disabled.img
fastboot flash vbmeta_system_a vbmeta_system_disabled.img
fastboot flash super super_lineage23.img
fastboot reboot
```

### Zero-Risk DSU Testing (Optional via `MechenUpdater`)
Devices already running `23.2` can test newer `lineage-23.2-mechen-h10-arm64-bvN4.img.gz` builds directly inside **MechenUpdater** (uses Android's `DynamicSystemInstallationService` on `/data/gsi/dsu/` without modifying `super`, `vendor_a`, or `vbmeta`).

---

## Known Issues & Notes
- **Hardware absences**: The MECHEN H10 has only **Power** and **Volume +/-** physical buttons, no SIM/cellular modem, no camera/flash, no notification/battery LED, no vibration motor, and no working ambient light or proximity sensor (manual brightness slider works).
- **Bluetooth MAC (`00:00:46:00:00:01`)**: Default MediaTek `libbluetooth_mtk.so` address when factory `nvdata` `BT_Addr` is unprogrammed; pairing and audio streaming work normally.
- **Stock rollback**: See [`docs/process.md` §7.5](https://github.com/EmmaKnijn/mechen-h10-lineageos/blob/main/docs/process.md#step-75-rolling-back-to-official-stock-firmware) for restoring stock `vbmeta`, `vbmeta_system`, `super`, and `userdata`.

---

## Checksums (`SHA-256`)

```text
# GitHub Release compressed archives
8788ed4c871641834fa6baa09de168ba8ca474131e12bb296ffdc40c4055d59d  super_lineage23.img.xz
91a2d6ac99ac5d1ba76f6df7c442fdc52950776850a82da4a8c1661323938043  lineage-23.2-mechen-h10-arm64-bvN4.img.gz
5b887309e806f02147b36c4be6e1bc2043cfcc682f4664fd377f0daac54f0422  lineage-23.2-mechen-h10-arm64-bvN4.img.xz

# Decompressed images & AVB metadata (dist/SHA256SUMS)
daba9f9cab7b719e69b992b54d35a515a5253008db6288efdc51f7907950e696  lineage-23.2-mechen-h10-arm64-bvN4.img
f2f8e86ff804ec03806e03a73b9f0a56ce01256b76b5e7fc24d5b5a410db0c09  vbmeta_disabled.img
f2f8e86ff804ec03806e03a73b9f0a56ce01256b76b5e7fc24d5b5a410db0c09  vbmeta_system_disabled.img
8aa806376379a2c6d95e98bb1ddd21000249046809eb6eaefd0cb8fc21d39b8f  super_lineage23.img
```
