#pragma once
#include <string>
namespace android::base {
bool ReadFileToString(const std::string& path, std::string* content);
bool WriteStringToFd(const std::string& content, int fd);
}  // namespace android::base
