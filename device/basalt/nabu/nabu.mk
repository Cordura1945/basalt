# The product is called "nabu" because the GrapheneOS release scripts expect the product
# name and the device name to be the same.

$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/generic_system.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/handheld_system_ext.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/telephony_system_ext.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/aosp_product.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/handheld_vendor.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/large_screen_common.mk)

$(call inherit-product, device/xiaomi/nabu/device.mk)
$(call inherit-product, device/basalt/look/look.mk)
$(call inherit-product, device/basalt/apps/apps.mk)
$(call inherit-product, device/basalt/note/note.mk)
$(call inherit-product, device/basalt/weather/weather.mk)

PRODUCT_NAME := nabu
PRODUCT_DEVICE := nabu
PRODUCT_BRAND := Xiaomi
PRODUCT_MANUFACTURER := Xiaomi
PRODUCT_MODEL := 21051182G

PRODUCT_PACKAGES += \
    FrameworkResOverlayBasalt \
    init.basalt.nabu.rc

# Built from source by scripts/build-kernel.sh
ifeq ($(BASALT_BOOTMENU),true)
# The same kernel with the start menu and the UEFI for Windows, see scripts/build-bootmenu.sh
PRODUCT_COPY_FILES += \
    device/basalt/nabu-kernel/Image.bootmenu:kernel
else
PRODUCT_COPY_FILES += \
    device/basalt/nabu-kernel/Image:kernel
endif

# The directories for the mounts in the fstab have to exist in the image.
PRODUCT_COPY_FILES += \
    device/basalt/nabu/mountpoint:$(TARGET_COPY_OUT_VENDOR)/bt_firmware/mountpoint \
    device/basalt/nabu/mountpoint:$(TARGET_COPY_OUT_VENDOR)/dsp/mountpoint \
    device/basalt/nabu/mountpoint:$(TARGET_COPY_OUT_VENDOR)/firmware_mnt/mountpoint

# The kernel has no io_uring and no ublk, updates use dm-user.
PRODUCT_VENDOR_PROPERTIES += \
    ro.virtual_ab.io_uring.enabled=false
