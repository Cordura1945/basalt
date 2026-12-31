// SPDX-License-Identifier: Apache-2.0
#pragma once
#include <cstdint>
#include <memory>
#include <vector>
struct GRSurface {
  int width,height;
  std::vector<uint8_t> v;
  uint8_t* data(){return v.data();}
  static std::unique_ptr<GRSurface> Create(int w,int h,int rb,int pixel){
    return std::unique_ptr<GRSurface>(new GRSurface{w,h,std::vector<uint8_t>(size_t(rb)*h*pixel)});
  }
};
int gr_fb_width();
int gr_fb_height();
int gr_get_rotation();
void gr_clear();
void gr_color(unsigned char,unsigned char,unsigned char,unsigned char);
void gr_fill(int,int,int,int);
void gr_texticon(int,int,const GRSurface*);
struct GRFont;
const GRFont* gr_sys_font();
int gr_font_size(const GRFont*,int*,int*);
void gr_text(const GRFont*,int,int,const char*,bool);
