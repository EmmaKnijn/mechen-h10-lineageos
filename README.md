# LineageOS for MECHEN H10 (`m404`)

Source-built **LineageOS 23.2 (Android 16 QPR2, Vanilla EXT4)** with **TrebleDroid (`MisterZtr/LineageOS_gsi`)** patches and bespoke DAP customizations for the **MECHEN H10** 4-inch digital audio player (`MT6762` / `MT6765`, `k62v1_64_bsp`, 3 GB RAM / 32 GB eMMC).

> - **Branches**: `lineage-20` (Android 13), `lineage-21` (Android 14), `lineage-22` (Android 15 QPR2), and `lineage-23` (Android 16 QPR2 — `23.2-20261201` `v1.0`, bundling `Droid-ify v0.7.8` + `MechenUpdater`, `47/47` offline QA pass, live-verified on-device including Bluetooth).
> - **Documentation**:
>   - [`docs/process.md`](docs/process.md) — Full reproducible build log, firmware reverse-engineering notes, discovered quirks, and flashing/unbrick instructions
>   - [`docs/CHANGELOG.md`](docs/CHANGELOG.md) — Milestone changelog across `lineage-20` through `lineage-23`
>   - [`docs/RELEASE_TEMPLATE.md`](docs/RELEASE_TEMPLATE.md) — GitHub Releases publishing template for `EmmaKnijn/mechen-h10-lineageos`
>   - [`docs/releases/`](docs/releases/) — Ready-to-publish GitHub release notes and SHA-256 checksums for LineageOS 20.0–23.2

---

## Hardware Status (`lineage-23.2`)

Running **LineageOS 23.2 (Android 16 QPR2, `23.2-20261201-VANILLA-EXT4-GSI`, `BP4A.251205.006`, `lineage23-build-v1`)** over stock Android 12 (`VNDK 31`) `vendor_a` + stock ARM64 Linux `4.19.191` `boot.img`:

| Feature | Status | Notes |
| :--- | :---: | :--- |
| Boot & Stability | ✅ | Boots cleanly on-device (`23.2-20261201`); **47/47** offline edge-case QA (`scripts/test_edgecases_offline.sh`) + 6/6 core checks pass *(note: dirty-flashing over `23.2-20261130` triggered RescueParty and required a Factory Data Reset)* |
| Display & Touchscreen | ✅ | `480×800 @ 210 dpi`, `mtk-tpd`, `leds-mt65xx` brightness (`0–255`) |
| Accelerometer | ✅ | MTK `ACCELEROMETER` active |
| Speaker & 3.5mm Audio | ✅ | 32-bit PCM @ `48 kHz` (`audio@7.0`), `mt63xx-accdet` jack detection |
| Physical Buttons | ✅ | Power, Volume Up/Down |
| Wi-Fi (2.4 & 5 GHz) | ✅ | `wlan0` UP |
| Bluetooth | ✅ | Live-verified working on `23.2-20261201` with `hci_layer.cc` (`UNKNOWN_HCI_COMMAND`) + `controller_impl.cc` patches (`00:00:46:00:00:01` default MTK MAC) |
| microSD Card Storage | ✅ | Verified on LineageOS 21/22 (`sdcardfs` fallback included in 23.2) |
| USB-C OTG / External DAC | ✅ | Verified on LineageOS 21/22 (`ro.audio.usb.period_us=16000`) |
| Battery & Charging | ✅ | `eta696x` / `mt6357`, design capacity fixed to **`2,940 mAh`** (`2940000` µAh) |
| USB MTP / ADB | ✅ | `0e8d:201d` (MTP+ADB) / `0e8d:201c` (ADB / bootloader fastboot), `WITH_ADB_INSECURE=true` |
| Dedicated DAP Cleanup | ✅ | `MECHEN H10` identity, `0` vibrators, Phone/Contacts/Calendar/Camera/Flashlight/ALS/LED stripped; **Droid-ify `v0.7.8`** & **MechenUpdater** bundled |
| 3.5mm Inline Remote / Mic | 🧪 | Headset button controls & TRRS microphone yet to be tested |
| Deep Sleep & Standby Drain | 🧪 | Overnight suspend / wakelock behavior yet to be measured |
| Offline Charging Mode | 🧪 | Power-off battery charging UI (`healthd`) yet to be tested |

> Legend: ✅ Working · ❌ Broken (WIP) · 🧪 Yet to be tested  
> *Note*: Hardware not physically present on the MECHEN H10 (SIM/cellular modem, camera/flash, notification LED, vibration motor, ambient light & proximity sensors) is stripped so Android behaves like a native Wi-Fi-only DAP. If upgrading from `23.2-20261130` to `23.2-20261201`, perform a clean flash or Factory Data Reset (dirty-flashing over `23.2-20261130` triggered RescueParty).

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
- **Bundled FOSS Store & On-Device Updater (`v1.0`)**:
  - **Droid-ify `v0.7.8`** ([`overlay/mechen-h10/prebuilts/Droidify/`](overlay/mechen-h10/prebuilts/Droidify/), `/system/product/app/Droidify`) — prebuilt F-Droid client for installing open-source music players and utilities out of the box without Google Play Services.
  - **MechenUpdater** ([`apps/MechenUpdater/`](apps/MechenUpdater/), `one.knijn.mechenupdater`, `/system/system_ext/priv-app/MechenUpdater`) — dedicated Material You (`Theme.Material3.DynamicColors`) updater app querying GitHub Releases, verifying SHA-256 checksums against `SHA256SUMS`, supporting zero-risk `.img.gz` DSU testing via `DynamicSystemInstallationService`, Virtual A/B `update_engine` OTAs (with strict bootloader/NV partition exclusion), and offline fastboot export.
- **Stock `Generic.kl` Parity**: Preserves the stock firmware's `Generic.kl` remapping of scancodes `100`, `103`, `108` (`KEY_RIGHTALT`, `KEY_UP`, `KEY_DOWN`) → `MEDIA_PLAY_PAUSE`, `MEDIA_PREVIOUS`, `MEDIA_NEXT` (ODM carryover from sibling `m404` DAP models; the H10 itself only has physical Power and Vol+/- buttons).
- **Bluetooth `connac1x` Fixes (`packages/modules/Bluetooth/system/gd/hci/`)**:
  - `controller_impl.cc` (step `# 4`): Guards `read_default_erroneous_data_reporting_handler()` with `if (!view.IsValid()) { log::error("invalid command complete view"); return; }` before `view.GetCommandOpCode()`.
  - `hci_layer.cc` (step `# 4a`): Drops the `is_vendor_specific &&` guard on `ErrorCode::UNKNOWN_HCI_COMMAND` (marking `is_vendor_specific` `[[maybe_unused]]` for `-Werror,-Wunused-variable`), allowing standard opcodes returning `CommandStatus(UNKNOWN_HCI_COMMAND)` (such as `READ_DEFAULT_ERRONEOUS_DATA_REPORTING (0x0c5a)` on MT6762/MT6765) to fall through to the synthetic `CommandComplete` path instead of aborting `handle_command_response()`.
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
├── apps/
│   └── MechenUpdater/            # Material You OTA & DSU updater app (one.knijn.mechenupdater)
├── docs/
│   ├── process.md                # Complete build log, quirks & flashing/unbrick guide
│   ├── CHANGELOG.md              # LineageOS 20 -> 23.2 milestone changelog
│   ├── RELEASE_TEMPLATE.md       # GitHub Releases template
│   └── releases/                 # Release drafts for LineageOS 20.0, 21.0, 22.2 & 23.2
├── overlay/mechen-h10/           # MECHEN H10 RRO, system.prop, unavailable-feature XML, Droid-ify & product .mk
├── scripts/
│   ├── inspect_firmware.sh       # Non-destructive unpack & analysis of official super.img
│   ├── Dockerfile                # Ubuntu 22.04 LTS LineageOS build container
│   ├── setup_remote_docker.sh    # Provisions Docker + persistent disk/tmpfs on build host
│   ├── remote_build_lineage20.sh # LineageOS 20 sync, patch, overlay & build script
│   ├── remote_build_lineage21.sh # LineageOS 21 sync, patch, BT/init/overlay & build script
│   ├── remote_build_lineage22.sh # LineageOS 22.2 sync, patch, DAP polish & build script
│   ├── remote_build_lineage23.sh # LineageOS 23.2 RAM-only sync, patch, dedicated DAP & build script
│   ├── package_images.sh         # Generates vbmeta_disabled.img, super_lineage23.img & SHA256SUMS
│   ├── verify_images.sh          # 6 offline checks (e2fsck, debugfs, budget, avbtool, lpdump, secilc)
│   ├── test_edgecases_offline.sh # 47-check offline edge-case QA suite against dist/ images
│   └── test_live_device.sh       # Live ADB post-flash regression & hardware QA suite
└── dist/
    └── SHA256SUMS                # Checksums for release artifacts (binaries gitignored; .img.xz < 1 GiB for GitHub Releases)
```

---

## Quick Start

### Build, Package & Verify
Place the official MECHEN H10 SP Flash Tool firmware in `R04A_62_3_32_4inch_M404_M_20250711/`, then:

```bash
bash scripts/inspect_firmware.sh
bash scripts/setup_remote_docker.sh          # sets up Docker + storage on build host
# Run sync -> patch -> build inside the builder container via remote_build_lineage23.sh (see docs/process.md §10)
bash scripts/package_images.sh
bash scripts/verify_images.sh
bash scripts/test_edgecases_offline.sh       # 47/47 offline edge-case QA checks
# After flashing over USB:
bash scripts/test_live_device.sh             # live ADB post-flash regression suite
```

### Flash (Unlocked Bootloader)
> **Note**: Stock `fastbootd` does not enumerate over USB on the MECHEN H10 — use **LK bootloader `fastboot`** (`0e8d:201c`) or **`mtkclient`** (BROM/Preloader mode; `SBC=False, SLA=False, DAA=False`). First boot with fresh `userdata` takes ~2m 40s to enumerate ADB. If you downloaded `super_lineage23.img.xz` from GitHub Releases, decompress it first with `xz -d super_lineage23.img.xz`. See [`docs/process.md` §7–10](docs/process.md#7-flashing-real-world-quirks--live-hardware-results) for full backup, `mtkclient`, and stock rollback steps.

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
