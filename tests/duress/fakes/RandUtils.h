#pragma once
#include <utils/Errors.h>
#include <string>
namespace android::vold {
status_t ReadRandomBytes(size_t bytes, std::string& out);
}  // namespace android::vold
