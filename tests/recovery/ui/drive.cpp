#include <dlfcn.h>
#include <cassert>
#include <cstdio>
#include <map>
#include <thread>
#include <atomic>
#include <linux/input.h>
#include <android-base/properties.h>
#include "recovery_ui/device.h"
#include "recovery_ui/screen_ui.h"
#include "minui/minui.h"
extern "C" { GRSurface* fake_front(); void raw(int,int,int); void drain(); extern unsigned flips; }
static Device* dev; static ScreenRecoveryUI* ui; static std::string outdir;
// input core model for slot 0
static int kx=0,ky=0,tid=100;
static void abs_(int code,int v,int& old){ if(v!=old){old=v;raw(EV_ABS,code,v);} }
static void down(int x,int y){ raw(EV_ABS,ABS_MT_TRACKING_ID,tid++); abs_(ABS_MT_POSITION_X,x,kx); abs_(ABS_MT_POSITION_Y,y,ky); raw(EV_KEY,BTN_TOUCH,1); raw(EV_SYN,SYN_REPORT,0);}
static void up(){ raw(EV_ABS,ABS_MT_TRACKING_ID,-1); raw(EV_KEY,BTN_TOUCH,0); raw(EV_SYN,SYN_REPORT,0);}
static int rot; // degrees
static void tapPx(int x,int y){ int u,v; switch(rot){case 90:u=1599-y;v=x;break;case 270:u=y;v=2559-x;break;case 180:u=1599-x;v=2559-y;break;default:u=x;v=y;} down(u,v);up();drain();usleep(150000);}
static void key(int k){raw(EV_KEY,k,1);raw(EV_SYN,0,0);raw(EV_KEY,k,0);raw(EV_SYN,0,0);drain();usleep(120000);}
static uint64_t hash(){auto*s=fake_front();uint64_t h=1469598103934665603ull;auto*p=(uint32_t*)s->data();for(size_t i=0;i<1600u*2560;i++)h=(h^p[i])*1099511628211ull;return h;}
static void shot(const char*n){auto*s=fake_front();FILE*f=fopen((outdir+"/"+n+".rgba").c_str(),"wb");fwrite(s->data(),4,1600*2560,f);fclose(f);}
static std::atomic<int> result{-999}; static std::thread th;
static void menu(){result=-999;th=std::thread([]{size_t r=ui->ShowMenu({},dev->GetMenuItems(),0,false,[](int k,bool v){return dev->HandleMenuKey(k,v);});result=int(r);});usleep(250000);}
static int fin(){th.join();return result;}
#define T(name,cond) do{bool ok_=(cond);printf("%s %s\n",ok_?"PASS":"FAIL",name);}while(0)
int main(int c,char**v){ assert(c>=5); setvbuf(stdout,0,_IOLBF,0); outdir=v[2]; rot=atoi(v[3]); std::string mode=v[4];
 android::base::SetProperty("ro.minui.default_rotation",rot==90?"ROTATION_RIGHT":rot==270?"ROTATION_LEFT":rot==180?"ROTATION_DOWN":"ROTATION_NONE");
 android::base::SetProperty("ro.minui.pixel_format","RGBX_8888");

 void*h=dlopen(v[1],RTLD_NOW); if(!h){printf("dlopen %s\n",dlerror());return 1;}
 auto mk=(Device*(*)())dlsym(h,"make_device"); assert(mk); dev=mk(); ui=(ScreenRecoveryUI*)dev->GetUI();
 T("Init",ui->Init("en-US")); dev->RemoveMenuItemForAction(Device::ENTER_RESCUE); dev->RemoveMenuItemForAction(Device::WIPE_CACHE);
#include "cases.inc"
 fflush(stdout); _exit(0);
}
