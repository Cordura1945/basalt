// SPDX-License-Identifier: Apache-2.0
#pragma once
#include <cstdarg>
#include <cstdio>
#include <string>
namespace android::base {
inline void StringAppendV(std::string* out,const char* fmt,va_list ap) {
  va_list copy;va_copy(copy,ap);
  std::string s(size_t(std::vsnprintf(nullptr,0,fmt,copy))+1,'\0');
  va_end(copy);
  std::vsnprintf(s.data(),s.size(),fmt,ap);s.pop_back();*out+=s;
}
}
