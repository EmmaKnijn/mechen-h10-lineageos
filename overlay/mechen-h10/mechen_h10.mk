# MECHEN H10 (MT6762/MT6765 k62v1_64_bsp) product customizations for TrebleDroid LineageOS 21

# Include MECHEN H10 framework RRO overlay
PRODUCT_PACKAGES += \
    treble-overlay-mechen-h10

# MECHEN H10 audio/USB/UI/ART properties:
# - Stock 4.19.191 kernel has CONFIG_USERFAULTFD disabled, so disable ART UFFD GC explicitly
PRODUCT_SYSTEM_DEFAULT_PROPERTIES += \
    qemu.hw.mainkeys=0 \
    ro.audio.usb.period_us=16000 \
    persist.sys.fuse.passthrough.enable=true \
    ro.dalvik.vm.enable_uffd_gc=false
