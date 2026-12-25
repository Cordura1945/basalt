#pragma once
#include <utils/Errors.h>
#include <string>
#include <vector>
#include "KeyBuffer.h"
namespace android::vold {
bool pathExists(const std::string& path);
bool IsSameFile(const std::string& a, const std::string& b);
bool FsyncDirectory(const std::string& dir);
bool FsyncParentDirectory(const std::string& path);
bool writeStringToFile(const std::string& payload, const std::string& filename);
status_t ForkExecvp(const std::vector<std::string>& args);
}  // namespace android::vold
