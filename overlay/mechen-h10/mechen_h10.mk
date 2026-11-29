# MECHEN H10 (MT6762/MT6765 k62v1_64_bsp) product customizations for TrebleDroid LineageOS 20

# Include MECHEN H10 framework RRO overlay
PRODUCT_PACKAGES += \
    treble-overlay-mechen-h10

# MECHEN H10 audio/USB/UI properties preserved from stock system_a/system/build.prop
PRODUCT_SYSTEM_DEFAULT_PROPERTIES += \
    qemu.hw.mainkeys=0 \
    ro.audio.usb.period_us=16000 \
    persist.sys.fuse.passthrough.enable=true
