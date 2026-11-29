# LineageOS for MECHEN H10 (`m404`)

Source-built **LineageOS 20 (Android 13, Vanilla)** with **TrebleDroid (`lineage-20-td`)** patches and device-specific customizations for the **MECHEN H10** 4-inch digital audio player (`MT6762` / `MT6765`, `k62v1_64_bsp`, 3 GB RAM / 32 GB eMMC).

> Full reproducible build log, firmware reverse-engineering notes, discovered quirks, and flashing/unbrick instructions live in [`process.md`](process.md).

---

## Hardware Status (`lineage-20.0`)

Tested live on MECHEN H10 running stock Android 12 (`VNDK 31`) `vendor_a` + stock ARM64 Linux `4.19.191` `boot.img`:

| Feature | Status | Notes |
| :--- | :---: | :--- |
| Boot & Stability | ✅ | `sys.boot_completed=1`, 0 crashes |
| Display & Touchscreen | ✅ | `480×800 @ 210 dpi`, `mtk-tpd`, `leds-mt65xx` brightness |
| Speaker & 3.5mm Audio | ✅ | 32-bit PCM @ `48 kHz` (`audio@7.0`), `mt63xx-accdet` jack detection |
| Physical DAP Buttons | ✅ | Play/Pause (`100`), Prev (`103`), Next (`108`), Vol+/-, Power |
| Wi-Fi & Bluetooth | ✅ | `wlan0`, BT `connac1x` + A2DP audio |
| Battery & Charging | ✅ | `eta696x` / `mt6357` |
| Sensors | ✅ | Accelerometer, Light, Proximity |
| SD Card & USB MTP/ADB | ✅ | `0e8d:201c`, `WITH_ADB_INSECURE=true` |
| MECHEN H10 RRO Overlay | ✅ | `me.phh.treble.overlay.mechen.h10` (`STATE_ENABLED`) |

---

## Device-Specific Customizations

- **Hardware Media Keys (`Generic.kl`)**: Remaps `mtk-kpd` scancodes `100`, `103`, `108` (`KEY_RIGHTALT`, `KEY_UP`, `KEY_DOWN`) back to `MEDIA_PLAY_PAUSE`, `MEDIA_PREVIOUS`, `MEDIA_NEXT` to match stock MECHEN H10 behavior.
- **MECHEN H10 Framework RRO (`overlay/mechen-h10/`)**: Static overlay gated on `ro.product.vendor.device=k62v1_64_bsp` restoring `config_useDevInputEventForAudioJack`, `config_showNavigationBar`, `config_setColorTransformAccelerated`, and `config_unplugTurnsOnScreen`.
- **Kernel `4.19.191` & Stock Vendor Fixes**:
  - Enforces `BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE := ext4` (stock kernel has `EROFS` and `F2FS` disabled).
  - Removes duplicate `genfscon fuseblk` from `device/lineage/sepolicy/common/private/genfs_contexts` (conflicts with stock MTK `vendor_sepolicy.cil`).
  - Patches `system/core/init/selinux.cpp` so `security_setenforce()` `EINVAL` on the stock kernel (built without `CONFIG_SECURITY_SELINUX_DEVELOP`) logs an error instead of aborting `init`.
  - Omits `product_a`/`product_b` from repacked `super_lineage20.img` so LineageOS's `/product -> /system/product` symlink works cleanly.

---

## Repository Layout

```text
.
├── README.md
├── process.md                  # Complete build log, quirks & flashing/unbrick guide
├── overlay/mechen-h10/         # MECHEN H10 TrebleDroid framework RRO & product makefile
├── scripts/
│   ├── inspect_firmware.sh     # Non-destructive unpack & analysis of official super.img
│   ├── Dockerfile              # Ubuntu 22.04 LTS LineageOS 20 build container
│   ├── setup_remote_docker.sh  # Provisions Docker + persistent disk/tmpfs on build host
│   ├── remote_build_lineage20.sh # Sync, patch, inject overlay & compile systemimage
│   ├── package_images.sh       # Generates vbmeta_disabled.img, super_lineage20.img & SHA256SUMS
│   └── verify_images.sh        # 6 offline checks (e2fsck, debugfs, budget, avbtool, lpdump, secilc)
└── dist/
    └── SHA256SUMS              # Checksums for release artifacts (binaries gitignored)
```

---

## Quick Start

### Build & Package
Place the official MECHEN H10 SP Flash Tool firmware in `R04A_62_3_32_4inch_M404_M_20250711/`, then:

```bash
bash scripts/inspect_firmware.sh
bash scripts/setup_remote_docker.sh          # sets up Docker + storage on build host
# Run sync -> patch -> build inside the builder container (see process.md §4–5)
bash scripts/package_images.sh
bash scripts/verify_images.sh
```

### Flash (Unlocked Bootloader)
> **Note**: Stock `fastbootd` does not enumerate over USB on the MECHEN H10 — use **LK bootloader `fastboot`** (`0e8d:201c`) or **`mtkclient`** (BROM/Preloader mode; `SBC=False, SLA=False, DAA=False`). See [`process.md` §7](process.md#7-flashing-real-world-quirks--live-hardware-results) for full backup, `mtkclient`, and stock rollback steps.

```bash
fastboot flash vbmeta_a dist/vbmeta_disabled.img
fastboot flash vbmeta_system_a dist/vbmeta_system_disabled.img
fastboot flash super dist/super_lineage20.img
fastboot flash userdata R04A_62_3_32_4inch_M404_M_20250711/userdata.img
fastboot erase md_udc
fastboot erase metadata
fastboot reboot
```

---

## Credits

- [LineageOS](https://lineageos.org/)
- [TrebleDroid](https://github.com/TrebleDroid) & [phhusson](https://github.com/phhusson)
- [AndyCGYan](https://github.com/AndyCGYan/lineage_build_unified) (`lineage-20-td` unified build & patch repos)
- [bkerler/mtkclient](https://github.com/bkerler/mtkclient)
