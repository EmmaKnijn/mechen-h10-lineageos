# GitHub Release Metadata
- **Tag**: `lineage-20.0-20261129`
- **Title**: `LineageOS 20.0 (Android 13) for MECHEN H10 — 2026-11-29`

---

# LineageOS `20.0` (Android `13`) for MECHEN H10 (`m404` / `k62v1_64_bsp`)

Source-built **Vanilla EXT4** LineageOS `20.0` (`20.0-20261129-UNOFFICIAL-arm64_bvN`, `TQ3A.230901.001`, Security Patch `2026-02-01`) with TrebleDroid patches and MECHEN H10 customizations, running over the stock Android 12 (`VNDK 31`) `vendor_a` and stock ARM64 Linux `4.19.191` `boot.img`.

> **Repository**: [`EmmaKnijn/mechen-h10-lineageos`](https://github.com/EmmaKnijn/mechen-h10-lineageos)  
> **Documentation**: [`docs/process.md`](https://github.com/EmmaKnijn/mechen-h10-lineageos/blob/main/docs/process.md) · [`docs/CHANGELOG.md`](https://github.com/EmmaKnijn/mechen-h10-lineageos/blob/main/docs/CHANGELOG.md)

---

## What's Changed
- Initial LineageOS 20.0 (Android 13 / SDK 33) bring-up for the MECHEN H10 (`MT6762` / `MT6765`, `k62v1_64_bsp`), pairing native `VNDK 31` (`com.android.vndk.v31.apex`) with stock Android 12 `vendor_a` and Linux `4.19.191` `boot.img`.
- Added MECHEN H10 static RRO (`treble-overlay-mechen-h10`, gated on `ro.product.vendor.device=k62v1_64_bsp`) restoring `config_useDevInputEventForAudioJack`, `config_showNavigationBar`, `config_setColorTransformAccelerated`, `config_unplugTurnsOnScreen`, and `config_wifi_tcp_buffers`, alongside `qemu.hw.mainkeys=0`, `ro.audio.usb.period_us=16000`, and `persist.sys.fuse.passthrough.enable=true`.
- Preserved stock `Generic.kl` scancodes `100` / `103` / `108` (`MEDIA_PLAY_PAUSE` / `MEDIA_PREVIOUS` / `MEDIA_NEXT`) carryover from sibling `m404` models (the MECHEN H10 itself has physical Power and Volume +/- buttons only).
- Enforced `BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE := ext4` (stock `4.19.191` kernel disables EROFS/F2FS) and omitted `product_a` / `product_b` in repacked `super_lineage20.img` so `/product -> /system/product` mounts cleanly.
- Fixed stock SELinux vendor policy conflict (`genfscon fuseblk` removed from `device/lineage/sepolicy/common/private/genfs_contexts`) and patched `system/core/init/selinux.cpp` (`PLOG(FATAL)` → `PLOG(ERROR)`) so `security_setenforce()` `EINVAL` on the stock kernel (`# CONFIG_SECURITY_SELINUX_DEVELOP is not set`) does not abort `init`.
- Built from branch `lineage-20` (`AndyCGYan/lineage-20-td`, target `lineage_arm64_bvN-userdebug`), `WITH_ADB_INSECURE=true`.
- Verified with all 6 offline checks (`e2fsck`, `debugfs`, `super` size budget with `2,232 MiB` headroom, `avbtool`, `lpdump`, and `secilc` policy merge against stock `VNDK 31` `vendor_a` with `0` errors) and live hardware testing.

---

## Hardware Status

| Feature | Status | Notes |
| :--- | :---: | :--- |
| Boot & Stability | ✅ | Boots cleanly (`sys.boot_completed=1`, `0` crashes in `logcat -b crash`) |
| Display & Touchscreen | ✅ | `480×800 @ 210 dpi`, `mtk-tpd`, `leds-mt65xx` brightness (`0–255`), software nav bar |
| Accelerometer | ✅ | MTK `ACCELEROMETER` active (stock HAL exposes `LIGHT`/`PROXIMITY` stubs; manual brightness works) |
| Speaker & 3.5mm Audio | ✅ | 32-bit PCM @ `48 kHz` (`audio@7.0`), `mt63xx-accdet` 3.5mm jack detection |
| Physical Buttons | ✅ | Power, Volume Up/Down (`mtk-kpd` / `mtk-pmic-keys`) |
| Wi-Fi (2.4 & 5 GHz) | ✅ | `wlan0` UP, connects cleanly |
| Bluetooth | ✅ | `state: ON`, `0` crashes, pairing & audio working (`00:00:46:00:00:01` default MTK MAC) |
| microSD Card Storage | ✅ | Verified working |
| USB-C OTG / External DAC | 🧪 | `ro.audio.usb.period_us=16000` configured (external USB-C DAC verified live on LineageOS 21/22) |
| Battery & Charging | ✅ | `eta696x` / `mt6357` charging & telemetry working *(stock kernel `charge_full_design` reports `294,000` µAh; `2,940 mAh` override added in LineageOS 22.2)* |
| USB MTP / ADB | ✅ | `0e8d:201d` (MTP+ADB) / `0e8d:201c` (ADB / LK fastboot), `WITH_ADB_INSECURE=true` |
| Dedicated DAP Cleanup | 🧪 | Basic `treble-overlay-mechen-h10` active; full DAP stripping (Camera/Dialer/Telephony/Vibrator/LED/Battery capacity) added in LineageOS 22.2+ |

> Hardware not physically present on the MECHEN H10: SIM/cellular modem, camera/flash, notification/battery LED, vibration motor, and working ambient light or proximity sensor (physical buttons are Power and Volume +/- only).

---

## Release Assets

> [!NOTE]
> Because GitHub Releases enforces a **2 GiB** per-file upload limit, `super_lineage20.img` and `lineage-20.0-mechen-h10-arm64-bvN.img` are published as `.img.xz` archives (all under `1 GiB`). Decompress `super_lineage20.img.xz` with `xz -d` before flashing.

| File | Size | Description |
| :--- | :--- | :--- |
| `super_lineage20.img.xz` | `816 MiB` (`855,493,564` B) | Compressed repacked sparse `super` image (decompresses to `super_lineage20.img`, `2.5 GiB` / `2,597,529,932` B: stock `vendor_a` + LineageOS `20.0` `system_a`; `product` omitted) |
| `lineage-20.0-mechen-h10-arm64-bvN.img.xz` | `772 MiB` (`809,068,076` B) | Compressed raw `ext4` system image (decompresses to `2.2 GiB` / `2,264,313,856` B; already included inside `super_lineage20.img`) |
| `vbmeta_disabled.img` | `4.0 KiB` (`4,096` B) | AVB 2.0 `vbmeta` with `Flags: 3` (verification + dm-verity disabled) |
| `vbmeta_system_disabled.img` | `4.0 KiB` (`4,096` B) | AVB 2.0 `vbmeta_system` with `Flags: 3` |
| `SHA256SUMS` | `370` B | SHA-256 checksums for the release images |

---

## Flashing Instructions

> [!CAUTION]
> **CRITICAL — DO NOT TOUCH BOOTLOADER OR CALIBRATION PARTITIONS**  
> **NEVER** flash, erase, or overwrite `preloader`, `lk`, `tee`, `nvram`, `nvdata`, `nvcfg`, `protect1`, `protect2`, `proinfo`, or `seccfg` (and **never** use *Format All* in SP Flash Tool). Overwriting these partitions can permanently brick the device or wipe unique board/RF calibration data.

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
   - Verify SHA-256 checksums before flashing.

### Clean Flash (Coming from Stock or Switching LineageOS Major Versions)
*Requires stock `userdata.img` from `R04A_62_3_32_4inch_M404_M_20250711/` for clean FBE initialization.*

```bash
xz -d super_lineage20.img.xz
fastboot flash vbmeta_a vbmeta_disabled.img
fastboot flash vbmeta_system_a vbmeta_system_disabled.img
fastboot flash super super_lineage20.img
fastboot flash userdata R04A_62_3_32_4inch_M404_M_20250711/userdata.img
fastboot erase md_udc
fastboot erase metadata
fastboot reboot
```

### Dirty Update (Upgrading Within `lineage-20.0`)
*Preserves `/data` (apps and local files). Back up important data first.*

```bash
xz -d super_lineage20.img.xz
fastboot flash vbmeta_a vbmeta_disabled.img
fastboot flash vbmeta_system_a vbmeta_system_disabled.img
fastboot flash super super_lineage20.img
fastboot reboot
```

---

## Known Issues & Notes
- **Hardware absences**: The MECHEN H10 has only **Power** and **Volume +/-** physical buttons, no SIM/cellular modem, no camera/flash, no notification/battery LED, no vibration motor, and no working ambient light or proximity sensor (manual brightness slider works).
- **Smartphone leftovers in `20.0`**: Unlike `lineage-22.2` and `lineage-23.2`, this initial `20.0` build retains generic AOSP phone/camera/PIM apps and reports `294,000` µAh design capacity due to the stock MT6357 kernel typo.
- **Bluetooth MAC (`00:00:46:00:00:01`)**: Default MediaTek `libbluetooth_mtk.so` address when factory `nvdata` `BT_Addr` is unprogrammed; pairing and audio streaming still work normally.
- **Stock rollback**: See [`docs/process.md` §7.5](https://github.com/EmmaKnijn/mechen-h10-lineageos/blob/main/docs/process.md#step-75-rolling-back-to-official-stock-firmware) for restoring stock `vbmeta`, `vbmeta_system`, `super`, and `userdata`.

---

## Checksums (`SHA-256`)

```text
# Compressed GitHub Release assets (< 1 GiB each)
470c8bffb1929d9cf7e861da9147b52eaf39efd3ca2a1732f2d977332f436d04  super_lineage20.img.xz
783b3d6edb6f736f643f00a43f1f135e5025b2afacc1a538c1a656ddf5f4cacb  lineage-20.0-mechen-h10-arm64-bvN.img.xz

# Decompressed images & AVB metadata
3e4c27c5d00966ee99204a6865c5376544c7a4e7c1405d52f45ab6a56a72ea0c  super_lineage20.img
fa57e559e8518ee211d90c9b5a4fdddd344bf395346383648504b27227e6c027  lineage-20.0-mechen-h10-arm64-bvN.img
f2f8e86ff804ec03806e03a73b9f0a56ce01256b76b5e7fc24d5b5a410db0c09  vbmeta_disabled.img
f2f8e86ff804ec03806e03a73b9f0a56ce01256b76b5e7fc24d5b5a410db0c09  vbmeta_system_disabled.img
```
