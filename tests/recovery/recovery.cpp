// SPDX-License-Identifier: Apache-2.0
#include "panel.h"
#include "touch.h"
#include "recovery_ui/screen_ui.h"
#include <minui/minui.h>
#include <algorithm>
#include <cassert>
#include <cstdio>
#include <sys/ioctl.h>
#include <cstdarg>
#include <fstream>
#include <set>
#include <string>
#include <utility>
#include <vector>
using namespace basalt;
using P=Page;
Device::~Device(){delete GetUI();}
constexpr int W=1600,H=2560;
static int angle=90;
// Fake only the touchscreen axis descriptors expected on the test input fd.
extern "C" int __wrap_ioctl(int fd, unsigned long op, ...){
  assert(fd==22);
  va_list args;
  va_start(args,op);
  input_absinfo* info=va_arg(args,input_absinfo*);
  va_end(args);
  if(op==EVIOCGABS(ABS_MT_POSITION_X)){info->minimum=-31;info->maximum=W-32;}
  else if(op==EVIOCGABS(ABS_MT_POSITION_Y)){info->minimum=100;info->maximum=H+99;}
  else return -1;
  return 0;
}
static uint32_t color;
static std::vector<uint32_t> fb(W*H);
int gr_fb_width(){return angle%180?H:W;}
int gr_fb_height(){return angle%180?W:H;}
int gr_get_rotation(){return angle/90;}
void gr_color(unsigned char r,unsigned char g,unsigned char b,unsigned char a){
  assert(a==255);color=uint32_t(r)*65536+g*256+b;
}
void gr_clear(){std::fill(fb.begin(),fb.end(),color);}
static std::pair<int,int> physical(int x,int y){
  switch(angle){
    case 90:return {W-1-y,x};
    case 180:return {W-1-x,H-1-y};
    case 270:return {y,H-1-x};
    default:return {x,y};
  }
}
static uint32_t& pixel(int x,int y){
  auto [u,v]=physical(x,y);assert(u>=0&&u<W&&v>=0&&v<H);
  return fb[v*W+u];
}
void gr_fill(int x,int y,int x1,int y1){
  for(int j=y;j<y1;++j)for(int i=x;i<x1;++i)pixel(i,j)=color;
}
void gr_texticon(int x,int y,const GRSurface* s) {
  for(int j=0;j<s->height;++j)for(int i=0;i<s->width;++i){
    int a=s->v[j*s->width+i];
    if(!a)continue;
    auto& p=pixel(x+i,y+j);
    uint32_t out=0;
    for(int k:{0,8,16})out|=(((color>>k&255)*a+(p>>k&255)*(255-a))/255)<<k;
    p=out;
  }
}
// Not a font: each character is a small box, each line is recorded.
static std::vector<std::string> written;
static const GRFont* const font=reinterpret_cast<const GRFont*>(&written);
const GRFont* gr_sys_font(){return font;}
int gr_font_size(const GRFont* f,int* x,int* y){assert(f==font);*x=18;*y=32;return 0;}
void gr_text(const GRFont* f,int x,int y,const char* s,bool){
  assert(f==font);written.push_back(s);
  for(;*s;s++,x+=18)if(*s!=' ')gr_fill(x+3,y+6,x+15,y+26);
}
static Actions base={Device::REBOOT,Device::REBOOT_BOOTLOADER,Device::ENTER_FASTBOOT,
  Device::APPLY_ADB_SIDELOAD,Device::WIPE_DATA,Device::WIPE_CACHE,Device::MOUNT_SYSTEM,
  Device::VIEW_RECOVERY_LOGS,Device::RUN_GRAPHICS_TEST,Device::RUN_LOCALE_TEST,
  Device::ENTER_RESCUE,Device::SHUTDOWN,Device::REBOOT_RECOVERY};
static const char* names[]={"home","update","boot","backup","diagnostics","maintenance","restart",
  "reset","cache","test1","test2","test3","test4","test5","done","result"};
static bool range(int,Range* r){*r={-31,W-32,100,H+99};return true;}
static int send(Touch& t,int type,int code,int val){
  input_event ev{};ev.type=type;ev.code=code;ev.value=val;
  return t.event(12,ev);
}
static int tap(Touch& t,int x,int y,int bad=0) {
  auto [u,v]=physical(x,y);
  if(bad==5) send(t,EV_KEY,BTN_TOUCH,1);
  else send(t,EV_ABS,ABS_MT_TRACKING_ID,8);
  send(t,EV_ABS,ABS_MT_POSITION_X,u-31);
  // bad==1: the kernel leaves out an axis whose value has not changed since the last contact.
  // bad==1: the kernel leaves out an axis whose value has not changed since the last contact.
  if(bad!=1)send(t,EV_ABS,ABS_MT_POSITION_Y,v+100);
  send(t,EV_SYN,SYN_REPORT,0);
  if(bad==2){send(t,EV_ABS,ABS_MT_SLOT,1);send(t,EV_ABS,ABS_MT_SLOT,0);}
  if(bad==3)send(t,EV_ABS,ABS_MT_POSITION_X,u-31+110);
  if(bad==4)send(t,EV_SYN,SYN_DROPPED,0);
  if(bad==5)send(t,EV_KEY,BTN_TOUCH,0);
  else send(t,EV_ABS,ABS_MT_TRACKING_ID,-1);
  return send(t,EV_SYN,SYN_REPORT,0);
}
static void input(View v,const Actions& actions){
  Touch t(range,[](int,int*,int*){return false;});
  auto rows=v.rows(actions);int n=int(rows.size());
  t.show(v,n,geometry());
  assert(send(t,EV_KEY,KEY_POWER,1)==-1);
  assert(tap(t,1,1)==0);
  for(int k=0;k<n+int(v.testing());k++){
    Rect b=v.area(k,n);assert(b.x>=0&&b.y>=0&&b.x+b.w<=v.width()&&b.y+b.h<=v.height());
    for(int j=0;j<k;j++){
      auto c=v.area(j,n);assert(b.x+b.w<=c.x||c.x+c.w<=b.x||b.y+b.h<=c.y||c.y+c.h<=b.y);
    }
    int x=(b.x+b.w/2)*4/3,y=(b.y+b.h/2)*4/3;
    assert(t.decode(tap(t,x,y))==k && t.decode(tap(t,x,y,5))==k);
    assert(t.decode(tap(t,x,y,1))==k);
    for(int bad=2;bad<=4;bad++)assert(tap(t,x,y,bad)==0);
    int queued=tap(t,x,y);t.hide();assert(t.decode(queued)==-1&&tap(t,x,y)==0);
    t.show(v,n,geometry());
    if(k<n){assert(v.selected==k);v.move(1,n);}
  }
  assert(v.selected==0);
  v.move(-1,n);assert(v.selected==n-1);
  if(v.testing())assert(n==2&&rows[0].next==P::Diagnostics);
}
static void routes() {
  std::set<int> reached;
  for(unsigned bits=0;bits<8;bits++){
    Actions a=base;
    for(int i=0;i<3;i++)if(bits&(1u<<i))std::erase(a,Actions{Device::WIPE_CACHE,Device::ENTER_FASTBOOT,Device::ENTER_RESCUE}[i]);
    std::set<Action> found;
    std::vector<P> q{P::Home};std::set<P> seen;
    while(!q.empty()){
      P p=q.back();q.pop_back();
      if(!seen.insert(p).second)continue;
      reached.insert(int(p));
      View v{p};auto rows=v.rows(a);
      if(p!=P::Home){
        int steps=0;View back=v;
        while(back.page!=P::Home){
          auto b=back.rows(a).at(0);
          assert(b.action==Device::NO_ACTION && !b.stock && ++steps<5);back.open(b.next);
        }
      }
      if(v.testing())q.push_back(P(int(p)+1));
      for(auto row:rows) {
        if(row.action!=Device::NO_ACTION)found.insert(row.action);
        else if(!row.stock)q.push_back(row.next);
      }
    }
    assert(std::set<Action>(a.begin(),a.end())==found);
    assert(seen.count(P::Cache)==size_t(!(bits&1)));
  }
  // The message page only opens after something was printed.
  assert(reached.size()==std::size(names)-1 && !reached.count(int(P::Result)));
  std::puts("PASS all available actions and back paths in 8 runtime configurations");
}
static void adapter() {
  std::unique_ptr<Device> dev(make_device());
  dev->actions=base;dev->actions.pop_back();
  dev->labels.resize(dev->actions.size(),"unchanged");
  RecoveryUI* ui=dev->GetUI();
  auto handler=[](int k,bool shown) {
    if(!shown)return Device::kNoAction;
    return k==KEY_VOLUMEUP?Device::kHighlightUp:k==KEY_VOLUMEDOWN?Device::kHighlightDown:Device::kInvokeItem;
  };
  auto menu=[&](){return ui->ShowMenu({},dev->GetMenuItems(),0,false,handler);};
  auto down=[&](int count){for(int i=0;i<count;i++)ui->keys.push_back(KEY_VOLUMEDOWN);ui->keys.push_back(KEY_POWER);};
  for(auto a:base){
    View v;bool routed=false;
    auto root=v.rows(base);
    for(size_t i=0;i<root.size();i++){
      v.open(root[i].next);auto child=v.rows(base);
      for(size_t j=1;j<child.size();j++){
        auto step=child[j];
        bool review=step.next==P::Reset||step.next==P::Cache;
        if(review)step=View{step.next}.rows(base).at(1);
        if(step.action!=a)continue;
        down(int(i));down(int(j));if(review)down(1);
        assert(dev->InvokeMenuItem(menu())==a && ui->keys.empty());
        routed=true;
      }
    }
    assert(routed);
  }
  // Every screen must also be reachable when touch is unavailable.
  View skip{P::Test1};
  for(int j=0;j<5;++j)skip.next_target(j!=2);
  assert(skip.page==P::Done && skip.skipped);
  skip.open(P::Test1);
  for(int j=0;j<5;++j)skip.next_target(true);
  assert(skip.page==P::Done && !skip.skipped);
  down(3);down(1);
  for(int j=0;j<5;++j)down(1);
  down(0);down(0);down(0);down(1);
  assert(dev->InvokeMenuItem(menu())==Device::APPLY_ADB_SIDELOAD);
  std::puts("PASS key-only touch test navigation, skip never reports a successful test");
  // Deliver an actual sequence of Linux input events to the adapter-installed callback.
  auto queueTap=[&](P p,int index){
    View v{p};auto b=v.area(index,int(v.rows(base).size()));
    auto [x,y]=physical((b.x+b.w/2)*4/3,(b.y+b.h/2)*4/3);
    ui->events.emplace_back([=](const auto& feed){
      auto ev=[&](int type,int code,int val){
        input_event e{};e.type=type;e.code=code;e.value=val;return feed(22,e);
      };
      ev(EV_ABS,ABS_MT_TRACKING_ID,1);
      ev(EV_ABS,ABS_MT_POSITION_X,x-31);
      ev(EV_ABS,ABS_MT_POSITION_Y,y+100);
      ev(EV_SYN,SYN_REPORT,0);ev(EV_ABS,ABS_MT_TRACKING_ID,-1);
      int k=ev(EV_SYN,SYN_REPORT,0);assert(k>KEY_MAX);return k;
    });
  };
  queueTap(P::Home,3);queueTap(P::Diagnostics,1);
  for(P p:{P::Test1,P::Test2,P::Test3,P::Test4,P::Test5})queueTap(p,2);
  queueTap(P::Done,0);queueTap(P::Diagnostics,0);
  queueTap(P::Home,5);queueTap(P::Restart,4);
  assert(dev->InvokeMenuItem(menu())==Device::REBOOT_RECOVERY);
  queueTap(P::Home,4);queueTap(P::Maintenance,5);queueTap(P::Reset,0);
  queueTap(P::Maintenance,0);queueTap(P::Home,0);queueTap(P::Update,1);
  assert(dev->InvokeMenuItem(menu())==Device::APPLY_ADB_SIDELOAD);
  assert(ui->events.empty());
  std::puts("PASS EV_ABS input through device callback, 5 targets, reboot route, reset cancellation and update route");
  // A printed result opens the message page, the hints of the log viewer don't.
  auto* screen=static_cast<ScreenRecoveryUI*>(ui);
  screen->print(true,"\nInstall from %s completed with status %d.\n","ADB",1);
  screen->print(false,"from\tthe package\n");
  screen->print(true,"Installation aborted.");
  written.clear();
  ui->keys={KEY_POWER};down(0);down(1);  // Back, Update, sideload
  assert(dev->InvokeMenuItem(menu())==Device::APPLY_ADB_SIDELOAD);
  assert((written==std::vector<std::string>{"Install from ADB completed with status 1.","from the package","Installation aborted."}));
  written.clear();screen->print(false,"--(50%% of 100 bytes)--");
  down(0);down(1);assert(dev->InvokeMenuItem(menu())==Device::APPLY_ADB_SIDELOAD && written.empty());
  for(int i=0;i<500;i++)screen->print(true,"line %d %s\n",i,std::string(3000,'x').c_str());
  screen->print(true,"last");written.clear();
  queueTap(P::Result,1);ui->keys={-2};ui->delegated=0;
  // The original list and back, then an interrupt on the first page.
  assert(menu()==size_t(-2) && written.back()=="last" && ui->delegated==1);
  ui->keys.clear();ui->delegated=0;
  std::puts("PASS message page: newest lines, long lines, control characters, log viewer ignored");
  // An original submenu, a warning, and a menu-only confirmation are delegated.
  ui->ShowMenu({},{"fastboot"},0,false,handler);
  ui->ShowMenu({"warning"},dev->GetMenuItems(),0,false,handler);
  ui->ShowMenu({},dev->GetMenuItems(),0,true,handler);
  assert(ui->delegated==3);
  down(4);down(1);ui->keys.push_back(-2);
  assert(menu()==size_t(-2) && ui->delegated==4);
  ui->show_text=false;ui->keys={KEY_POWER,-1};assert(menu()==size_t(-1));
  assert(dev->InvokeMenuItem(4)==Device::NO_ACTION);
  std::puts("PASS native device adapter, 13 actions via keys, stock prompts, visibility, timeout and interrupt");
}
int main(int argc,char** argv){
  assert(argc==2); routes();adapter();
  for(int rot:{90,270,0,180}) {
    angle=rot;
    for(int i=0;i<int(std::size(names));i++){
      View v{P(i),0,angle%180==0};
      if(v.page==P::Result)v.log={"","Install from ADB completed with status 1.","Installation aborted."};
      input(v,base);
      assert(render(v,base));
      std::vector<char> image; image.reserve(3*W*H);
      for(int y=0;y<gr_fb_height();++y)for(int x=0;x<gr_fb_width();++x){
        auto p=pixel(x,y);image.push_back(char(p>>16));image.push_back(char(p>>8));image.push_back(char(p));
      }
      std::string file=std::string(argv[1])+"/"+(v.tall?"tall-":"wide-")+names[i]+".rgb";
      if(angle==90||angle==0) {
        std::ofstream out(file,std::ios::binary);out.write(image.data(),image.size());assert(out.good());
      } else {
        std::ifstream in(file,std::ios::binary);
        std::vector<char> expected(image.size());in.read(expected.data(),expected.size());assert(in.good() && in.peek()==EOF);
        assert(expected==image);
      }
    }
    std::printf("PASS 16 pages at %d degrees, geometry, keys, touch incl. rejection and cancel\n",angle);
  }
}
