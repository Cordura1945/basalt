// Host-only, based on Android Open Source Project Device codes. Apache-2.0
#pragma once
#include <cstddef>
#include <string>
#include <vector>
class RecoveryUI;
class Device {
 public:
  static constexpr int kNoAction=-1,kHighlightUp=-2,kHighlightDown=-3,kInvokeItem=-4;
  enum BuiltinAction { NO_ACTION=0,REBOOT=1,APPLY_SDCARD=2,APPLY_ADB_SIDELOAD=4,WIPE_DATA=5,
    WIPE_CACHE=6,REBOOT_BOOTLOADER=7,SHUTDOWN=8,VIEW_RECOVERY_LOGS=9,MOUNT_SYSTEM=10,
    RUN_GRAPHICS_TEST=11,RUN_LOCALE_TEST=12,KEY_INTERRUPTED=13,ENTER_FASTBOOT=14,
    ENTER_RECOVERY=15,ENTER_RESCUE=16,REBOOT_FASTBOOT=17,REBOOT_RECOVERY=18 };
  explicit Device(RecoveryUI* ui): ui_(ui) {}
  virtual ~Device();
  virtual RecoveryUI* GetUI() {return ui_;}
  virtual const std::vector<std::string>& GetMenuItems() {return labels;}
  virtual BuiltinAction InvokeMenuItem(size_t position){return actions.at(position);}
  std::vector<BuiltinAction> actions;
  std::vector<std::string> labels;
 private: RecoveryUI* ui_;
};
extern "C" Device* make_device();
