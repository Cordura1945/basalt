#pragma once
#include <errno.h>
#include <string.h>
#include <iostream>
#include <sstream>
#include <string>
namespace android::base {
struct LogLine {
    std::ostringstream s;
    std::string suffix;
    ~LogLine() { std::cerr << "    log: " << s.str() << suffix << "\n"; }
};
inline void InitLogging(char**) {}
}  // namespace android::base
#define LOG(severity) (::android::base::LogLine{}.s << #severity " ")
#define PLOG(severity) \
    (::android::base::LogLine{{}, std::string(": ") + strerror(errno)}.s << #severity " ")
