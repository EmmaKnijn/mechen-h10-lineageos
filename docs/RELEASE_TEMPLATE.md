# GitHub Release Template — `EmmaKnijn/mechen-h10-lineageos`

Use this template when publishing builds on [GitHub Releases](https://github.com/EmmaKnijn/mechen-h10-lineageos/releases).

## Release Tag & Title Convention
- **Tag**: `lineage-<VER>-<YYYYMMDD>` (for example: `lineage-23.2-20261201` or `lineage-22.2-20261130`)
- **Title**: `LineageOS <VER> (Android <ANDROID_REL>) for MECHEN H10 — <YYYY-MM-DD>`

---

<!-- Copy everything below this line into the GitHub Release description -->

# LineageOS `<VER>` (Android `<ANDROID_REL>`) for MECHEN H10 (`m404` / `k62v1_64_bsp`)

Source-built **Vanilla EXT4** LineageOS `<VER>` (`<BUILD_VERSION>`, `<BUILD_ID>`) with TrebleDroid patches and MECHEN H10 DAP customizations, running over the stock Android 12 (`VNDK 31`) `vendor_a` and stock ARM64 Linux `4.19.191` `boot.img`.

> **Repository**: [`EmmaKnijn/mechen-h10-lineageos`](https://github.com/EmmaKnijn/mechen-h10-lineageos)  
> **Documentation**: [`docs/process.md`](https://github.com/EmmaKnijn/mechen-h10-lineageos/blob/main/docs/process.md) · [`docs/CHANGELOG.md`](https://github.com/EmmaKnijn/mechen-h10-lineageos/blob/main/docs/CHANGELOG.md)

---

## What's Changed
- <!-- Summarize key changes in this release (e.g., upstream security patch level, kernel/BT/audio/overlay fixes, stripped packages) -->
- Built from branch `lineage-<MAJOR>` (`<TARGET_NAME>`), `WITH_ADB_INSECURE=true`.
- Verified with all 6 offline checks (`e2fsck`, `debugfs`, `super` size budget, `avbtool`, `lpdump`, and `secilc` policy merge against stock `VNDK 31` `vendor_a`).

---

## Hardware Status

| Feature | Status | Notes |
| :--- | :---: | :--- |
| Boot & Stability | ✅ / 🧪 | <!-- e.g. Boots cleanly, 0 crashes in logcat -b crash --> |
| Display & Touchscreen | ✅ | `480×800 @ 210 dpi`, `mtk-tpd`, `leds-mt65xx` brightness (`0–255`) |
| Accelerometer | ✅ | MTK `ACCELEROMETER` active |
| Speaker & 3.5mm Audio | ✅ | 32-bit PCM @ `48 kHz` (`audio@7.0`), `mt63xx-accdet` jack detection |
| Physical Buttons | ✅ | Power, Volume Up/Down |
| Wi-Fi (2.4 & 5 GHz) | ✅ | `wlan0` UP |
| Bluetooth & LDAC | ✅ / 🧪 | <!-- Verified on lineage-21/22; note current status for this release --> |
| microSD Card Storage | ✅ | Verified working (`sdcardfs`) |
| USB-C OTG / External DAC | ✅ | Verified working (`ro.audio.usb.period_us=16000`) |
| Battery & Charging | ✅ | `eta696x` / `mt6357`, design capacity fixed to **`2,940 mAh`** (`2940000` µAh) |
| USB MTP / ADB | ✅ | `0e8d:201d` (MTP+ADB) / `0e8d:201c` (ADB / LK fastboot) |
| Dedicated DAP Cleanup | ✅ | `MECHEN H10` identity, `0` vibrators, Phone/Contacts/Calendar/Camera/Flashlight/ALS/LED stripped |

> Hardware not physically present on the MECHEN H10 (SIM/cellular modem, camera/flash, notification/battery LED, vibration motor, ambient light & proximity sensors) is intentionally disabled/stripped.

---

## Release Assets

| File | Description |
| :--- | :--- |
| `super_lineage<MAJOR>.img` | Repacked sparse `super` image (stock `vendor_a` + LineageOS `<VER>` `system_a`; `product` omitted) |
| `lineage-<VER>-mechen-h10-arm64-<VARIANT>.img.xz` | Compressed raw `ext4` system image (optional; included inside `super_lineage<MAJOR>.img`) |
| `vbmeta_disabled.img` | AVB 2.0 `vbmeta` with `Flags: 3` (verification + dm-verity disabled) |
| `vbmeta_system_disabled.img` | AVB 2.0 `vbmeta_system` with `Flags: 3` |
| `SHA256SUMS` | SHA-256 checksums for all release files |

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
   - Verify checksums before flashing: `sha256sum -c SHA256SUMS`.

### Clean Flash (Coming from Stock or Switching LineageOS Major Versions)
*Requires stock `userdata.img` from `R04A_62_3_32_4inch_M404_M_20250711/` for clean FBE initialization.*

```bash
fastboot flash vbmeta_a vbmeta_disabled.img
fastboot flash vbmeta_system_a vbmeta_system_disabled.img
fastboot flash super super_lineage<MAJOR>.img
fastboot flash userdata R04A_62_3_32_4inch_M404_M_20250711/userdata.img
fastboot erase md_udc
fastboot erase metadata
fastboot reboot
```
> First boot with fresh `userdata` takes ~**2m 40s – 2m 55s** before Android/ADB finishes initializing.

### Dirty Update (Upgrading Within the Same LineageOS Major Version)
*Preserves `/data` (apps and local files). Back up important data first.*

```bash
fastboot flash vbmeta_a vbmeta_disabled.img
fastboot flash vbmeta_system_a vbmeta_system_disabled.img
fastboot flash super super_lineage<MAJOR>.img
fastboot reboot
```

---

## Known Issues & Notes
- **Hardware absences**: The MECHEN H10 has only **Power** and **Volume +/-** physical buttons, no SIM/cellular modem, no camera/flash, no notification/battery LED, no vibration motor, and no working ambient light or proximity sensor (manual brightness slider works).
- **Bluetooth MAC (`00:00:46:00:00:01`)**: Default MediaTek `libbluetooth_mtk.so` address when factory `nvdata` `BT_Addr` is unprogrammed; pairing and audio streaming still work normally.
- **Stock rollback**: See [`docs/process.md` §7.5](https://github.com/EmmaKnijn/mechen-h10-lineageos/blob/main/docs/process.md#step-75-rolling-back-to-official-stock-firmware) for restoring stock `vbmeta`, `vbmeta_system`, `super`, and `userdata`.

---

## Checksums (`SHA256SUMS`)

```text
<PASTE dist/SHA256SUMS CONTENTS HERE>
```
