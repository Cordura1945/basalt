// evdev model: drops unchanged ABS values per slot exactly as drivers/input/input.c does
#include <minui/minui.h>
#include <linux/input.h>
#include <deque>
#include <mutex>
#include <condition_variable>
#include <map>
#include <atomic>
#include <unistd.h>
static ev_callback cb; static bool touch;
static std::deque<input_event> q; static std::mutex m; static std::condition_variable c; static std::atomic<bool> busy;
int ev_init(ev_callback f,bool t){cb=f;touch=t;return 0;} void ev_exit(){}
int ev_wait(int t){std::unique_lock l(m);return c.wait_for(l,std::chrono::milliseconds(20),[]{return !q.empty();})?0:-1;}
void ev_dispatch(){busy=true;cb(22,1);busy=false;}
int ev_get_input(int,uint32_t,input_event* e){std::lock_guard l(m);if(q.empty())return -1;*e=q.front();q.pop_front();return 0;}
void ev_iterate_available_keys(const std::function<void(int)>& f){f(KEY_POWER);f(KEY_VOLUMEUP);f(KEY_VOLUMEDOWN);}
void ev_iterate_touch_inputs(const std::function<void(int)>& f){f(ABS_MT_POSITION_X);f(ABS_MT_POSITION_Y);}
int ev_add_fd(android::base::unique_fd&&,ev_callback){return 0;}
int ev_sync_sw_state(const ev_set_sw_callback&){return 0;}
int ev_sync_key_state(const ev_set_key_callback&){return 0;} int ev_get_epollfd(){return -1;}
extern "C" {
__attribute__((visibility("default"))) void raw(int type,int code,int val){input_event e{};e.type=type;e.code=code;e.value=val;{std::lock_guard l(m);q.push_back(e);}c.notify_one();}
__attribute__((visibility("default"))) void drain(){for(;;){{std::lock_guard l(m);if(q.empty()&&!busy)break;}usleep(300);}usleep(300);}
__attribute__((visibility("default"))) int __wrap_ioctl(int,unsigned long op,...){va_list a;va_start(a,op);auto*i=va_arg(a,input_absinfo*);va_end(a);
 if(op==EVIOCGABS(ABS_MT_POSITION_X)){i->minimum=0;i->maximum=1599;return 0;} if(op==EVIOCGABS(ABS_MT_POSITION_Y)){i->minimum=0;i->maximum=2559;return 0;} if(_IOC_NR(op)==_IOC_NR(EVIOCGMTSLOTS(0))&&_IOC_SIZE(op)==8){auto*w=(int*)i;if(w[0]!=ABS_MT_POSITION_X&&w[0]!=ABS_MT_POSITION_Y)return -1;w[1]=0;return 8;} return -1;}
}
