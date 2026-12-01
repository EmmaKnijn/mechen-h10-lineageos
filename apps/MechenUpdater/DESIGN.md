# MechenUpdater — On-Device OTA & DSU Updater Design

`MechenUpdater` (`one.knijn.mechenupdater`) is a dedicated privileged Material You Android system app for the **MECHEN H10 DAP** (MediaTek MT6762/MT6765 `k62v1_64_bsp`, 4-inch display, Wi-Fi only) running TrebleDroid **LineageOS 23.2** (Android 16, SDK 36).

It checks, downloads, SHA-256 verifies, and applies builds published on GitHub Releases:
`https://github.com/EmmaKnijn/mechen-h10-lineageos/releases`

---

## 1. Hardware & Partition Geometry Constraints

Verified against `work/lpdump_stock.txt`, `scripts/package_images.sh`, and `scripts/verify_images.sh`:

| Property | Value |
| --- | --- |
| SoC / Kernel | MediaTek MT6762/MT6765, stock kernel `4.19.191` (**ext4-only**, no EROFS/F2FS) |
| `super` size | `4,976,541,696` bytes (~4.63 GiB) |
| `main_a` / `main_b` group max | `4,974,444,544` bytes (~4.63 GiB) |
| Dynamic partition metadata | Version `10.2`, `3` metadata slots, flag `virtual_ab_device` |
| `system_a` | ~2.5 GiB (journal-less ext4) |
| `vendor_a` | `368,828,416` bytes (~351.7 MiB, stock Android 12 / VNDK 31) |
| `system_b` / `vendor_b` | `0` bytes in initial repacked `super_lineage23.img` |
| Free headroom in `super` | ~1.6–1.8 GiB (`system_a + system_b` ~5.0 GiB **exceeds** `super`) |
| AVB state | `vbmeta_disabled.img` & `vbmeta_system_disabled.img` (`Flags=3`, verification + dm-verity disabled) |

### Critical Safety Invariant

> **NEVER touch `preloader`, `lk`, `tee`, `nvram`, or `nvdata`.**

Brick prevention rules enforced in design and code:
1. `MechenUpdater` never opens raw block devices (`/dev/block/*`) directly and never runs `dd` or raw flash commands.
2. All on-device installations delegate exclusively to Android's native `update_engine` (Virtual A/B) or `DynamicSystemInstallationService` (DSU).
3. OTA payloads (`payload.bin`) are restricted to the safe dynamic/AVB partition allowlist:
   - **Allowed**: `system` (required), `vendor` (required when transitioning from initial `vendor_b=0` layout), `vbmeta`, `vbmeta_system`.
   - **Strictly forbidden**: `preloader`, `lk`, `lk2`, `tee`, `tee1`, `tee2`, `nvram`, `nvdata`, `proinfo`, `protect1`, `protect2`, `seccfg`, `efuse`.
4. No installation may begin unless the downloaded artifact passes **strict SHA-256 verification** against the release's `SHA256SUMS` file.

---

## 2. Install Backend Comparison

Because `system_a` (~2.5 GiB) + `system_b` (~2.5 GiB) exceeds the 4.63 GiB `super` partition, classic full-slot A/B copying inside `super` is impossible. `MechenUpdater` supports three safe paths:

| Mechanism | Target Asset | Modifies `super`? | Rollback | `vendor_b` Requirement | Best Use Case |
| --- | --- | --- | --- | --- | --- |
| **1. Virtual A/B `update_engine`** | `payload.bin` + `payload_properties.txt` | Only after clean reboot (COW snapshots on `/data` first) | Automatic bootloader + Virtual A/B rollback on boot failure | **Important**: `vendor_b` is `0` bytes in initial `super`; `payload.bin` must include `vendor` (copied from stock `vendor_a`) and `vbmeta_b`/`vbmeta_system_b` must have AVB disabled (`Flags=3`) before switching to slot `_b`. | Primary permanent on-device OTA updates |
| **2. DSU (`DynamicSystemInstallationService`)** | `lineage-23.2-...img.gz` (or `.img`) | **No** — runs from `/data/gsi/dsu/` atop active `vendor_a`/`boot_a`/`vbmeta_a` | 1-reboot automatic rollback (or discard from notification) | **None** — reuses active slot `_a` directly | Safest zero-risk testing & `system`-only GSI updates |
| **3. Offline Fastboot Export** | `super_lineage23.img` or `lineage-23.2-...img` | No (staged to `/sdcard/Download/MechenUpdater/`) | N/A (manual PC `fastboot flash`) | None (repacked `super` includes `vendor_a`) | Fallback when `update_engine`/DSU is unavailable |

### Why Virtual A/B + DSU Together Is Ideal
- **DSU** works immediately with today's `system`-only GSI release artifacts (`lineage-23.2-YYYYMMDD-mechen-h10-arm64-bvN4.img.gz`) with **zero** risk to `super` or `vendor_a`.
- **Virtual A/B `update_engine`** provides true permanent seamless OTAs once release automation publishes `payload.bin` + `payload_properties.txt` (generated via `brillo_update_payload` / `delta_generator` containing `system` + stock `vendor`, and never any bootloader/NV partitions).

---

## 3. GitHub Releases API & Asset Naming Schema

Endpoint queried (HTTPS only):
```
GET https://api.github.com/repos/EmmaKnijn/mechen-h10-lineageos/releases
Accept: application/vnd.github+json
```

### Branch Filtering
- `DeviceInfo` reads `ro.lineage.version` (e.g. `23.2-20261201-UNOFFICIAL-treble_arm64_bvN`) and extracts the `major.minor` branch (`23.2`).
- Releases marked `draft: true` are ignored.
- Releases are matched if `tag_name` starts with `lineage-<branch>-` or contains `<branch>` (e.g. `lineage-23.2-20261201`, `v23.2-20261201`). This prevents cross-major-version upgrades (e.g., 22.x -> 23.x) from being offered automatically without manual intervention.

### Recognized Release Assets
| Role | Naming Pattern | Required? |
| --- | --- | --- |
| Checksums | `SHA256SUMS` (or `*.sha256`) | **Required** for any install |
| Virtual A/B OTA payload | `payload.bin` (or `*payload*.bin`) | Optional (enables `Install OTA`) |
| Virtual A/B properties | `payload_properties.txt` | Required alongside `payload.bin` |
| DSU system image | `lineage-<branch>-*.img.gz` / `system.img.gz` / `*.img` | Optional (enables `Test via DSU`) |
| Fastboot super image | `super_lineage<major>.img` | Optional (enables `Export for Fastboot`) |

### SHA-256 Verification Flow
1. Fetch `SHA256SUMS` (standard `sha256sum` format: `<64-hex-chars>  <filename>`).
2. Download target asset to `<app-files>/downloads/<asset>.part` with HTTP `Range` resume support and live progress reporting.
3. Compute `SHA-256` over the complete downloaded file via `java.security.MessageDigest`.
4. Compare in constant-time/case-insensitive hex against the entry in `SHA256SUMS`.
5. On mismatch or missing digest: delete `.part`, abort, and surface an explicit error. Never pass an unverified file to `UpdateEngine` or `DsuInstaller`.

---

## 4. Wiring into LineageOS 23.2 Soong Build

`MechenUpdater` uses AOSP's built-in Material You libraries (`com.google.android.material_material` + `androidx.appcompat_appcompat` in `static_libs`, `Theme.Material3.DynamicColors.DayNight.NoActionBar` + `DynamicColors.applyToActivityIfAvailable(this)`) with zero external Gradle dependencies, so it builds cleanly inside AOSP/LineageOS 23.2 via `Android.bp`.

### 1. Place the app in the LineageOS source tree
Copy or symlink `apps/MechenUpdater/` into the build tree, e.g.:
```
vendor/hardware_overlay/Mechen/H10/apps/MechenUpdater/
```
(or `packages/apps/MechenUpdater/`).

### 2. Include in `overlay/mechen-h10/mechen_h10.mk`
```makefile
PRODUCT_PACKAGES += \
    MechenUpdater \
    privapp_whitelist_one.knijn.mechenupdater
```

### 3. Privileged Permissions (`privapp-permissions-mechen-updater.xml`)
Installed to `/system/product/etc/permissions/privapp-permissions-mechen-updater.xml` via `prebuilt_etc` in `Android.bp`:
- `android.permission.ACCESS_CACHE_FILESYSTEM` (staging `payload.bin` for `update_engine`)
- `android.permission.MANAGE_DYNAMIC_SYSTEM` (launching `DynamicSystemInstallationService`)
- `android.permission.REBOOT` (rebooting after `UPDATED_NEED_REBOOT`)
- `android.permission.RECOVERY` (reserved for standard OTA lifecycle APIs)

### 4. SELinux Notes
- Because `MechenUpdater` is signed with `certificate: "platform"` and installed as a `privileged: true` app in `/product/priv-app/MechenUpdater/`, it runs in `platform_app` / `priv_app` context.
- For `android.os.UpdateEngine` (`update_engine_service`), verify `priv_app` or a dedicated `mechen_updater` domain is permitted `binder_call(..., update_engine)` and `allow ... update_engine_service:service_manager find` in `product_sepolicy.cil` if SELinux enforcing denies binding (standard `Updater` / `system_app` already has this grant via `android:sharedUserId="android.uid.system"` if desired, or via a 3-line product `.te` rule).
- Keep `secilc` merge check (`scripts/verify_images.sh` step 6) green against stock `vendor_a` (`plat_sepolicy_vers=31.0`).
