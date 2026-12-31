 bool land=rot==90||rot==270; auto px=[](int a){return a*4/3;};
 auto home=[&](int i,int&x,int&y){ x=px(land?850+480:112+488); y=px((land?96:584)+i*(land?162:185)+77);};
 int x,y;
 if(mode=="hidden"){
  T("starts hidden",!ui->IsTextVisible()); menu(); uint64_t h0=hash();
  key(KEY_POWER);key(KEY_VOLUMEDOWN);key(KEY_POWER);home(4,x,y);tapPx(x,y);tapPx(px(960),px(600));
  T("hidden: keys and taps start nothing, picture unchanged",result==-999&&h0==hash());
  raw(EV_KEY,KEY_POWER,1);key(KEY_VOLUMEUP);raw(EV_KEY,KEY_POWER,0);drain();usleep(200000);
  T("Power+VolUp shows the menu",ui->IsTextVisible()&&h0!=hash()); shot("home");
  uint64_t h1=hash(); usleep(100000); T("chord triggers nothing else",result==-999&&h1==hash());
  home(1,x,y);tapPx(x,y);T("tap works after showing",h1!=hash());uint64_t h2=hash();
  raw(EV_KEY,KEY_POWER,1);key(KEY_VOLUMEUP);raw(EV_KEY,KEY_POWER,0);drain();usleep(200000);
  T("chord hides again",!ui->IsTextVisible());
  home(4,x,y);tapPx(x,y);key(KEY_POWER);T("hidden again: nothing",result==-999);
  ui->ShowText(true);usleep(100000);T("same page returns",hash()==h2);
  ui->InterruptKey();T("interrupt returns -2",fin()==-2);
 } else if(mode=="same"){
  ui->ShowText(true);menu();home(4,x,y);tapPx(x,y);uint64_t a=hash();
  tapPx(px(200),px(100));uint64_t b=hash();T("maintenance, then Back",a!=b);
  // toggle Update/Back with taps whose X or Y equals the previous one
  int bad=0; for(int i=0;i<10;i++){ uint64_t p=hash(); home(3,x,y); tapPx(x,y); if(hash()==p) bad++; p=hash(); tapPx(px(200),px(100)); if(hash()==p) bad++;}
  printf("INFO distinct coordinates: %d of 20 taps lost\n",bad);
  home(3,x,y);tapPx(x,y); uint64_t p=hash(); // Diagnostics
  tapPx(px(200),px(100)); p=hash(); // Home
  // Back at (200,100) => same panel column/row as a Home entry tapped at y=100+..: use exact same point twice on touch area
  home(5,x,y); int by=y; tapPx(x,y); uint64_t r=hash(); T("restart page opens",r!=p);
  // tap free area, then Back with identical y (landscape: identical panel X)
  tapPx(px(600),px(100)); p=hash(); tapPx(px(200),px(100)); T("tap with one unchanged axis is accepted",hash()!=p); (void)by;
 } else if(mode=="log"){
  ui->ShowText(true);menu();ui->InterruptKey();fin();
 } else if(mode=="print"){
  ui->ShowText(true);th=std::thread([]{});th.join();
  menu(); uint64_t a=hash(); (void)a; home(0,x,y);tapPx(x,y); // update page
  int gap=135; tapPx(px(960),px(land?730:1090)); int it=fin(); (void)gap;
  T("sideload chosen",dev->InvokeMenuItem(it)==Device::APPLY_ADB_SIDELOAD);
  ui->Print("\nInstall from ADB completed with status 1.\n");ui->Print("Installation aborted.\n"); uint64_t s=hash(); shot("after-print");
  menu(); T("result text still visible after returning to the menu",hash()!=a); shot("after-menu"); (void)s;
  { bool st=hash()!=a; uint64_t l=hash(); tapPx(px(960),px(600)); T("message page: text ignores taps",!st||hash()==l); if(st){key(KEY_POWER);T("Back leads to the first page",hash()==a);
   ui->InterruptKey();fin();} }
 } else if(mode=="stock"){
  ui->ShowText(true);menu();home(4,x,y);tapPx(x,y);shot("maint"); tapPx(px(960),px(land?730-135*3/2+2:1090-178*3/2+2));usleep(100000);shot("stock"); uint64_t s=hash();
  tapPx(px(960),px(400));T("stock list ignores taps",hash()==s&&result==-999);
  key(KEY_POWER);uint64_t hm=hash();T("back entry returns to Basalt",hm!=s&&result==-999); shot("back");
  for(int i=0;i<4;i++)key(KEY_VOLUMEDOWN);key(KEY_POWER);key(KEY_VOLUMEDOWN);key(KEY_POWER);key(KEY_VOLUMEDOWN);key(KEY_POWER);
  T("entry from the stock list is returned as is",result==0);fin();
 }
 else if(mode=="stale"){ // touches while a stock menu is shown, then the same position on a Basalt page
  ui->ShowText(true);menu();home(5,x,y);
  uint64_t h=hash(); ui->ShowText(false); tapPx(x,y); ui->ShowText(true); usleep(100000);
  T("no action from the hidden tap",hash()==h&&result==-999);
  tapPx(x,y); T("same position works after the page returns",hash()!=h);
  // two fingers never select
  h=hash(); tapPx(px(200),px(100)); T("Back",hash()!=h); h=hash(); home(1,x,y);
  down(1599-y,x); raw(EV_ABS,ABS_MT_SLOT,1);raw(EV_ABS,ABS_MT_TRACKING_ID,900);raw(EV_ABS,ABS_MT_POSITION_X,5);raw(EV_ABS,ABS_MT_POSITION_Y,5);raw(EV_SYN,0,0);
  raw(EV_ABS,ABS_MT_TRACKING_ID,-1);raw(EV_SYN,0,0);raw(EV_ABS,ABS_MT_SLOT,0);up();drain();usleep(100000);
  T("second finger cancels",hash()==h);
 }
 else if(mode=="corner"){ // one pixel in two corners, as on a panel that is turned
  int w=gr_fb_width(),hh=gr_fb_height();
  for(int i=0;i<2;i++){gr_color(0,0,0,255);gr_clear();gr_color(255,255,255,255);gr_fill(0,0,1,1);gr_fill(w-1,hh-1,w,hh);gr_flip();}
  auto*p=(uint32_t*)fake_front()->data();auto lit=[&](int u,int v){return (p[v*1600+u]&0xffffff)==0xffffff;};
  int n=0;for(int v=0;v<2560;v++)for(int u=0;u<1600;u++)n+=lit(u,v);
  bool ok=rot==90?lit(1599,0)&&lit(0,2559):rot==270?lit(0,2559)&&lit(1599,0):lit(0,0)&&lit(1599,2559);
  T("corners are inside the picture",n==2&&ok);
 }
