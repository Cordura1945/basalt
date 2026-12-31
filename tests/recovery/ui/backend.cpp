#include "backend.h"
#include <string.h>
static std::unique_ptr<GRSurface> s[2]; static int cur; extern "C" { __attribute__((visibility("default"))) unsigned flips; }
GRSurface* FakeB::Init(){ for(auto&x:s){x=GRSurface::Create(1600,2560,1600*4,4); memset(x->data(),0,1600*2560*4);} cur=0; return s[0].get(); }
GRSurface* FakeB::Flip(){ cur^=1; flips++; return s[cur].get(); }
extern "C" __attribute__((visibility("default"))) GRSurface* fake_front(){ return s[cur^1].get(); }
