# MECHEN H10 (MT6762/MT6765 k62v1_64_bsp) product customizations for TrebleDroid LineageOS

# Include MECHEN H10 framework RRO overlay, FOSS app store (Droid-ify), and MechenUpdater
PRODUCT_PACKAGES += \
    treble-overlay-mechen-h10 \
    Droidify \
    MechenUpdater \
    privapp_whitelist_one.knijn.mechenupdater

# Strip phantom telephony & ambient light/proximity sensor features inherited from stock MTK vendor_a
PRODUCT_COPY_FILES += \
    vendor/hardware_overlay/Mechen/H10/permissions/mechen_h10_wifi_only.xml:$(TARGET_COPY_OUT_PRODUCT)/etc/permissions/mechen_h10_wifi_only.xml

# MECHEN H10 audio/USB/UI/ART/Wi-Fi-only DAP properties:
# - Stock 4.19.191 kernel has CONFIG_USERFAULTFD disabled, so disable ART UFFD GC explicitly
# - MECHEN H10 has no physical SIM slot, cellular modem, or vibration motor
# - Stock MT6357 fuel-gauge drops a trailing zero in charge_full_design (294000 vs 2946000 charge_full)
PRODUCT_SYSTEM_DEFAULT_PROPERTIES += \
    qemu.hw.mainkeys=0 \
    ro.audio.usb.period_us=16000 \
    persist.sys.fuse.passthrough.enable=true \
    ro.dalvik.vm.enable_uffd_gc=false \
    ro.radio.noril=yes \
    ro.telephony.disable-call=true \
    ro.hardware.vibrator.disabled=true \
    ro.battery.design_capacity_uah=2940000

TARGET_SYSTEM_PROP += vendor/hardware_overlay/Mechen/H10/system.prop
