# Included at the end of device/xiaomi/nabu/BoardConfig.mk. The file can't be called
# BoardConfig.mk, the build system allows only one of these for each device.
BASALT_PATH := device/basalt/nabu

# Qualcomm HAL variant and display settings. LineageOS includes this from vendor/lineage.
include hardware/qcom-caf/common/BoardConfigQcom.mk

# Kernel, built from source by scripts/build-kernel.sh
TARGET_KERNEL_VERSION := 4.14
BASALT_KERNEL_PATH := device/basalt/nabu-kernel
BOARD_PREBUILT_DTBIMAGE_DIR := $(BASALT_KERNEL_PATH)/dtb
BOARD_PREBUILT_DTBOIMAGE := $(BASALT_KERNEL_PATH)/dtbo.img

# Xiaomi's bootloader has one area for kernel, ramdisk and device tree. With LZ4 the ramdisk doesn't fit
# next to this kernel, see tools/check_boot_space.py.
BOARD_RAMDISK_USE_LZ4 := false

# SELinux
BOARD_VENDOR_SEPOLICY_DIRS += $(BASALT_PATH)/sepolicy/vendor

# Read by script/generate-release.sh
TARGET_GENERATE_RELEASE_ENV_FILE := $(BASALT_PATH)/env-for-generate-release.sh
