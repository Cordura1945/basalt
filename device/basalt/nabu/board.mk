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

# SELinux
BOARD_VENDOR_SEPOLICY_DIRS += $(BASALT_PATH)/sepolicy/vendor

# Read by script/generate-release.sh
TARGET_GENERATE_RELEASE_ENV_FILE := $(BASALT_PATH)/env-for-generate-release.sh

# BasaltRecovery, see patches/bootable/recovery. In landscape like the start menu (BR_TURN in
# bootmenu/br_draw.h). The right edge of the panel is on top, as in the device tree of Linux for nabu
# (rotation = <90>). Also turns the picture that shows the charging battery. Not tested on the tablet.
TARGET_RECOVERY_UI_LIB := librecovery_ui_basalt
TARGET_RECOVERY_DEFAULT_ROTATION := ROTATION_RIGHT
