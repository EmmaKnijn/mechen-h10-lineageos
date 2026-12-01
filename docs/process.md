# Building LineageOS (20 – 23.2) for the MECHEN H10 (`m404`)

This document records the complete, reproducible engineering process for analyzing the official MECHEN H10 firmware, designing a device-specific MECHEN H10 overlay, compiling **Vanilla LineageOS (20 / Android 13 through 23.2 / Android 16 QPR2)** images with **TrebleDroid** patches from source on a remote Docker build host, packaging flashable artifacts, verifying compatibility offline against the stock firmware, and safely flashing/recovering the device. Sections 1–7 document the initial LineageOS 20 bring-up and flashing/unbrick procedures; Sections 8–10 cover LineageOS 21, 22.2, and 23.2.

---

## 1. Device & Official Firmware Analysis

### Source Firmware Package
- **Directory**: `R04A_62_3_32_4inch_M404_M_20250711/` (SP Flash Tool package, 3.5 GiB total)
- **USB Device ID (normal Android MTP+ADB)**: `0e8d:201d MediaTek Inc. MECHEN H10`
- **Scatter file**: `MT6765_Android_scatter.txt` (`platform: MT6765`, `project: k62v1_64_bsp`, `storage: EMMC`, `block_size: 0x20000`)

### Hardware & Kernel Profile (Extracted from `boot.img` & DTB)

| Component | Details | Source |
| :--- | :--- | :--- |
| **SoC / Board** | MediaTek MT6762 / MT6765 (`k62v1_64_bsp`, Cortex-A53 octa-core) | `MT6765_Android_scatter.txt`, `vendor_a/build.prop` |
| **ABI / Userspace** | 64-bit + 32-bit (`arm64-v8a`, `armeabi-v7a`, `armeabi`), `zygote64_32`, `binder64` | `vendor_a/build.prop` |
| **Boot Image** | Android Boot Header v2, `page_size=2048`, embedded DTB (`100,349` bytes), `fastbootd` in recovery ramdisk | `boot.img` header |
| **Kernel** | ARM64 **Linux 4.19.191** (`clang 11.0.1`), 4K pages | `boot.img` decompressed `Image` |
| **Filesystems** | `CONFIG_EXT4_FS=y`, `CONFIG_EXT4_ENCRYPTION=y`; **`CONFIG_EROFS_FS` & `CONFIG_F2FS_FS` disabled** | Kernel `IKCONFIG` |
| **SELinux** | `CONFIG_SECURITY_SELINUX=y`; **`CONFIG_SECURITY_SELINUX_DEVELOP` & `_DISABLE` NOT set** (strictly enforcing) | Kernel `IKCONFIG` |
| **Kernel Features** | `CONFIG_BPF=y`, `CONFIG_CGROUP_BPF=y`, `CONFIG_BPF_SYSCALL=y`, `CONFIG_BPF_JIT_ALWAYS_ON=y`, `CONFIG_ANDROID_BINDERFS=y`, `CONFIG_OVERLAY_FS=y`, `CONFIG_PSI=y`, `CONFIG_DM_VERITY=y`; `CONFIG_USERFAULTFD` disabled | Kernel `IKCONFIG` |
| **Hardware Peripherals (DTB)** | `mt6357` PMIC + audio codec (`mt_soc_codec_63xx`, `accdet` 3.5mm jack, LEDs), `eta696x_charger`, `mt6765-consys` (Wi-Fi `gen4m` / BT `connac1x` / FM `mt6631`), `cap_touch`, `hifi-gpio`, physical DAP keys (`nextsongkey`, `previoussongkey`) | `boot.img` embedded DTB |
| **Display** | 4-inch panel, `ro.sf.lcd_density=210`, `ORIENTATION_0`, no HDR, `ro.hardware.egl=meow`, `hwcomposer=mtk_common` (HWC 2.1), `debug.renderengine.backend=skiagl` | `vendor_a/build.prop` |
| **OEM Unlock** | `ro.oem_unlock_supported=1` | `vendor_a/build.prop` |

### Partition Scheme, AVB 2.0 & Stock Treble Split

1. **A/B Seamless Updates + Virtual A/B Dynamic Partitions**:
   - Slots `_a` and `_b` exist for `boot`, `dtbo`, `vbmeta`, `vbmeta_system`, `vbmeta_vendor`, `lk`, `tee`, `md1img`, `scp`, `spmfw`, `sspm`, `gz`.
   - `super` partition size: `0x128a00000` (`4,976,541,696` bytes / `4.63 GiB`), `metadata_max_size=65536`, `metadata_slot_count=3`, `virtual_ab_device`, groups `main_a` and `main_b` (`4,974,444,544` bytes max each).
   - Stock dynamic partitions inside `super.img`:
     - `product_a`: `683,638,784` bytes (`652.0 MiB`)
     - `system_a`: `2,404,675,584` bytes (`2,293.3 MiB`)
     - `system_b`: `129,368,064` bytes (`123.4 MiB`)
     - `vendor_a`: `368,828,416` bytes (`351.7 MiB`)
     - `product_b`, `vendor_b`: `0` bytes
   - `/data` uses FBE v2 (`inlinecrypt`, `fileencryption=aes-256-xts:aes-256-cts:v2`, metadata key directory on `/dev/block/by-name/md_udc` mounted at `/metadata`).

2. **AVB 2.0 Verification Chain (`avbtool info_image`)**:
   - `vbmeta.img` (SHA256_RSA2048, `Flags: 0`) chains `boot`, `vbmeta_system`, `vbmeta_vendor`, and verifies `dtbo` by hash.
   - `vbmeta_vendor.img`: `com.android.build.vendor.os_version = 12`, `careai/AIM-H1/AIM-H1:11/RP1A.200720.011/1712235911:user/release-keys`, `security_patch = 2023-03-05`.
   - `vbmeta_system.img`: `com.android.build.system.os_version = 13`, `SUNMAX/Tab_6_4G/Tab_6_4G:12/SP1A.210812.016/47216:user/release-keys`, `security_patch = 2023-04-05`.

3. **Why TrebleDroid + LineageOS 20 (Android 13) Is the Optimal Architecture**:
   - The official MECHEN firmware **already** ships a Project Treble split (`ro.treble.enabled=true`): an **Android 12 (`ro.vndk.version=31`, `plat_sepolicy_vers=31.0`, VINTF `target-level=5`)** vendor partition paired with a generic **Android 13 (`SDK 33`)** system image (`sys_mssi_64_cn`).
   - Keeping the stock `vendor_a` and stock `boot.img` (Linux `4.19.191`) preserves 100% of MediaTek's proprietary HALs (`audio@7.0`, `bluetooth@1.1`, `graphics.composer@2.1`, `wifi@1.0`, `keymaster@4.1`, `mt6357`, `eta696x`, `hifi-gpio`) and stock vendor overlays (`FrameworkResOverlay`, `FrameworkResOverlayExt`, `WifiResOverlay`).
   - LineageOS 20 (Android 13) has **native** `VNDK 31` (`com.android.vndk.v31.apex`) and **native** Linux `4.19` kernel compatibility.

---

## 2. Stock Firmware Extraction & Hardware Findings

Running [`scripts/inspect_firmware.sh`](../scripts/inspect_firmware.sh) unpacked `super.img` non-destructively into `work/unpacked/` (`simg2img` + `lpunpack`) and read partition contents via `debugfs`:

```bash
bash scripts/inspect_firmware.sh
```

### Critical Findings Incorporated Into Our Build

1. **Stock `Generic.kl` Media Key Remapping (ODM Carryover)**:
   Inspecting `system_a/system/usr/keylayout/Generic.kl` revealed that the stock firmware remaps three Linux scancodes:
   ```text
   key 100   MEDIA_PLAY_PAUSE   # Standard AOSP: ALT_RIGHT
   key 103   MEDIA_PREVIOUS     # Standard AOSP: DPAD_UP
   key 108   MEDIA_NEXT         # Standard AOSP: DPAD_DOWN
   ```
   > **Hardware note**: The MECHEN H10 itself only has physical **Power** and **Volume +/-** buttons (no physical Play/Pause, Prev, or Next keys); these `Generic.kl` entries are an ODM carryover from sibling `m404` DAP models in the shared stock firmware. We keep them for stock parity.

2. **Stock `product_a` Framework Overlay Values**:
   Decoding `product_a/overlay/framework-res__auto_generated_rro_product.apk` revealed critical hardware defaults that would otherwise be lost when replacing `system_a`/`product_a`:
   - `config_useDevInputEventForAudioJack = true` (needed for MT6357 `accdet` 3.5mm headphone jack plug/unplug events)
   - `config_showNavigationBar = true` (matches `qemu.hw.mainkeys=0`)
   - `config_setColorTransformAccelerated = true`
   - `config_unplugTurnsOnScreen = true`
   - `config_wifi_tcp_buffers = 1730560,3461120,6922240,524288,1048576,4525824`

3. **Kernel Constraints**:
   - Because `CONFIG_EROFS_FS` and `CONFIG_F2FS_FS` are disabled in the stock `4.19.191` kernel, `BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE := ext4` is explicitly enforced in `device/phh/treble/board-base.mk`.
   - Because `CONFIG_SECURITY_SELINUX_DEVELOP` is disabled, we extracted `vendor_a`'s `/etc/selinux/vendor_sepolicy.cil` and `plat_pub_versioned.cil` (`plat_sepolicy_vers=31.0`) to run an offline `secilc` policy merge check against our compiled `system.img`.

---

## 3. MECHEN H10 Device Overlay & Customization

We created a dedicated TrebleDroid Runtime Resource Overlay under [`overlay/mechen-h10/`](../overlay/mechen-h10/) *(initial LineageOS 20 configuration below; expanded in [§8](#8-lineageos-21-android-14--lineage-21-td-upgrade--verification)–[§10](#10-lineageos-232-android-16-qpr2--ram-only-build--bluetooth-hci-fix) with `system.prop`, `mechen_h10_wifi_only.xml`, and DAP properties)*:

- [`overlay/mechen-h10/Android.mk`](../overlay/mechen-h10/Android.mk): Defines `treble-overlay-mechen-h10` with `LOCAL_IS_RUNTIME_RESOURCE_OVERLAY := true` and `LOCAL_PRIVATE_PLATFORM_APIS := true` (required to override internal framework `config_*` resources), installed to `/system/product/overlay/treble-overlay-mechen-h10.apk`.
- [`overlay/mechen-h10/AndroidManifest.xml`](../overlay/mechen-h10/AndroidManifest.xml): Static overlay targeting `android`, gated on `ro.product.vendor.device=k62v1_64_bsp` (`priority=785`) so it automatically activates on the MECHEN H10.
- [`overlay/mechen-h10/res/values/config.xml`](../overlay/mechen-h10/res/values/config.xml): Preserves the 3.5mm audio jack dev-input flag, navigation bar, accelerated color transform, unplug wake, and (on LineageOS 20) Wi-Fi TCP buffer tuning.
- [`overlay/mechen-h10/mechen_h10.mk`](../overlay/mechen-h10/mechen_h10.mk): Adds `treble-overlay-mechen-h10` to `PRODUCT_PACKAGES` and preserves `qemu.hw.mainkeys=0`, `ro.audio.usb.period_us=16000`, and `persist.sys.fuse.passthrough.enable=true`.

---

## 4. Remote Docker Build Server Setup (`root@192.168.106.9`)

To compile LineageOS 20 cleanly and quickly without overloading the local workstation (30 GiB RAM, Fedora 45), builds run remotely on **`root@192.168.106.9`** (40 CPU cores, 440 GiB RAM, Debian 13 Proxmox VE `7.0.14-30-pve`) inside an **Ubuntu 22.04 LTS Docker container** ([`scripts/Dockerfile`](../scripts/Dockerfile)):

- **Persistent Source & Docker Storage (`/mnt/lineage-src`)**: Provisioned on the unused 465.76 GiB `/dev/sda1` LVM PV (`vg-build/lineage-src`, `ext4`, added to `/etc/fstab`). Holds:
  - `/mnt/lineage-src/docker` (Docker `data-root` via `/etc/docker/daemon.json` so the 37 GiB `pve-root` stays clean)
  - `/mnt/lineage-src/lineage-20` (persistent shallow `lineage-20.0` source tree, `104 GiB` — no re-downloads on rebuild)
  - `/mnt/lineage-src/ccache` (persistent `35 GiB` `ccache`)
  - `/mnt/lineage-src/out-dist` (staged finished `system.img`, `.xz`, checksums, and patch logs)
- **RAM-Backed Build Output (`/mnt/lineage-out`)**: `140 GiB` `tmpfs` mounted for `OUT_DIR=/out` so all intermediate build artifacts (`102 GiB` peak) compile at RAM speed across 32 cores while leaving ~298 GiB RAM free.

### Host Quirks Encountered & Solved
1. **Debian 13 (`trixie`) Docker package split**: Installing `docker.io` with `--no-install-recommends` installs `dockerd` without the client CLI; adding `docker-cli` explicitly resolved it.
2. **Proxmox VE Linux 7.0 AppArmor + Ubuntu 22.04 glibc**: Default `docker-default` AppArmor profile blocked `pthread_create()` inside Ubuntu 22.04 containers (`curl: (6) getaddrinfo() thread failed to start`). Solved cleanly by fetching `repo` in the build context on the host (`COPY repo`) and passing `--security-opt apparmor=unconfined --security-opt seccomp=unconfined --ulimit nofile=65536:65536` to `docker run`.

Provisioning command:
```bash
bash scripts/setup_remote_docker.sh
```

---

## 5. Source Sync, Patching & Compilation Log

All remote build orchestration lives in [`scripts/remote_build_lineage20.sh`](../scripts/remote_build_lineage20.sh):

### Source Sync
- `repo init -u https://github.com/LineageOS/android.git -b lineage-20.0 --git-lfs --depth=1`
- Cloned `AndyCGYan/lineage_build_unified` (`-b lineage-20-td`) and `AndyCGYan/lineage_patches_unified` (`-b lineage-20-td`)
- Copied `lineage_build_unified/local_manifests_treble/*.xml` into `.repo/local_manifests/`
- Synced with `repo sync -c --force-sync --optimized-fetch --no-tags --no-clone-bundle --prune -j16` (**104 GiB** total on `/mnt/lineage-src/lineage-20`)

### Patches Applied
1. `patches_treble_prerequisite` (5 patches across `frameworks/base`, `frameworks/native`, `packages/modules/Bluetooth`) — applied cleanly.
2. `patches_treble_td` (all TrebleDroid patches across 21 repositories including `bionic`, `build/make`, `external/selinux`, `frameworks/av`, `frameworks/base`, `system/core`, `system/netd`, `system/vold`, etc.) — applied cleanly.
3. `patches_platform` (LineageOS platform patches across 7 repositories) — applied cleanly.
4. `patches_treble` (`build/make`, `device/phh/treble`, `packages/apps/Settings`, `system/core`, `vendor/lineage`) — applied cleanly.
   - *Note*: `patches_treble/treble_app/0001-Remove-Securize-2-2.patch` conflicted against upstream `treble_app` and was intentionally skipped because we ship the prebuilt `vendor/hardware_overlay/TrebleApp/app.apk` rather than rebuilding `treble_app` with Gradle.
5. **MECHEN H10 customizations**:
   - Remapped `frameworks/base/data/keyboards/Generic.kl` keys `100`/`103`/`108` to `MEDIA_PLAY_PAUSE`/`MEDIA_PREVIOUS`/`MEDIA_NEXT`.
   - Injected `overlay/mechen-h10/` into `vendor/hardware_overlay/Mechen/H10/`, registered `mechen_h10.mk` in `device/phh/treble/base.mk`, enforced `BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE := ext4` in `device/phh/treble/board-base.mk`, and ran `device/phh/treble/generate.sh lineage`.
   - **Critical SELinux vendor compatibility fix (caught by offline `secilc` check!)**: Commented out `genfscon fuseblk / u:object_r:vfat:s0` in `device/lineage/sepolicy/common/private/genfs_contexts`, which conflicted with stock MediaTek `vendor_a/etc/selinux/vendor_sepolicy.cil`'s `(genfscon fuseblk / (u object_r fuseblk ((s0) (s0))))`.
   - **Critical `init` `security_setenforce` fix (caught via live `expdb` dump!)**: Patched `system/core/init/selinux.cpp:729` to log `PLOG(ERROR)` instead of `PLOG(FATAL)` when `security_setenforce()` returns `EINVAL`. The stock MECHEN H10 `4.19.191` kernel (`# CONFIG_SECURITY_SELINUX_DEVELOP is not set`) boots permissive and rejects writes to `/sys/fs/selinux/enforce` with `-EINVAL`; without this patch, LineageOS `init` aborts with `InitFatalReboot: signal 6` immediately after loading the SELinux policy.

### Compilation Results
- **Target**: `lunch lineage_arm64_bvN-userdebug` (`LINEAGE_VERSION=20.0-20261129-UNOFFICIAL-arm64_bvN`, `BUILD_ID=TQ3A.230901.001`, `PLATFORM_VERSION=13`, `WITH_ADB_INSECURE=true`)
- **Initial full build**: `161,947 / 161,947` ninja targets in **1h 41m 32s** (`-j32`, peak `tmpfs` usage `102 / 140 GiB`, `298 GiB` RAM free)
- **Incremental rebuild #1 (`genfscon fuseblk` SELinux fix)**: `1,054 / 1,054` targets in **1m 54s** (`28s` `rsync` delta sync)
- **Incremental rebuild #2 (`init/selinux.cpp` `security_setenforce` fix)**: `42 / 42` targets in **1m 37s** (`25s` `rsync` delta sync)

---

## 6. Packaging & Offline Verification Results

Packaging ([`scripts/package_images.sh`](../scripts/package_images.sh)) produced four flashable outputs in `dist/` (note `super_lineage20.img` omits `product_a`/`product_b` because LineageOS 20 GSI symlinks `/product -> /system/product`):

| Artifact | Size | SHA-256 | Purpose |
| :--- | :--- | :--- | :--- |
| `dist/lineage-20.0-mechen-h10-arm64-bvN.img` | `2.2 GiB` (`2,264,313,856 B`) | `fa57e559e8518ee211d90c9b5a4fdddd344bf395346383648504b27227e6c027` | Raw `ext4` LineageOS 20 system image |
| `dist/lineage-20.0-mechen-h10-arm64-bvN.img.xz` | `772 MiB` | *(decompresses to above)* | Compressed archive of the system image |
| `dist/vbmeta_disabled.img` | `4.0 KiB` | `f2f8e86ff804ec03806e03a73b9f0a56ce01256b76b5e7fc24d5b5a410db0c09` | AVB 2.0 `vbmeta` with `Flags: 3` (verification + dm-verity disabled) |
| `dist/vbmeta_system_disabled.img` | `4.0 KiB` | `f2f8e86ff804ec03806e03a73b9f0a56ce01256b76b5e7fc24d5b5a410db0c09` | AVB 2.0 `vbmeta_system` with `Flags: 3` |
| `dist/super_lineage20.img` | `2.5 GiB` | `3e4c27c5d00966ee99204a6865c5376544c7a4e7c1405d52f45ab6a56a72ea0c` | Repacked sparse `super.img` (stock `vendor_a` + LineageOS 20 `system_a`) for bootloader `fastboot` / SP Flash Tool |

### Automated Offline Verification (`scripts/verify_images.sh`) — 6/6 PASSED

| Check | Tool(s) | Result |
| :--- | :--- | :--- |
| **1. Filesystem & `ext4` Integrity** | `file`, `e2fsck -fn` | **PASS** — Journal-less `ext4` with extents (`7948/8160` files, `0` errors) |
| **2. System Contents, VNDK 31, Overlay & Media Keys** | `debugfs` | **PASS** — Android `13` (`SDK 33`), `LINEAGE_VERSION=20.0-20261129-UNOFFICIAL-arm64_bvN`, Vanilla (no GApps), `com.android.vndk.v31` apex present, `/system/product/overlay/treble-overlay-mechen-h10.apk` present, `Generic.kl` keys `100`/`103`/`108` mapped to `MEDIA_PLAY_PAUSE`/`MEDIA_PREVIOUS`/`MEDIA_NEXT`, `qemu.hw.mainkeys=0`, `ro.audio.usb.period_us=16000` |
| **3. Dynamic Partition Budget** | `stat` | **PASS** — `system_a` (`2,264,313,856 B`) + `vendor_a` (`368,828,416 B`) = `2,633,142,272 B` <= `4,974,444,544 B` (`2,232 MiB` free headroom) |
| **4. AVB Metadata** | `avbtool info_image` | **PASS** — `Algorithm: NONE`, `Flags: 3`, `4096 B` padded |
| **5. Repacked `super_lineage20.img` Geometry** | `simg2img`, `lpdump` | **PASS** — Exact stock geometry (`Size: 4976541696`, `virtual_ab_device`, `slot_count: 3`, `main_a`/`main_b` `4974444544`, `system_a` + `vendor_a`) |
| **6. Merged SELinux Policy (`31.0`)** | Built TrebleDroid `secilc` | **PASS** — Compiled `plat_sepolicy.cil` + `31.0.cil` + `31.0.compat.cil` + `system_ext_sepolicy.cil` + stock `vendor_a`'s `plat_pub_versioned.cil` + `vendor_sepolicy.cil` into `1018 KiB` `merged_sepolicy` with **0 errors** |

---

## 7. Flashing, Real-World Quirks & Live Hardware Results

### Discovered MECHEN H10 Flashing Quirks (Important!)
1. **Stock `fastbootd` does NOT enumerate over USB**: Running `adb reboot fastboot` boots the device into the `fastbootd` UI, but the recovery USB gadget does not enumerate on Linux (`lsusb` shows nothing, even after replugging).
   - **Workaround**: From the `fastbootd` menu on-screen, select **Reboot to bootloader** (using Volume keys + Power) to enter LK bootloader `fastboot` mode (`0e8d:201c`), where USB works reliably (`unlocked: yes`, `current-slot: a`, `partition-size:super: 0x128a00000`). Flash the repacked `dist/super_lineage20.img` directly from bootloader `fastboot`!
2. **Stock Recovery has no "Reboot to bootloader" option & hardware boot-menu combos don't trigger from recovery**: Stock recovery only offers *Factory reset* and *Reboot*.
   - **Unbrick / BROM access via `mtkclient`**: Confirmed that the MECHEN H10 MT6765 SoC is completely unprotected (`SBC=False`, `SLA=False`, `DAA=False`, `HW code=0x766`). Installing `mtkclient` (`V2.1.4`) + `52-mtk.rules` and passing `--preloader R04A_62_3_32_4inch_M404_M_20250711/preloader_k62v1_64_bsp.bin` provides full read/write/diagnostic access (including dumping `expdb` kernel/init crash logs!).
3. **Do NOT pass `--disable-verity --disable-verification` when flashing `dist/vbmeta_disabled.img`**: Because `dist/vbmeta_disabled.img` already has `AVB0` `Flags: 3` baked in, passing `--disable-verity` triggers `fastboot: error: Failed to find AVB_MAGIC at offset: 0` on Fedora's `fastboot`. Flash directly with plain `fastboot flash vbmeta_a dist/vbmeta_disabled.img`.
4. **Offline charge after `mtkclient reset`**: Because `para` has `off-mode-charge=1`, resetting out of BROM while USB is connected enters the charging screen until you press and hold **Power** to boot Android.

### Bootloop Diagnosis & Fix (Live Bring-Up Log)
On the first flash (before the `init/selinux.cpp` fix), the device showed *Orange State* → MECHEN splash, rebooted twice, and entered stock recovery. Dumping `expdb` via `mtkclient` revealed the exact cause immediately:
```text
init: [libfs_mgr]Created logical partition system_a on device /dev/block/dm-0
init: [libfs_mgr]Created logical partition vendor_a on device /dev/block/dm-1
EXT4-fs (dm-0): mounted filesystem without journal.
EXT4-fs (dm-1): mounted filesystem without journal.
init: Loading SELinux policy
audit: type=1403 ... lsm=selinux res=1
selinux: SELinux: Loaded file_contexts
init: security_setenforce(true) failed: Invalid argument
init: InitFatalReboot: signal 6
```
Patching `system/core/init/selinux.cpp:729` (`PLOG(FATAL)` → `PLOG(ERROR)`), rebuilding incrementally (`1m 37s`), and flashing the raw `super_lineage20.raw.img` via `mtkclient` (`w super`) booted straight to the LineageOS 20 animation and Setup Wizard (`sys.boot_completed=1`) on the very next boot!

### Step 7.1: Critical Pre-Flash Backup (Recommended Before Modifying Stock)
Back up device-unique MediaTek partitions (not included in the stock firmware package):
```bash
mtk.py r nvram,nvdata,nvcfg,protect1,protect2,proinfo,seccfg,para backup_unique/ \
  --preloader R04A_62_3_32_4inch_M404_M_20250711/preloader_k62v1_64_bsp.bin
```

### Step 7.2: Flashing Method 1 — Bootloader `fastboot` (Verified Working)
1. Boot into bootloader `fastboot` (`adb reboot bootloader`, or if in `fastbootd`, choose **Reboot to bootloader** on-screen; verify `0e8d:201c` in `fastboot devices`).
2. Flash AVB-disabled `vbmeta`, repacked `super_lineage20.img`, and clean userdata/metadata:
   ```bash
   fastboot flash vbmeta_a dist/vbmeta_disabled.img
   fastboot flash vbmeta_system_a dist/vbmeta_system_disabled.img
   fastboot flash super dist/super_lineage20.img
   fastboot flash userdata R04A_62_3_32_4inch_M404_M_20250711/userdata.img
   fastboot erase md_udc
   fastboot erase metadata
   fastboot reboot
   ```

### Step 7.3: Flashing Method 2 — `mtkclient` BROM/Preloader Mode (Verified Working)
Useful if `fastboot` is unreachable or for unbricking:
1. Convert `dist/super_lineage20.img` to raw (truncated cleanly past `vendor_a` at `2,635,055,104` bytes so `mtkclient` writes raw bytes cleanly without trailing zeros):
   ```bash
   simg2img dist/super_lineage20.img work/super_lineage20.raw.img
   truncate -s 2635055104 work/super_lineage20.raw.img
   ```
2. Flash via `mtkclient` (with `52-mtk.rules` installed in `/etc/udev/rules.d/`):
   ```bash
   mtk.py w vbmeta_a dist/vbmeta_disabled.img --preloader R04A_62_3_32_4inch_M404_M_20250711/preloader_k62v1_64_bsp.bin
   mtk.py w vbmeta_system_a dist/vbmeta_system_disabled.img --preloader R04A_62_3_32_4inch_M404_M_20250711/preloader_k62v1_64_bsp.bin
   mtk.py w super work/super_lineage20.raw.img --preloader R04A_62_3_32_4inch_M404_M_20250711/preloader_k62v1_64_bsp.bin
   mtk.py reset
   ```
   Then hold **Power** to boot out of offline charging mode.

### Step 7.4: Live Hardware Verification Results (MECHEN H10 on LineageOS 20)

Verified live on the connected MECHEN H10 running `LINEAGE_VERSION=20.0-20261129-UNOFFICIAL-arm64_bvN`:

| Subsystem | Status | Observed Live Verification Details |
| :--- | :--- | :--- |
| **Boot & Stability** | **WORKING** | `sys.boot_completed=1`, `0` crashes in `logcat -b crash` |
| **Display & Touch** | **WORKING** | `480x800 @ 210 dpi`, `mtk-tpd` multi-touch, `leds-mt65xx` brightness (`0–255`), software nav bar active |
| **MECHEN H10 RRO Overlay** | **WORKING** | `me.phh.treble.overlay.mechen.h10` is `STATE_ENABLED` (`4/4` bools mapped into `framework-res.apk`; harmless idmap warning on deprecated `config_wifi_tcp_buffers`) |
| **Speaker & 3.5mm Audio** | **WORKING** | MTK Audio HAL (`AUDIO_FORMAT_PCM_32_BIT` @ `48 kHz`), `mt63xx-accdet Headset` 3.5mm jack plug/unplug detection works |
| **Physical Buttons** | **WORKING** | Power, Volume Up/Down (`mtk-kpd` / `mtk-pmic-keys`; no physical Play/Pause/Prev/Next buttons on H10 hardware) |
| **Wi-Fi** | **WORKING** | `wlan0` UP, connects cleanly |
| **Bluetooth** | **WORKING** | `state: ON`, `0` crashes, pairing & audio working |
| **Battery & Charging** | **WORKING** | `eta696x`/`mt6357` reporting level, voltage (`4179 mV`), temperature, USB/AC charging |
| **Sensors & Auto-Brightness** | **PARTIAL** | Accelerometer works; MTK `k62v1_64_bsp` HAL registers `LIGHT`/`PROXIMITY` stubs (and `vendor_FrameworkResOverlayExt.apk` enables `config_automatic_brightness_available`), but H10 does not have a working ambient light sensor — auto-brightness does not work (manual brightness slider works) |
| **USB / ADB / MTP / SD** | **WORKING** | ADB (`0e8d:201c`), MTP, SD card all working |

### Step 7.5: Rolling Back to Official Stock Firmware
To return 100% to stock firmware at any time:
- **Via bootloader `fastboot`**:
  ```bash
  fastboot flash vbmeta_a R04A_62_3_32_4inch_M404_M_20250711/vbmeta.img
  fastboot flash vbmeta_system_a R04A_62_3_32_4inch_M404_M_20250711/vbmeta_system.img
  fastboot flash super R04A_62_3_32_4inch_M404_M_20250711/super.img
  fastboot flash userdata R04A_62_3_32_4inch_M404_M_20250711/userdata.img
  fastboot erase md_udc
  fastboot erase metadata
  fastboot reboot
  ```
- **Via `mtkclient` / SP Flash Tool (unbrick)**:
  Flash stock `vbmeta.img`, `vbmeta_system.img`, unsparsed stock `super.img` (`simg2img`), and stock `userdata.img` (never use *Format All* in SP Flash Tool).

---

## 8. LineageOS 21 (Android 14 / `lineage-21-td`) Upgrade & Verification

On branch `lineage-21`, the build pipeline was upgraded to **LineageOS 21.0 (Android 14 / API 34, `AP2A.240905.003`)** using `AndyCGYan/lineage_build_unified` and `lineage_patches_unified` (`lineage-21-td`) while retaining full compatibility with the stock Android 12 (`VNDK 31`) `vendor_a` and ARM64 Linux `4.19.191` kernel.

### Step 8.1: Pre-Build Porting & Pipeline Changes
- **`overlay/mechen-h10/res/values/config.xml`**: Removed deprecated `config_wifi_tcp_buffers` (eliminated the harmless `idmap` warning seen on LineageOS 20).
- **`overlay/mechen-h10/mechen_h10.mk`**: Added `ro.dalvik.vm.enable_uffd_gc=false` alongside `ro.audio.usb.period_us=16000` (ART on Linux 4.19 without `CONFIG_USERFAULTFD` also handles fallback gracefully).
- **`scripts/remote_build_lineage21.sh`**:
  - Syncs `LineageOS/android.git -b lineage-21.0 --depth=1` into `/mnt/lineage-src/lineage-21` (`123 GiB`, alongside the intact `104 GiB` `lineage-20` tree).
  - Adds a retry loop with cooldown and lower concurrency (`-j2`/`-j1`) to handle anonymous GitHub rate limits (`git requires authentication` / `expected flush after ref listing`) cleanly without manual intervention.
  - Applies `lineage-21-td` patches (`patches_platform`, `patches_treble`, `patches_treble_td`, `patches_platform_personal`, `patches_treble_personal`, skipping `treble_app` as prebuilt `app.apk` is used) with **0 conflicts**.
  - Re-applies all MECHEN H10 device fixes (`Generic.kl` keys `100`/`103`/`108`, `genfscon fuseblk` removal, `system/core/init/selinux.cpp` `PLOG(FATAL)` → `PLOG(ERROR)`, `BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE := ext4`, and `overlay/mechen-h10/`).
  - Sources `vendor/lineage/vars/aosp_target_release` (`ap2a`) to launch `lineage_arm64_bvN-ap2a-userdebug` (`WITH_ADB_INSECURE=true`).
- **`scripts/setup_remote_docker.sh`, `scripts/package_images.sh`, `scripts/verify_images.sh`**: Parameterized for LineageOS 21 (`LINEAGE_VER=21.0`, `ANDROID_REL=14`, `ANDROID_SDK=34`, `super_lineage21.img`, `160G` RAM `tmpfs` at `/mnt/lineage-out`).

### Step 8.2: Compilation, Live Bug Discovery & Android 14 Bluetooth Fix
1. **Initial Full Build**:
   - Compiled `lineage_arm64_bvN-ap2a-userdebug` (`179,030/179,030` targets) in `2h 14m 30s` on `root@192.168.106.9`, producing a `2.3 GiB` ext4 image (`2,458,247,168 B`).
   - Passed all 6/6 offline checks and booted directly to `sys.boot_completed=1` on the first flash.
2. **Bluetooth Crash Diagnosed Live (`controller.cc:454`)**:
   - Live `logcat -b crash` on the initial Android 14 boot caught a single crash in `com.android.bluetooth`:
     ```text
     Abort message: 'assertion 'was_validated_' failed'
     Controller::impl::read_default_erroneous_data_reporting_handler(CommandCompleteView view)
     packages/modules/Bluetooth/system/gd/hci/controller.cc:454
     ```
   - Root cause: On MediaTek's `connac1x` BT controller, `read_default_erroneous_data_reporting_handler()` calls `view.GetCommandOpCode()` inside `ASSERT(...)` without first calling `view.IsValid()`, triggering PacketView's `was_validated_` assertion.
   - **Fix** (integrated into `scripts/remote_build_lineage21.sh`):
     ```cpp
     if (!view.IsValid()) { LOG_ERROR("invalid command complete view"); return; }
     ASSERT(view.GetCommandOpCode() == OpCode::READ_DEFAULT_ERRONEOUS_DATA_REPORTING);
     ```
3. **Incremental Rebuild**:
   - Rebuilt `systemimage` incrementally (~9 minutes) into `LINEAGE_VERSION=21.0-20261130-UNOFFICIAL-arm64_bvN` (`AP2A.240905.003`), transferred via `xz -T0 -3` + `rsync`, and repacked `dist/super_lineage21.img`.

### Step 8.3: Final Release Artifacts & 6/6 Offline Verification (`dist/SHA256SUMS`)
```text
68e4757f5da7da3b45f7d1d28e9f3314968e414b9d5d1f95e7cb7cb7d5b26b1f  lineage-21.0-mechen-h10-arm64-bvN.img
f2f8e86ff804ec03806e03a73b9f0a56ce01256b76b5e7fc24d5b5a410db0c09  vbmeta_disabled.img
f2f8e86ff804ec03806e03a73b9f0a56ce01256b76b5e7fc24d5b5a410db0c09  vbmeta_system_disabled.img
04cc33d9a3533bb2c6bdfd720ab13a5983dea46d6a432c89e8fa4da20ccea282  super_lineage21.img
```

| Check | Result | Details |
| :--- | :---: | :--- |
| 1. `e2fsck -fn` | **PASS** | Valid ext4 (`8,232/8,512` files, `582,457/590,667` blocks), `0` errors |
| 2. `debugfs` inspection | **PASS** | `SDK=34`, `RELEASE=14`, `21.0-20261130-UNOFFICIAL-arm64_bvN`, VNDK v31 apex, `treble-overlay-mechen-h10.apk`, `Generic.kl` keys `100/103/108` |
| 3. `super` budget | **PASS** | `system_a` (`2,458,247,168 B`) + `vendor_a` (`368,828,416 B`) = `2,827,075,584 B` (`2,047 MiB` headroom) |
| 4. `avbtool info_image` | **PASS** | `Flags: 3` (AVB verification + dm-verity disabled) |
| 5. `simg2img` + `lpdump` | **PASS** | `Metadata 10.2`, `virtual_ab_device`, 3 slots, `main_a`/`main_b` `4,974,444,544 B`, `system_a` + `vendor_a` only |
| 6. Android 14 `secilc` merge | **PASS** | Compiled `1.1M` `merged_sepolicy` against stock `vendor_a` (`31.0`) with **0 errors** |

### Step 8.4: Live Hardware Verification (`lineage-21.0`)
Flashed via LK bootloader `fastboot` (`vbmeta_a`, `vbmeta_system_a`, `super` in `105.1s`, clean `userdata.img`, `erase md_udc`, `erase metadata`, `reboot`).
> **Timing Quirk**: First boot of Android 14 on fresh `userdata` takes ~**2m 51s** (`171s`) from Preloader disconnect before USB ADB (`0e8d:201c`) enumerates.

| Subsystem | Status | Live Verification Notes |
| :--- | :---: | :--- |
| **OS & Stability** | **WORKING** | `sys.boot_completed=1`, Android `14` (`SDK 34`), `21.0-20261130-UNOFFICIAL-arm64_bvN`, **`0` crashes** in `logcat -b crash` |
| **Display & Overlay** | **WORKING** | `480×800 @ 210 dpi`, `me.phh.treble.overlay.mechen.h10` `STATE_ENABLED`, **`0` `idmap` warnings** |
| **Bluetooth & LDAC** | **WORKING** | `enabled: true`, `state: ON` (`00:00:46:00:00:01`), toggle `disable`/`enable` tested, **`Bluetooth crashed 0 times`**, A2DP & **LDAC** audio verified |
| **Wi-Fi (2.4 & 5 GHz)** | **WORKING** | `wlan0` UP, live scan returned both `2.4 GHz` (`2412`/`2437 MHz`) and `5 GHz` (`5260`/`5745 MHz`) APs |
| **Audio HAL, Jack & USB DAC** | **WORKING** | MTK `audio@7.0`, `48000 Hz`, `AUDIO_FORMAT_PCM_32_BIT`, 2ch, `mt63xx-accdet Headset`, external **USB-C DAC** verified |
| **Input & Physical Buttons** | **WORKING** | `mtk-kpd`, `mtk-pmic-keys`, `mtk-tpd` (Power, Vol+/-; no physical media keys on H10 hardware; stock `Generic.kl` `100`/`103`/`108` carryover preserved) |
| **eBPF & Networking** | **WORKING** | `/sys/fs/bpf` populated cleanly (`loader/`, `map_gpuMem_*`, `map_timeInState_*`) |
| **Battery & Backlight** | **WORKING** | `100%`, `4186 mV`, `24.8°C`, AC/USB charging, manual `lcd-backlight` (`14/255`) |
| **Sensors & Auto-Brightness** | **PARTIAL** | MTK `ACCELEROMETER` active; `LIGHT`/`PROXIMITY` are registered by stock MTK HAL but H10 lacks a working ambient light sensor (auto-brightness does not work) |
| **Storage, microSD & SELinux** | **WORKING** | Kernel `4.19.191`, `Permissive`, `/data` mounted cleanly (`2.3G` free), **microSD card** verified |

---

## 9. LineageOS 22.2 (Android 15 QPR2) & MECHEN H10 Hardware Polish

On branch `lineage-22`, the build pipeline was upgraded to **LineageOS 22.2 (Android 15 QPR2 / API 35, `BP1A.250505.005`)** while folding in a comprehensive set of real-world hardware corrections and DAP polish fixes discovered during live testing on LineageOS 21.

### Step 9.1: Upstream TrebleDroid Transition (`MisterZtr/LineageOS_gsi`)
- `AndyCGYan` discontinued full TrebleDroid (`-td`) branches after `lineage-21-td` (retaining only `lineage-22-light`), whereas **`MisterZtr/LineageOS_gsi`** and **`MisterZtr/treble_manifest`** (`lineage-22.2`) actively maintain full Android 15 TrebleDroid builds, including:
  - Native **Vanilla + EXT4** target **`lineage_arm64_bvN4-bp1a-userdebug`** (avoiding EROFS and avoiding the Vulkan/MDP overrides in `bvNE`).
  - Full Android 15 kernel `4.19` / `bpfloader` / `Connectivity` / `netd` / `DnsResolver` / `external/selinux` (`fuseblk`, `iso9660`, `udf`) / `vndk` compatibility patches.
- Created [`scripts/remote_build_lineage22.sh`](../scripts/remote_build_lineage22.sh):
  - Strips the unused GitLab `vendor/gapps` project from `.repo/local_manifests/manifest.xml` (saving multi-GB download/storage for Vanilla builds).
  - Implements smart missing-project resume during `repo sync` retries (fetching only unfetched project directories at `-j1` followed by `repo sync -l -j8`) so anonymous GitHub rate limits are not wasted re-checking already-fetched repos.
  - Applied all TrebleDroid + LineageOS 22.2 personal patches with **0 conflicts**.
  - Proactively patched Android 15's `packages/modules/Bluetooth/system/gd/hci/controller.cc:513` (which still had the same unvalidated `CommandCompleteView` bug on MediaTek `connac1x`) using Android 15's `log::error("invalid command complete view")`, alongside `system/core/init/selinux.cpp:436` (`PLOG(ERROR)`) and `WITH_ADB_INSECURE` (`ro.adb.secure=0`).

### Step 9.2: Real-World MECHEN H10 Hardware Audit & Bespoke DAP Polish
Live testing on LineageOS 21 revealed several smartphone artifacts inherited from stock `vendor_a`'s generic MediaTek `k62v1_64_bsp` BSP. All were audited against stock `vendor_a` and fixed cleanly for LineageOS 22.2:

1. **Device Identity (`unknown TrebleDroid vanilla` → `MECHEN H10`)**:
   - Patched `device/phh/treble/lineage_arm64_bvN4.mk` (`PRODUCT_BRAND := MECHEN`, `PRODUCT_MANUFACTURER := MECHEN`, `PRODUCT_MODEL := MECHEN H10`, `PRODUCT_SYSTEM_BRAND := MECHEN`, `PRODUCT_SYSTEM_MANUFACTURER := MECHEN`, `PRODUCT_SYSTEM_MODEL := MECHEN H10`, `PRODUCT_SYSTEM_NAME := m404`).
   - Added [`overlay/mechen-h10/system.prop`](../overlay/mechen-h10/system.prop) via `TARGET_SYSTEM_PROP` for `ro.product.marketname=MECHEN H10` and `bluetooth.device.default_name=MECHEN H10` (note: placing space-containing values directly in `PRODUCT_SYSTEM_DEFAULT_PROPERTIES` causes GNU Make to split on whitespace — a separate `.prop` file preserves `"MECHEN H10"` intact).
2. **Wi-Fi-Only DAP (Remove Phantom SIM & Emergency Calling UI)**:
   - Stock `vendor_a/etc/permissions/` ships `android.hardware.telephony.gsm.xml` and `android.hardware.telephony.ims.xml` despite no physical SIM slot or cellular modem.
   - Created [`overlay/mechen-h10/permissions/mechen_h10_wifi_only.xml`](../overlay/mechen-h10/permissions/mechen_h10_wifi_only.xml) installed to `/system/product/etc/permissions/` using AOSP `SystemConfig.java`'s `<unavailable-feature>` override to strip `android.hardware.telephony`, `telephony.gsm`, and `telephony.ims`.
   - Set `config_voice_capable=false`, `config_sms_capable=false`, `config_mobile_data_capable=false`, and `config_enable_emergency_call_while_sim_locked=false` in [`overlay/mechen-h10/res/values/config.xml`](../overlay/mechen-h10/res/values/config.xml), plus `ro.radio.noril=yes` and `ro.telephony.disable-call=true` in [`overlay/mechen-h10/mechen_h10.mk`](../overlay/mechen-h10/mechen_h10.mk).
3. **No Ambient Light / Proximity Sensor (Remove Non-Functional Auto-Brightness)**:
   - Stock `vendor_a` ships `android.hardware.sensor.light.xml`, `android.hardware.sensor.proximity.xml`, and `vendor_FrameworkResOverlayExt.apk` (`config_automatic_brightness_available=true`) despite no physical ALS on the H10.
   - Stripped `android.hardware.sensor.light` and `android.hardware.sensor.proximity` via `<unavailable-feature>` and set `config_automatic_brightness_available=false` in `overlay/mechen-h10/res/values/config.xml`.
4. **No Camera or Flash LED (Remove Camera App & Flashlight QS Tile)**:
   - Stock `vendor_a/etc/permissions/android.hardware.camera.xml` declares 9 camera/flash features. Stripped all 9 (`camera`, `camera.any`, `camera.front`, `camera.autofocus`, `camera.flash`, `camera.level.full`, `camera.capability.*`) via `<unavailable-feature>` (which also hides the Quick Settings Flashlight tile), and set `PRODUCT_NO_CAMERA := true` in `lineage_arm64_bvN4.mk` (natively excluding `Aperture`).
5. **No Notification / Battery LED**:
   - Set `config_intrusiveNotificationLed=false` in `overlay/mechen-h10/res/values/config.xml` and patched `lineage-sdk/lineage/res/res/values/config.xml` `config_deviceLightCapabilities` from `8` → `0`.
6. **No Vibration Motor (Hide Vibration & Haptics Settings)**:
   - Stock `vendor_a` starts `android.hardware.vibrator-service.mediatek` even with no haptic motor. Patched `frameworks/base/services/core/java/com/android/server/vibrator/VibratorManagerService.java` to honor `ro.hardware.vibrator.disabled=true` (setting `vibratorIds = null` instead of calling `mNativeWrapper.getVibratorIds()`, so `Vibrator.hasVibrator()` returns `false` everywhere with zero HAL stall).
7. **Battery Design Capacity Bug (`294 mAh` → `2,940 mAh`)**:
   - Live sysfs inspection on the H10 caught a `10×` typo in MediaTek's stock MT6357 kernel fuel-gauge driver:
     - `/sys/class/power_supply/battery/charge_full` = `2946000` µAh (`2,946 mAh`, matching `Charge counter = 2857620` µAh at `98%`)
     - `/sys/class/power_supply/battery/charge_full_design` = `294000` µAh (`294 mAh` — missing a trailing zero!)
   - Patched `frameworks/base/services/core/java/com/android/server/BatteryService.java` to honor `ro.battery.design_capacity_uah=2940000` (`2,940 mAh`).
8. **Bluetooth & Wi-Fi MAC Address Findings**:
   - Confirmed `/mnt/vendor/nvdata` is mounted cleanly and `nvram_daemon` / `nvram-hidl-1-1` succeed (`ProtectDataFile Check Success!!`).
   - Bluetooth `00:00:46:00:00:01` is MediaTek `libbluetooth_mtk.so`'s default placeholder when factory `/mnt/vendor/nvdata/APCFG/APRDEB/BT_Addr` is unprogrammed (still pairs & streams LDAC cleanly; a unique locally-administered unicast MAC can optionally be written to a backed-up `BT_Addr` after flashing).
   - Wi-Fi `36:72:...` / `ea:68:...` (locally-administered bit `0x02` set) is Android's built-in per-network MAC randomization (configurable per network via *"Use device MAC"*).

### Step 9.3: Compilation, Packaging & 6/6 Offline Verification
- **Build Timings (`root@192.168.106.9`, 32 cores, `180 GiB` RAM `tmpfs` `/mnt/lineage-out`, peak `87 GiB`)**:
  - Initial clean build (`184,649` targets): `2h 46m 03s`
  - Polish rebuild (`services.jar` + `lineage-sdk`, `3,810` targets): `23m 57s`
  - Final `system.prop` repack (`572` targets): `7m 33s`
- **Final Release Artifacts (`dist/SHA256SUMS`)**:
  ```text
  368e2c8a32547e749957667aeee01721b817636ff2f85f8392b1acf33a5611a4  lineage-22.2-mechen-h10-arm64-bvN4.img
  f2f8e86ff804ec03806e03a73b9f0a56ce01256b76b5e7fc24d5b5a410db0c09  vbmeta_disabled.img
  f2f8e86ff804ec03806e03a73b9f0a56ce01256b76b5e7fc24d5b5a410db0c09  vbmeta_system_disabled.img
  5b964365abccd3bc18f3eba49860abf954ef753ed590a3d5693dc30850b28444  super_lineage22.img
  ```

| Check | Result | Details |
| :--- | :---: | :--- |
| 1. `e2fsck -fn` | **PASS** | Valid ext4 (`8,641/8,960` files, `622,489/630,697` blocks), `0` errors |
| 2. `debugfs` inspection | **PASS** | `SDK=35`, `RELEASE=15`, `22.2-20261130-VANILLA-EXT4-GSI`, `MECHEN H10`, `bluetooth.device.default_name=MECHEN H10`, `ro.adb.secure=0`, `ro.radio.noril=yes`, `ro.hardware.vibrator.disabled=true`, `ro.battery.design_capacity_uah=2940000`, VNDK v31 apex, `treble-overlay-mechen-h10.apk`, `mechen_h10_wifi_only.xml`, `Aperture` absent, `Generic.kl` parity |
| 3. `super` budget | **PASS** | `system_a` (`2,624,835,584 B`) + `vendor_a` (`368,828,416 B`) = `2,993,664,000 B` (`1,889 MiB` headroom) |
| 4. `avbtool info_image` | **PASS** | `Flags: 3` (AVB verification + dm-verity disabled) |
| 5. `simg2img` + `lpdump` | **PASS** | `Metadata 10.2`, `virtual_ab_device`, 3 slots, `main_a`/`main_b` `4,974,444,544 B`, `system_a` + `vendor_a` only |
| 6. Android 15 `secilc` merge | **PASS** | Compiled `1.2M` `merged_sepolicy` against stock `vendor_a` (`31.0`) with **0 errors** |

### Step 9.4: Live Hardware Verification (`lineage-22.2`)
Flashed via LK bootloader `fastboot` (`vbmeta_a`, `vbmeta_system_a`, `super_lineage22.img` in `112.0s`, clean `userdata.img`, `erase md_udc`, `erase metadata`, `reboot`). First boot reached ADB in **`2m 40s`** and completed to `sys.boot_completed=1` on the first try!

| Subsystem | Status | Live Android 15 Verification Notes |
| :--- | :---: | :--- |
| **OS & Stability** | **WORKING** | `sys.boot_completed=1`, Android `15` (`SDK 35`), `22.2-20261130-VANILLA-EXT4-GSI`, **`0` crashes** in `logcat -b crash` |
| **Bluetooth** | **WORKING** | `enabled: true`, `state: ON`, `name: MECHEN H10`, **`Bluetooth crashed 0 times`** (proactive `controller.cc:513` fix verified) |
| **Wi-Fi (5 & 2.4 GHz)** | **WORKING** | `wlan0` UP, live `5220`/`5640 MHz` AP scan verified |
| **MECHEN H10 RRO Overlay** | **WORKING** | `me.phh.treble.overlay.mechen.h10` `STATE_ENABLED`, **`0` `idmap` warnings** |
| **Battery Design Capacity** | **WORKING** | `dumpsys battery` reports **`Design capacity: 2940000`** (`2,940 mAh`, matching `Charge counter: 2857620` at `98%`) |
| **Vibrator Cleanup** | **WORKING** | `dumpsys vibrator_manager` reports `Vibrators: (empty)`, `isVibratorControllerRegistered = false` |
| **Camera / Flashlight / ALS** | **WORKING** | `Aperture` absent; all 9 `camera*`/`.flash`, `sensor.light`, `sensor.proximity`, `telephony`, `telephony.gsm`, `telephony.ims` stripped |
| **Audio HAL & eBPF** | **WORKING** | MTK `audio@7.0` `48000 Hz` `AUDIO_FORMAT_PCM_32_BIT`; `/sys/fs/bpf` populated (`loader`, `map_gpuMem_*`, `map_timeInState_*`) |
| **Sensors** | **WORKING** | MTK `ACCELEROMETER` active (`dumpsys sensorservice`) |

> **Notes for LineageOS 23.2**:
> - TrebleDroid's `rw-system.sh` copies `ro.product.vendor.model=k62v1_64_bsp` over `ro.product.system.model` at boot (`ro.product.marketname=MECHEN H10` and `bluetooth.device.default_name=MECHEN H10` stay intact).
> - Android 15 exposes 5 granular telephony sub-features (`telephony.calling`, `telephony.data`, `telephony.messaging`, `telephony.radio.access`, `telephony.subscription`) that can also be added to `mechen_h10_wifi_only.xml` in `lineage-23.2`.

---

## 10. LineageOS 23.2 (Android 16 QPR2) — RAM-Only Build & Bluetooth HCI Fix

On branch `lineage-23`, the pipeline was upgraded to **LineageOS 23.2 (Android 16 QPR2 / API 36.1, `BP4A.251205.006`)** using `MisterZtr/LineageOS_gsi` (`lineage-23.2`) + `trebledroid-staging` and compiled **100% in RAM** on `root@192.168.106.9`.

### Step 10.1: RAM-Only Build Architecture & Android 16 Quirks Solved
- **RAM Seeding**: Mounted a `200 GiB` `tmpfs` at `/mnt/lineage-ram-src`, seeded it with `43 GiB` from `/mnt/lineage-src/lineage-22/.repo`, and switched branches in-place (`repo init -b lineage-23.2`). Sync completed in 2 attempts (`148 GiB / 200 GiB` in RAM) — drastically faster than HDD syncing.
- **Android 16 Soong `OUT_DIR` Quirk**: Android 16 Soong rejects absolute `OUT_DIR` paths outside `$TOP` (`platform_testing/Android.bp:728: Path is outside directory`). Solved by mounting `/mnt/lineage-out` (`180 GiB` `tmpfs`) directly at `/build/out` and exporting relative `OUT_DIR=out`.
- **Android 16 Patches & Dedicated DAP Cleanup ([`scripts/remote_build_lineage23.sh`](../scripts/remote_build_lineage23.sh))**:
  - Applied `trebledroid`, `trebledroid-staging` (`NetBpfLoad`, `bpfloader`, `StripXpermsCil`, `plat_sepolicy_genfs_202404.cil`, `sdcardfs`, `vndk`), and `personal` patches (~160+ patches; only one unrelated Goodix fingerprint sysfs guard did not apply).
  - Carried forward all baseline MECHEN H10 fixes (`Generic.kl` `100`/`103`/`108`, `genfscon fuseblk` removal, `system/core/init/selinux.cpp` `PLOG(ERROR)`, `BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE := ext4`, `config_deviceLightCapabilities=0`, `VibratorManagerService.java`, `BatteryService.java`, and `WITH_ADB_INSECURE` `ro.adb.secure=0`).
  - Switched `vendor/hardware_overlay/TrebleApp/Android.mk` back to prebuilt `app.apk` (avoiding a separate Gradle/Java 17 build).
  - Updated Bluetooth `connac1x` guard for Android 16's renamed `packages/modules/Bluetooth/system/gd/hci/controller_impl.cc:515`.
  - Added Android 16 Bluetooth HCI `UNKNOWN_HCI_COMMAND` fix in `packages/modules/Bluetooth/system/gd/hci/hci_layer.cc` (step `# 4a.`, see Step 10.3 below).
  - Added Android 15/16's 5 granular `telephony.*` `<unavailable-feature>` entries to [`overlay/mechen-h10/permissions/mechen_h10_wifi_only.xml`](../overlay/mechen-h10/permissions/mechen_h10_wifi_only.xml).
  - Appended a `k62v1_64_bsp` override to `device/phh/treble/rw-system.sh` so `MECHEN` / `MECHEN H10` survives boot-time vendor property copying.
  - Stripped non-DAP apps (`Dialer`, `Contacts`, `Etar`, `Messaging`/`messaging`, and `Aperture` via `PRODUCT_NO_CAMERA := true`).

### Step 10.2: Initial Compilation (`23.2-20261130`)
- **Build Timing**: Compiled `lineage_arm64_bvN4-bp4a-userdebug` (`197,623 / 197,623` targets, cold Clang toolchain `ccache`) in `3h 25m 18s` (peaked at `83 GiB / 180 GiB` RAM `tmpfs` `/mnt/lineage-out`).
- **Initial Artifacts (`23.2-20261130-VANILLA-EXT4-GSI`)**:
  - `lineage-23.2-mechen-h10-arm64-bvN4.img`: `ff1b25d09e1d3a4af0610379c6356498618f08e837158e22a5638ec1409e3246` (`1,820 MiB` `super` headroom; `e2fsck`, `avbtool`, `lpdump`, and Android 16 `secilc` merge `1.2M` `merged_sepolicy` all passed with `0` errors).
  - `super_lineage23.img`: `26625568e1e6232860420a01560d22db4a786e0ed7c5efacd92945e2daea4fcb`.
- Flashed and booted cleanly on the MECHEN H10, with one issue: Bluetooth remained stuck on "Turning on" (and lowercase `messaging` was still present in the initial `20261130` image).

### Step 10.3: Live ADB Triage & Android 16 Bluetooth HCI Fix (`hci_layer.cc`)
Live ADB triage on the MECHEN H10 running `23.2-20261130-VANILLA-EXT4-GSI` confirmed **0 crashes across the entire OS** except `com.android.bluetooth`, which hit `8/8` `SIGABRT` crash-loops (leaving the Quick Settings Bluetooth tile permanently stuck on *"Turning on"*):

```text
W bluetooth: system/gd/hci/hci_layer.cc:221 on_command_status: Received UNEXPECTED command status:UNKNOWN_HCI_COMMAND(0x01) opcode:READ_DEFAULT_ERRONEOUS_DATA_REPORTING(0x0c5a)
F bluetooth: system/gd/hci/hci_layer.cc:280 handle_command_response: READ_DEFAULT_ERRONEOUS_DATA_REPORTING(0x0c5a) was not expecting status event
```

- **Root Cause**: MediaTek MT6762/MT6765 `connac1x` Bluetooth controller firmware does not implement standard opcode `READ_DEFAULT_ERRONEOUS_DATA_REPORTING (0x0c5a)` and responds with `CommandStatus(UNKNOWN_HCI_COMMAND)` instead of `CommandComplete`. In Android 16, `packages/modules/Bluetooth/system/gd/hci/hci_layer.cc:258` only allowed converting `CommandStatus(UNKNOWN_HCI_COMMAND)` into a synthetic `CommandComplete` event when `is_vendor_specific` was true — causing `handle_command_response()` to abort for non-vendor opcodes before our `controller_impl.cc` guard was ever reached.
- **Fix (integrated as step `# 4a.` in [`scripts/remote_build_lineage23.sh`](../scripts/remote_build_lineage23.sh))**:
  - Dropped the `is_vendor_specific &&` guard on `ErrorCode::UNKNOWN_HCI_COMMAND` in `packages/modules/Bluetooth/system/gd/hci/hci_layer.cc` (marking `bool is_vendor_specific` as `[[maybe_unused]]` to satisfy `-Werror,-Wunused-variable`), allowing standard opcodes returning `UNKNOWN_HCI_COMMAND` to fall through to the existing synthetic `CommandComplete` path (which `controller_impl.cc` already handles safely).

### Step 10.4: Incremental Rebuild (`23.2-20261201`), Packaging & Offline Verification
- **Bluetooth HCI Rebuild (`lineage23-build-btfix`)**: Compiled `23.2-20261201-VANILLA-EXT4-GSI` (`23,592 / 23,592` targets in **`38m 46s`**), incorporating both the `hci_layer.cc` Bluetooth fix and the lowercase `messaging` package removal (`83a3164954132ccc632bcaf2ce5628355e9d45a43c0a67eeeb59322975ddc712` / `4bab25813e40cba89d6810c88e270225723b6668b6d2798400f74f201a2a11ca`, `1,833 MiB` `super` headroom; `libbluetooth_jni.so` updated from `9cdcfc2f...` to `884954fc...`).
- **Final v1.0 Release Rebuild (`lineage23-build-v1`)**:
  - Bundled **Droid-ify `v0.7.8`** (`com.looker.droidify`, prebuilt in `overlay/mechen-h10/prebuilts/Droidify/`, installed to `/system/product/app/Droidify/Droidify.apk`).
  - Built and bundled **MechenUpdater** (`one.knijn.mechenupdater`, v1.0.0, Material You app in [`apps/MechenUpdater/`](../apps/MechenUpdater/), installed to `/system/system_ext/priv-app/MechenUpdater/MechenUpdater.apk` with `privapp-permissions-mechen-updater.xml` at `/system/system_ext/etc/permissions/`).
  - Compressed all `super_lineage{20,21,22,23}.img` and raw system images to `.img.xz` (`< 1 GiB` each to comply with GitHub Releases' `2 GiB` per-file upload limit), plus `lineage-23.2-mechen-h10-arm64-bvN4.img.gz` (`1.2 GiB`) for zero-risk `MechenUpdater` DSU testing.
- **Final v1.0 Release Artifacts (`dist/SHA256SUMS` & Compressed Archives)**:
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
- **Offline Verification (6/6 Core Checks + 47/47 Edge-Case QA)**:
  - `e2fsck -fn`: **PASS** — `2.6 GiB` (`2,702,639,104` B) valid ext4, **`0` errors**.
  - `debugfs`: **PASS** — `SDK=36` (`SDK_FULL=36.1`, `RELEASE=16`, `BP4A.251205.006`), `MECHEN H10`, `VNDK 31`, `treble-overlay-mechen-h10.apk`, `mechen_h10_wifi_only.xml`, `Generic.kl` parity, `Droidify` (`/system/product/app/Droidify`), and `MechenUpdater` (`/system/system_ext/priv-app/MechenUpdater`); **`Aperture`, `Dialer`, `Contacts`, `Etar`, and `messaging` all confirmed absent**.
  - `super` budget: **PASS** — `system_a` (`2,702,639,104` B) + `vendor_a` (`368,828,416` B) = `3,071,467,520` B <= `4,974,444,544` B (**`1,814 MiB` headroom**); `super_lineage23.img` is `2.8 GiB` sparse (`3,001,340,692` B).
  - `avbtool` (`Flags: 3`) & `lpdump`: **PASS** — exact stock geometry (`system_a` + `vendor_a` only).
  - Android 16 `secilc` merge against stock Android 12 `vendor_a` (`31.0`): **PASS** (`0` errors).
  - [`scripts/test_edgecases_offline.sh`](../scripts/test_edgecases_offline.sh): **47/47 PASSED** (`0` failed, `0` warnings) — deep edge-case validation of kernel `4.19.191` ext4 features on both `system.img` and `com.android.bt.capex` `apex_payload.img`, `libbluetooth_jni.so` HIDL 1.1 + `controller_impl.cc` guard, property/identity truncation (`rw-system.sh` + `build.prop`), 15 DAP unavailable-feature declarations, 6 app root exclusions, SELinux `31.0.cil` mappings, `super` geometry, `vbmeta` flags, and `SHA256SUMS`.

### Step 10.5: Live Hardware Verification (`23.2-20261201-VANILLA-EXT4-GSI`) & QA Script
- **Upgrade Quirk (`23.2-20261130` → `23.2-20261201`)**: Dirty-flashing `23.2-20261201-VANILLA-EXT4-GSI` over `23.2-20261130` triggered Android RescueParty and required a Factory Data Reset (`userdata` wipe).
- **Live Result**: After the Factory Data Reset, `23.2-20261201-VANILLA-EXT4-GSI` booted cleanly on the MECHEN H10 and **Bluetooth is live-verified working** (`hci_layer.cc` `UNKNOWN_HCI_COMMAND` + `controller_impl.cc` patches resolved the `connac1x` crash-loop).
- **Live Regression Script**: Added [`scripts/test_live_device.sh`](../scripts/test_live_device.sh) to run automated post-flash ADB verification across boot completion, tombstones/`logcat -b crash`/`am_crash`, live Bluetooth toggle & HCI checks, identity & DAP properties, excluded hardware features/apps, SELinux, vendor HALs, and NVRAM/NVDATA mounts.
