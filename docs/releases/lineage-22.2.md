# GitHub Release Metadata
- **Tag**: `lineage-22.2-20261130`
- **Title**: `LineageOS 22.2 (Android 15 QPR2) for MECHEN H10 — 2026-11-30`

---

# LineageOS `22.2` (Android `15 QPR2`) for MECHEN H10 (`m404` / `k62v1_64_bsp`)

Source-built **Vanilla EXT4** LineageOS `22.2` (`22.2-20261130-VANILLA-EXT4-GSI`, `BP1A.250505.005`, Security Patch `2026-11-01`) with TrebleDroid (`MisterZtr/LineageOS_gsi`) patches and bespoke MECHEN H10 DAP customizations, running over the stock Android 12 (`VNDK 31`) `vendor_a` and stock ARM64 Linux `4.19.191` `boot.img`.

> **Repository**: [`EmmaKnijn/mechen-h10-lineageos`](https://github.com/EmmaKnijn/mechen-h10-lineageos)  
> **Documentation**: [`docs/process.md`](https://github.com/EmmaKnijn/mechen-h10-lineageos/blob/main/docs/process.md) · [`docs/CHANGELOG.md`](https://github.com/EmmaKnijn/mechen-h10-lineageos/blob/main/docs/CHANGELOG.md)

---

## What's Changed
- Transitioned upstream base to `MisterZtr/LineageOS_gsi` (`lineage-22.2`, Android 15 QPR2 / SDK 35, `BP1A.250505.005`, security patch `2026-11-01`) using the native Vanilla + EXT4 target `lineage_arm64_bvN4-bp1a-userdebug`.
- **Proactive Bluetooth `connac1x` Fix**: Patched `packages/modules/Bluetooth/system/gd/hci/controller.cc:513` (`log::error("invalid command complete view")`), delivering zero-crash Bluetooth & LDAC audio on first boot.
- **MECHEN H10 Identity & Dedicated DAP Cleanup**:
  - Set `PRODUCT_BRAND := MECHEN`, `PRODUCT_MANUFACTURER := MECHEN`, `PRODUCT_MODEL := MECHEN H10`, `PRODUCT_SYSTEM_NAME := m404`, and `overlay/mechen-h10/system.prop` (`ro.product.marketname=MECHEN H10`, `bluetooth.device.default_name=MECHEN H10`).
  - Added `/system/product/etc/permissions/mechen_h10_wifi_only.xml` (`<unavailable-feature>`) + RRO overrides + `PRODUCT_NO_CAMERA := true` to strip phantom telephony (`telephony`, `telephony.gsm`, `telephony.ims`), ambient light/proximity sensors, and all 9 camera/flash features (`Aperture` and Flashlight QS tile removed).
  - Disabled non-existent notification/battery LEDs (`config_deviceLightCapabilities=0`, `config_intrusiveNotificationLed=false`).
  - Patched `VibratorManagerService.java` (`ro.hardware.vibrator.disabled=true` → `0` vibrators, zero HAL stall) and `BatteryService.java` (`ro.battery.design_capacity_uah=2940000` → **`2,940 mAh`**, fixing the stock MT6357 kernel's `294000` µAh `10×` typo).
- Built from branch `lineage-22` (`lineage_arm64_bvN4-bp1a-userdebug`), `WITH_ADB_INSECURE=true`.
- Verified with all 6 offline checks (`e2fsck`, `debugfs`, `super` size budget with `1,889 MiB` headroom, `avbtool`, `lpdump`, and Android 15 `secilc` policy merge against stock `VNDK 31` `vendor_a` with `0` errors) and full live hardware verification (`2m 40s` first boot, `0` crashes).

---

## Hardware Status

| Feature | Status | Notes |
| :--- | :---: | :--- |
| Boot & Stability | ✅ | Boots cleanly (`sys.boot_completed=1`, `0` crashes in `logcat -b crash`; ~`2m 40s` first boot on fresh `userdata`) |
| Display & Touchscreen | ✅ | `480×800 @ 210 dpi`, `mtk-tpd`, `leds-mt65xx` brightness (`0–255`), `0` `idmap` warnings |
| Accelerometer | ✅ | MTK `ACCELEROMETER` active (`sensor.light` & `sensor.proximity` stripped; manual brightness works) |
| Speaker & 3.5mm Audio | ✅ | 32-bit PCM @ `48 kHz` (`audio@7.0`), `mt63xx-accdet` 3.5mm jack detection |
| Physical Buttons | ✅ | Power, Volume Up/Down |
| Wi-Fi (2.4 & 5 GHz) | ✅ | `wlan0` UP, live `5220`/`5640 MHz` AP scan verified |
| Bluetooth & LDAC | ✅ | `enabled: true`, `state: ON`, `name: MECHEN H10`, `Bluetooth crashed 0 times`, LDAC audio verified (`00:00:46:00:00:01` default MTK MAC) |
| microSD Card Storage | ✅ | Verified working |
| USB-C OTG / External DAC | ✅ | Verified working (`ro.audio.usb.period_us=16000`) |
| Battery & Charging | ✅ | `eta696x` / `mt6357`, `dumpsys battery` reports **`Design capacity: 2940000`** (`2,940 mAh`) |
| USB MTP / ADB | ✅ | `0e8d:201d` (MTP+ADB) / `0e8d:201c` (ADB / LK fastboot), `WITH_ADB_INSECURE=true` |
| Dedicated DAP Cleanup | ✅ | `MECHEN H10` identity, `0` vibrators, Camera/Flashlight/Telephony/ALS/LED stripped |

> Hardware not physically present on the MECHEN H10 (SIM/cellular modem, camera/flash, notification/battery LED, vibration motor, ambient light & proximity sensors) is intentionally disabled/stripped.

---

## Release Assets

> [!NOTE]
> Because GitHub Releases enforces a **2 GiB** per-file upload limit, `super_lineage22.img` and `lineage-22.2-mechen-h10-arm64-bvN4.img` are published as `.img.xz` archives (all under `1 GiB`). Decompress `super_lineage22.img.xz` with `xz -d` before flashing.

| File | Size | Description |
| :--- | :--- | :--- |
| `super_lineage22.img.xz` | `980 MiB` (`1,026,929,360` B) | Compressed repacked sparse `super` image (decompresses to `super_lineage22.img`, `2.8 GiB` / `2,955,610,472` B: stock `vendor_a` + LineageOS `22.2` `system_a`; `product` omitted) |
| `lineage-22.2-mechen-h10-arm64-bvN4.img.xz` | `945 MiB` (`990,774,240` B) | Compressed raw `ext4` system image (decompresses to `2.5 GiB` / `2,624,835,584` B; already included inside `super_lineage22.img`) |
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
xz -d super_lineage22.img.xz
fastboot flash vbmeta_a vbmeta_disabled.img
fastboot flash vbmeta_system_a vbmeta_system_disabled.img
fastboot flash super super_lineage22.img
fastboot flash userdata R04A_62_3_32_4inch_M404_M_20250711/userdata.img
fastboot erase md_udc
fastboot erase metadata
fastboot reboot
```
> First boot with fresh `userdata` takes ~**2m 40s** before Android/ADB finishes initializing.

### Dirty Update (Upgrading Within `lineage-22.2`)
*Preserves `/data` (apps and local files). Back up important data first.*

```bash
xz -d super_lineage22.img.xz
fastboot flash vbmeta_a vbmeta_disabled.img
fastboot flash vbmeta_system_a vbmeta_system_disabled.img
fastboot flash super super_lineage22.img
fastboot reboot
```

---

## Known Issues & Notes
- **Hardware absences**: The MECHEN H10 has only **Power** and **Volume +/-** physical buttons, no SIM/cellular modem, no camera/flash, no notification/battery LED, no vibration motor, and no working ambient light or proximity sensor (manual brightness slider works).
- **Bluetooth MAC (`00:00:46:00:00:01`)**: Default MediaTek `libbluetooth_mtk.so` address when factory `nvdata` `BT_Addr` is unprogrammed; pairing and LDAC audio streaming work normally.
- **`ro.product.system.model` at boot**: TrebleDroid's `rw-system.sh` copies `ro.product.vendor.model=k62v1_64_bsp` over `ro.product.system.model` at runtime in `lineage-22.2` (`ro.product.marketname=MECHEN H10` and `bluetooth.device.default_name=MECHEN H10` remain intact; `rw-system.sh` override was added in `lineage-23.2`).
- **Stock rollback**: See [`docs/process.md` §7.5](https://github.com/EmmaKnijn/mechen-h10-lineageos/blob/main/docs/process.md#step-75-rolling-back-to-official-stock-firmware) for restoring stock `vbmeta`, `vbmeta_system`, `super`, and `userdata`.

---

## Checksums (`SHA-256`)

```text
# Compressed GitHub Release assets (< 1 GiB each)
55c05472c078884e0d9723d202cdcd4462124f1006ca7bc8417b102677d36b8c  super_lineage22.img.xz
2379fe19297b4e632f87acca13e1511862e70cb85a0ee27321c58ca712e2e326  lineage-22.2-mechen-h10-arm64-bvN4.img.xz

# Decompressed images & AVB metadata
5b964365abccd3bc18f3eba49860abf954ef753ed590a3d5693dc30850b28444  super_lineage22.img
368e2c8a32547e749957667aeee01721b817636ff2f85f8392b1acf33a5611a4  lineage-22.2-mechen-h10-arm64-bvN4.img
f2f8e86ff804ec03806e03a73b9f0a56ce01256b76b5e7fc24d5b5a410db0c09  vbmeta_disabled.img
f2f8e86ff804ec03806e03a73b9f0a56ce01256b76b5e7fc24d5b5a410db0c09  vbmeta_system_disabled.img
```
