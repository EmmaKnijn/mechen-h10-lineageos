# LineageOS for MECHEN H10 (`m404`)

Source-built **LineageOS 23.2 (Android 16 QPR2, Vanilla EXT4)** with **TrebleDroid (`MisterZtr/LineageOS_gsi`)** patches and bespoke DAP customizations for the **MECHEN H10** 4-inch digital audio player (`MT6762` / `MT6765`, `k62v1_64_bsp`, 3 GB RAM / 32 GB eMMC).

> - **Branches**: `lineage-20` (Android 13), `lineage-21` (Android 14), `lineage-22` (Android 15 QPR2 — fully verified including Bluetooth/LDAC), and `lineage-23` (Android 16 QPR2 — WIP: boots cleanly, Bluetooth currently broken).
> - Full reproducible build log, firmware reverse-engineering notes, discovered quirks, and flashing/unbrick instructions live in [`process.md`](process.md).

---

## Hardware Status (`lineage-23.2` — WIP)

Running **LineageOS 23.2 (Android 16 QPR2, `23.2-20261130-VANILLA-EXT4-GSI`, `BP4A.251205.006`)** over stock Android 12 (`VNDK 31`) `vendor_a` + stock ARM64 Linux `4.19.191` `boot.img`:

| Feature | Status | Notes |
| :--- | :---: | :--- |
| Boot & Stability | ✅ | Boots on-device; 6/6 offline checks pass (including Android 16 `secilc` merge) |
| Display & Touchscreen | ✅ | `480×800 @ 210 dpi`, `mtk-tpd`, `leds-mt65xx` brightness (`0–255`) |
| Accelerometer | ✅ | MTK `ACCELEROMETER` active |
| Speaker & 3.5mm Audio | ✅ | 32-bit PCM @ `48 kHz` (`audio@7.0`), `mt63xx-accdet` jack detection |
| Physical Buttons | ✅ | Power, Volume Up/Down |
| Wi-Fi (2.4 & 5 GHz) | ✅ | `wlan0` UP |
| Bluetooth | ❌ | **Broken on Android 16** (under investigation; works with LDAC on `lineage-22` / Android 15) |
| microSD Card Storage | ✅ | Verified on LineageOS 21/22 (`sdcardfs` fallback included in 23.2) |
| USB-C OTG / External DAC | ✅ | Verified on LineageOS 21/22 |
| Battery & Charging | ✅ | `eta696x` / `mt6357`, design capacity fixed to **`2,940 mAh`** (`2940000` µAh) |
| USB MTP / ADB | ✅ | `0e8d:201c`, `WITH_ADB_INSECURE=true` |
| Dedicated DAP Cleanup | ✅ | `MECHEN H10` identity, `0` vibrators, Phone/Contacts/Calendar/Camera/Flashlight/ALS/LED stripped |
| 3.5mm Inline Remote / Mic | 🧪 | Headset button controls & TRRS microphone yet to be tested |
| Deep Sleep & Standby Drain | 🧪 | Overnight suspend / wakelock behavior yet to be measured |
| Offline Charging Mode | 🧪 | Power-off battery charging UI (`healthd`) yet to be tested |

> Legend: ✅ Working · ❌ Broken (WIP) · 🧪 Yet to be tested  
> *Note*: Hardware not physically present on the MECHEN H10 (SIM/cellular modem, camera/flash, notification LED, vibration motor, ambient light & proximity sensors) is stripped so Android behaves like a native Wi-Fi-only DAP. For a fully working daily driver with Bluetooth & LDAC, use the `lineage-22` branch.

---

## Device-Specific Customizations

- **Native MECHEN H10 Identity**: Sets `PRODUCT_BRAND := MECHEN`, `PRODUCT_MANUFACTURER := MECHEN`, `PRODUCT_MODEL := MECHEN H10`, `PRODUCT_SYSTEM_NAME := m404`, [`overlay/mechen-h10/system.prop`](overlay/mechen-h10/system.prop) (`ro.product.marketname=MECHEN H10`, `bluetooth.device.default_name=MECHEN H10`), and a `k62v1_64_bsp` override in `rw-system.sh` so `alps`/`k62v1_64_bsp` doesn't overwrite `MECHEN H10` at boot.
- **Dedicated Wi-Fi-Only DAP Cleanup (`overlay/mechen-h10/` & `remote_build_lineage23.sh`)**:
  - Strips non-DAP phone/PIM/camera apps (`Dialer`, `Contacts`, `Etar`, `Messaging`/`messaging`, and `Aperture` via `PRODUCT_NO_CAMERA := true`).
  - Framework RRO (`config.xml`, gated on `ro.product.vendor.device=k62v1_64_bsp`) restores `config_useDevInputEventForAudioJack`, `config_showNavigationBar`, `config_setColorTransformAccelerated`, and `config_unplugTurnsOnScreen`, and disables `config_automatic_brightness_available`, `config_intrusiveNotificationLed`, `config_voice_capable`, `config_sms_capable`, `config_mobile_data_capable`, and `config_enable_emergency_call_while_sim_locked`.
  - Installs `/system/product/etc/permissions/mechen_h10_wifi_only.xml` declaring `<unavailable-feature>` for all telephony features (including Android 15/16's 5 granular `telephony.*` sub-features), `sensor.light`, `sensor.proximity`, and all 9 stock `android.hardware.camera*` / `.flash` features, alongside `ro.radio.noril=yes` and `ro.telephony.disable-call=true`.
  - Sets LineageOS `config_deviceLightCapabilities` to `0` (hides Notification & Battery LED settings).
  - Patches `VibratorManagerService.java` to honor `ro.hardware.vibrator.disabled=true` (`hasVibrator() == false`, zero HAL wait).
  - Patches `BatteryService.java` to honor `ro.battery.design_capacity_uah=2940000` (`2,940 mAh`), fixing the stock MT6357 kernel's `10×` typo in `charge_full_design` (`294000` µAh vs actual `2946000` µAh `charge_full`).
- **Stock `Generic.kl` Parity**: Preserves the stock firmware's `Generic.kl` remapping of scancodes `100`, `103`, `108` (`KEY_RIGHTALT`, `KEY_UP`, `KEY_DOWN`) → `MEDIA_PLAY_PAUSE`, `MEDIA_PREVIOUS`, `MEDIA_NEXT` (ODM carryover from sibling `m404` DAP models; the H10 itself only has physical Power and Vol+/- buttons).
- **Bluetooth `connac1x` Guard (`packages/modules/Bluetooth/system/gd/hci/controller_impl.cc`)**: Guards `read_default_erroneous_data_reporting_handler()` with `if (!view.IsValid()) { log::error("invalid command complete view"); return; }` before `view.GetCommandOpCode()`.
- **Kernel `4.19.191` & Stock Vendor Fixes**:
  - Uses `lineage_arm64_bvN4` (EXT4) and enforces `BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE := ext4` (stock kernel has `EROFS` and `F2FS` disabled).
  - Applies `trebledroid-staging` Android 16 legacy kernel `4.19` patches (`NetBpfLoad`, `bpfloader`, `StripXpermsCil`, `plat_sepolicy_genfs_202404.cil`, `sdcardfs`, `vndk`).
  - Patches `system/core/init/selinux.cpp` so `security_setenforce()` `EINVAL` on the stock kernel (built without `CONFIG_SECURITY_SELINUX_DEVELOP`) logs an error instead of aborting `init`.
  - Omits `product_a`/`product_b` from repacked `super_lineage23.img` so LineageOS's `/product -> /system/product` symlink works cleanly.

---

## Repository Layout

```text
.
├── README.md
├── process.md                    # Complete build log, quirks & flashing/unbrick guide
├── overlay/mechen-h10/           # MECHEN H10 framework RRO, system.prop, unavailable-feature XML & product .mk
├── scripts/
│   ├── inspect_firmware.sh       # Non-destructive unpack & analysis of official super.img
│   ├── Dockerfile                # Ubuntu 22.04 LTS LineageOS build container
│   ├── setup_remote_docker.sh    # Provisions Docker + persistent disk/tmpfs on build host
│   ├── remote_build_lineage20.sh # LineageOS 20 sync, patch, overlay & build script
│   ├── remote_build_lineage21.sh # LineageOS 21 sync, patch, BT/init/overlay & build script
│   ├── remote_build_lineage22.sh # LineageOS 22.2 sync, patch, DAP polish & build script
│   ├── remote_build_lineage23.sh # LineageOS 23.2 RAM-only sync, patch, dedicated DAP & build script
│   ├── package_images.sh         # Generates vbmeta_disabled.img, super_lineage23.img & SHA256SUMS
│   └── verify_images.sh          # 6 offline checks (e2fsck, debugfs, budget, avbtool, lpdump, secilc)
└── dist/
    └── SHA256SUMS                # Checksums for release artifacts (binaries gitignored)
```

---

## Quick Start

### Build & Package
Place the official MECHEN H10 SP Flash Tool firmware in `R04A_62_3_32_4inch_M404_M_20250711/`, then:

```bash
bash scripts/inspect_firmware.sh
bash scripts/setup_remote_docker.sh          # sets up Docker + storage on build host
# Run sync -> patch -> build inside the builder container via remote_build_lineage23.sh (see process.md §10)
bash scripts/package_images.sh
bash scripts/verify_images.sh
```

### Flash (Unlocked Bootloader)
> **Note**: Stock `fastbootd` does not enumerate over USB on the MECHEN H10 — use **LK bootloader `fastboot`** (`0e8d:201c`) or **`mtkclient`** (BROM/Preloader mode; `SBC=False, SLA=False, DAA=False`). First boot with fresh `userdata` takes ~2m 40s to enumerate ADB. See [`process.md` §7–10](process.md#7-flashing-real-world-quirks--live-hardware-results) for full backup, `mtkclient`, and stock rollback steps.

```bash
fastboot flash vbmeta_a dist/vbmeta_disabled.img
fastboot flash vbmeta_system_a dist/vbmeta_system_disabled.img
fastboot flash super dist/super_lineage23.img
fastboot flash userdata R04A_62_3_32_4inch_M404_M_20250711/userdata.img
fastboot erase md_udc
fastboot erase metadata
fastboot reboot
```

---

## Credits

- [LineageOS](https://lineageos.org/)
- [TrebleDroid](https://github.com/TrebleDroid) & [phhusson](https://github.com/phhusson)
- [MisterZtr](https://github.com/MisterZtr/LineageOS_gsi) (`lineage-22.2` & `lineage-23.2` TrebleDroid GSI manifests & patches)
- [AndyCGYan](https://github.com/AndyCGYan/lineage_build_unified) (`lineage-20-td` & `lineage-21-td` unified build & patch repos)
- [bkerler/mtkclient](https://github.com/bkerler/mtkclient)
