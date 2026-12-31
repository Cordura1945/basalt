#pragma once
#include <string>
namespace android::base {
inline bool SetProperty(const std::string&, const std::string&) { return true; }
}  // namespace android::base
