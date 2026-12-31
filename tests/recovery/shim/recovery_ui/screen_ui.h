// SPDX-License-Identifier: Apache-2.0
#pragma once
#include "device.h"
#include <functional>
#include <mutex>
#include <linux/input.h>
#include <deque>
#include <cstdarg>
#include <cassert>
class RecoveryUI {
 public:
  using Items=std::vector<std::string>;
  using Handler=std::function<int(int,bool)>;
  enum class KeyError:int {TIMED_OUT=-1,INTERRUPTED=-2};
  virtual ~RecoveryUI()=default;
  virtual size_t ShowMenu(const Items&,const Items&,size_t,bool,const Handler&)=0;
  bool IsTextVisible() {return show_text;}
  bool WasTextEverVisible(){return show_text;}
  bool IsKeyInterrupted(){return interrupted;}
  void FlushKeys(){}
  using Feed=std::function<int(int,const input_event&)>;
  std::deque<std::function<int(const Feed&)>> events;
  int WaitKey() {
    if (!events.empty()) {
      auto cb=events.front();events.pop_front();return cb(touch_filter_);
    }
    assert(!keys.empty());
    auto k=keys.front();keys.pop_front();return k;
  }
  std::deque<int> keys;
  bool show_text=true,interrupted=false;
  unsigned delegated=0;
 protected:
  std::function<int(int,const input_event&)> touch_filter_;
  bool touch_screen_allowed_=false;
};
class ScreenRecoveryUI:public RecoveryUI{
 public:
  size_t ShowMenu(const Items&,const Items&,size_t pos,bool,const Handler&) override {
    ++delegated;
    return pos;
  }
 protected:
  std::mutex updateMutex;
  virtual void draw_screen_locked(){}
  virtual void PrintV(const char*,bool,va_list){}
  // For tests, in the real class Print and PrintOnScreenOnly are public.
 public:
  void print(bool out,const char* fmt,...) { va_list a;va_start(a,fmt);PrintV(fmt,out,a);va_end(a); }
 protected:
  void update_screen_locked(){draw_screen_locked();}
};
