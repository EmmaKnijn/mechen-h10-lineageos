# GitHub Release Metadata
- **Tag**: `lineage-21.0-20261130`
- **Title**: `LineageOS 21.0 (Android 14) for MECHEN H10 — 2026-11-30`

---

# LineageOS `21.0` (Android `14`) for MECHEN H10 (`m404` / `k62v1_64_bsp`)

Source-built **Vanilla EXT4** LineageOS `21.0` (`21.0-20261130-UNOFFICIAL-arm64_bvN`, `AP2A.240905.003`, Security Patch `2026-11-01`) with TrebleDroid patches and MECHEN H10 customizations, running over the stock Android 12 (`VNDK 31`) `vendor_a` and stock ARM64 Linux `4.19.191` `boot.img`.

> **Repository**: [`EmmaKnijn/mechen-h10-lineageos`](https://github.com/EmmaKnijn/mechen-h10-lineageos)  
> **Documentation**: [`docs/process.md`](https://github.com/EmmaKnijn/mechen-h10-lineageos/blob/main/docs/process.md) · [`docs/CHANGELOG.md`](https://github.com/EmmaKnijn/mechen-h10-lineageos/blob/main/docs/CHANGELOG.md)

---

## What's Changed
- Upgraded to LineageOS 21.0 (Android 14 / SDK 34, `AP2A.240905.003`, security patch `2026-11-01`) over stock Android 12 (`VNDK 31`) `vendor_a` and Linux `4.19.191`.
- **Android 14 Bluetooth `connac1x` Fix**: Patched `packages/modules/Bluetooth/system/gd/hci/controller.cc:454` (`if (!view.IsValid()) { LOG_ERROR(...); return; }` in `read_default_erroneous_data_reporting_handler()`), fixing the `assertion 'was_validated_' failed` crash on MediaTek `connac1x` and enabling crash-free Bluetooth & LDAC audio.
- Removed deprecated `config_wifi_tcp_buffers` from `overlay/mechen-h10/res/values/config.xml` (`0` `idmap` warnings) and set `ro.dalvik.vm.enable_uffd_gc=false` (stock `4.19.191` kernel disables `CONFIG_USERFAULTFD`).
- Carried forward all baseline MECHEN H10 compatibility fixes (`ext4` system image, `Generic.kl` `100`/`103`/`108` parity, `genfscon fuseblk` SELinux fix, `system/core/init/selinux.cpp` `PLOG(ERROR)`, and omitted `product_a`/`product_b` in `super_lineage21.img`).
- Built from branch `lineage-21` (`AndyCGYan/lineage-21-td`, target `lineage_arm64_bvN-ap2a-userdebug`), `WITH_ADB_INSECURE=true`.
- Verified with all 6 offline checks (`e2fsck`, `debugfs`, `super` size budget with `2,047 MiB` headroom, `avbtool`, `lpdump`, and Android 14 `secilc` policy merge against stock `VNDK 31` `vendor_a` with `0` errors) and live hardware testing.

---

## Hardware Status

| Feature | Status | Notes |
| :--- | :---: | :--- |
| Boot & Stability | ✅ | Boots cleanly (`sys.boot_completed=1`, `0` crashes in `logcat -b crash`; ~`2m 51s` first boot on fresh `userdata`) |
| Display & Touchscreen | ✅ | `480×800 @ 210 dpi`, `mtk-tpd`, `leds-mt65xx` brightness (`0–255`), `0` `idmap` warnings |
| Accelerometer | ✅ | MTK `ACCELEROMETER` active (stock HAL registers `LIGHT`/`PROXIMITY` stubs; manual brightness works) |
| Speaker & 3.5mm Audio | ✅ | 32-bit PCM @ `48 kHz` (`audio@7.0`), `mt63xx-accdet` 3.5mm jack detection |
| Physical Buttons | ✅ | Power, Volume Up/Down (`mtk-kpd` / `mtk-pmic-keys`) |
| Wi-Fi (2.4 & 5 GHz) | ✅ | `wlan0` UP, live 2.4 GHz & 5 GHz AP scan verified |
| Bluetooth & LDAC | ✅ | `state: ON`, toggle tested, `Bluetooth crashed 0 times`, A2DP & LDAC verified (`00:00:46:00:00:01` default MTK MAC) |
| microSD Card Storage | ✅ | Live-verified working |
| USB-C OTG / External DAC | ✅ | Live-verified working (`ro.audio.usb.period_us=16000`) |
| Battery & Charging | ✅ | `eta696x` / `mt6357` charging & telemetry working *(stock kernel `charge_full_design` reports `294,000` µAh; `2,940 mAh` override added in LineageOS 22.2)* |
| USB MTP / ADB | ✅ | `0e8d:201d` (MTP+ADB) / `0e8d:201c` (ADB / LK fastboot), `WITH_ADB_INSECURE=true` |
| Dedicated DAP Cleanup | 🧪 | Basic `treble-overlay-mechen-h10` active; full DAP stripping (Camera/Dialer/Telephony/Vibrator/LED/Battery capacity) added in LineageOS 22.2+ |

> Hardware not physically present on the MECHEN H10: SIM/cellular modem, camera/flash, notification/battery LED, vibration motor, and working ambient light or proximity sensor (physical buttons are Power and Volume +/- only).

---

## Release Assets

> [!NOTE]
> Because GitHub Releases enforces a **2 GiB** per-file upload limit, `super_lineage21.img` and `lineage-21.0-mechen-h10-arm64-bvN.img` are published as `.img.xz` archives (all under `1 GiB`). Decompress `super_lineage21.img.xz` with `xz -d` before flashing.

| File | Size | Description |
| :--- | :--- | :--- |
| `super_lineage21.img.xz` | `903 MiB` (`946,400,216` B) | Compressed repacked sparse `super` image (decompresses to `super_lineage21.img`, `2.6 GiB` / `2,791,504,316` B: stock `vendor_a` + LineageOS `21.0` `system_a`; `product` omitted) |
| `lineage-21.0-mechen-h10-arm64-bvN.img.xz` | `866 MiB` (`907,254,500` B) | Compressed raw `ext4` system image (decompresses to `2.3 GiB` / `2,458,247,168` B; already included inside `super_lineage21.img`) |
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
xz -d super_lineage21.img.xz
fastboot flash vbmeta_a vbmeta_disabled.img
fastboot flash vbmeta_system_a vbmeta_system_disabled.img
fastboot flash super super_lineage21.img
fastboot flash userdata R04A_62_3_32_4inch_M404_M_20250711/userdata.img
fastboot erase md_udc
fastboot erase metadata
fastboot reboot
```
> First boot with fresh `userdata` takes ~**2m 51s** (`171s`) before USB ADB finishes initializing.

### Dirty Update (Upgrading Within `lineage-21.0`)
*Preserves `/data` (apps and local files). Back up important data first.*

```bash
xz -d super_lineage21.img.xz
fastboot flash vbmeta_a vbmeta_disabled.img
fastboot flash vbmeta_system_a vbmeta_system_disabled.img
fastboot flash super super_lineage21.img
fastboot reboot
```

---

## Known Issues & Notes
- **Hardware absences**: The MECHEN H10 has only **Power** and **Volume +/-** physical buttons, no SIM/cellular modem, no camera/flash, no notification/battery LED, no vibration motor, and no working ambient light or proximity sensor (manual brightness slider works).
- **Smartphone leftovers in `21.0`**: Full DAP stripping (hiding SIM/Camera/Flashlight/Vibrator/LED UI and fixing the `294,000` µAh battery design capacity typo) was added starting in `lineage-22.2`.
- **Bluetooth MAC (`00:00:46:00:00:01`)**: Default MediaTek `libbluetooth_mtk.so` address when factory `nvdata` `BT_Addr` is unprogrammed; pairing and LDAC audio streaming work normally.
- **Stock rollback**: See [`docs/process.md` §7.5](https://github.com/EmmaKnijn/mechen-h10-lineageos/blob/main/docs/process.md#step-75-rolling-back-to-official-stock-firmware) for restoring stock `vbmeta`, `vbmeta_system`, `super`, and `userdata`.

---

## Checksums (`SHA-256`)

```text
# Compressed GitHub Release assets (< 1 GiB each)
3fe255beaf680e44de43662bc0a34b469cb264912bc1d0235ba267a4d008f640  super_lineage21.img.xz
b74902f81fb6633a6fdd9faac04265ddada9e321d282bcabe29508ef3455e288  lineage-21.0-mechen-h10-arm64-bvN.img.xz

# Decompressed images & AVB metadata
04cc33d9a3533bb2c6bdfd720ab13a5983dea46d6a432c89e8fa4da20ccea282  super_lineage21.img
68e4757f5da7da3b45f7d1d28e9f3314968e414b9d5d1f95e7cb7cb7d5b26b1f  lineage-21.0-mechen-h10-arm64-bvN.img
f2f8e86ff804ec03806e03a73b9f0a56ce01256b76b5e7fc24d5b5a410db0c09  vbmeta_disabled.img
f2f8e86ff804ec03806e03a73b9f0a56ce01256b76b5e7fc24d5b5a410db0c09  vbmeta_system_disabled.img
```
