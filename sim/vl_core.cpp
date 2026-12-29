// Drives the whole core (sim/vl_core.sv) the way MiSTer does: ROM, OSD, pads, keys and mouse
// all go in through hps_io, and the picture is measured on the VGA outputs.
// Usage: vl_core <scenario> <rom stream hex> <picture directory>
// Scenarios: native_dv native interlaced vmode vmode15 width doubler crop controls steering wheels userport play. Exit 0 = pass.
#include "Vvl_core.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cmath>
#include <string>
#include <vector>
#include <algorithm>
using std::vector;
double sc_time_stamp(){ return 0; }
static Vvl_core *t;
static long long now=0;
static int bad=0,checks=0;
static const long long FRAME=832*288*8;      // clocks
static void check(bool ok,const char *what,double got=NAN,double want=NAN){
  checks++;
  if(ok) return;
  bad++;
  if(std::isnan(got)) printf("  FAIL %s\n",what); else printf("  FAIL %s: got %g, wanted %g\n",what,got,want);
}
static void same(double got,double want,const char *what){ check(got==want,what,got,want); }

// ---- The splitter with two DB15 pads on the user port ------------------------------------
static bool splitter=false; static unsigned pad_a=0,pad_b=0; static unsigned chain=~0u; static int old_ck=1;
static void user_port(){
  if(!splitter){ t->USER_IN=0x7f; return; }
  int ld=t->USER_OUT&1,ck=t->USER_OUT>>1&1;
  if(!ld){
    static const int order[24]={7,6,5,4,0,1,2,3,16,17,18,19,9,8,11,10,25,24,27,26,23,22,21,20};
    unsigned p=pad_a|pad_b<<16; chain=~0u;
    for(int i=0;i<24;i++) if(p>>order[i]&1) chain&=~(1u<<i);
  } else if(ck&&!old_ck) chain=chain>>1|0x80000000u;
  old_ck=ck; t->USER_IN=0x5f|(chain&1)<<5;
}

// ---- Picture and sync monitor on the VGA pins, and the board's own picture ------------------
struct Shot {
  long long hs_min=1<<30,hs_max=0,vs_min=1LL<<40,vs_max=0;   // periods, clocks
  int hs_width=0;                      // clocks
  int hs_to_de=0;                      // clocks, on picture lines
  vector<int> vs_after_hs,vs_to_de,f1; // clocks after the last HSync; HSyncs to the picture; flag at VSync
  vector<int> vs_lines;                // HSyncs while VSync is up
  vector<vector<unsigned char>> image; // last whole picture
  bool grey=true;
  int cut=0,hit=0;                     // picture samples outside the Direct Video window, or during VSync
} shot;
static vector<vector<unsigned char>> board,board_now;
static struct { int hs=0,vs=0,de=0; long long t_hs=-1,t_vs=-1; int lines=0,vsl=0,gap=99; bool seen_vs=false,first=false; vector<vector<unsigned char>> img; } m;
static struct { int hb=1,vb=1; } n;
static void tick(){
  user_port();
  t->clk=0; t->eval(); t->clk=1; t->eval(); now++;
  if(t->ce_native){
    if(!t->hb_native && !t->vb_native){
      if(n.hb){ if(n.vb){ board=board_now; board_now.clear(); } board_now.push_back({}); n.vb=0; }
      if(!board_now.empty()) board_now.back().push_back(t->video_native);
    } else if(!t->hb_native && t->vb_native) n.vb=1;
    n.hb=t->hb_native;
  }
  if(!t->CE_PIXEL) return;
  if(t->VGA_HS && !m.hs){
    if(m.t_hs>=0){ shot.hs_min=std::min(shot.hs_min,now-m.t_hs); shot.hs_max=std::max(shot.hs_max,now-m.t_hs); }
    m.t_hs=now; m.lines++; m.gap++; if(m.vs) m.vsl++;
  }
  if(!t->VGA_HS && m.hs && m.t_hs>=0) shot.hs_width=now-m.t_hs;
  if(t->VGA_VS && !m.vs){
    if(m.t_vs>=0){ shot.vs_min=std::min(shot.vs_min,now-m.t_vs); shot.vs_max=std::max(shot.vs_max,now-m.t_vs); }
    m.t_vs=now; m.lines=0; m.vsl=0; m.first=true;
    shot.vs_after_hs.push_back(m.t_hs>=0?now-m.t_hs:-1); shot.f1.push_back(t->VGA_F1);
    if(m.seen_vs) shot.image=m.img;
    m.img.clear(); m.seen_vs=true;
  }
  if(!t->VGA_VS && m.vs) shot.vs_lines.push_back(m.vsl);
  if(t->VGA_DE){
    if(!m.de){ m.img.push_back({}); if(m.t_hs>=0) shot.hs_to_de=now-m.t_hs; if(m.first && m.gap>3){ shot.vs_to_de.push_back(m.lines); m.first=false; } m.gap=0; }
    if(m.img.empty()) m.img.push_back({});   // VSync inside a line, while the picture changes over
    m.img.back().push_back(t->VGA_R); shot.cut+=!t->vde; shot.hit+=t->VGA_VS;
    if(t->VGA_R!=t->VGA_G || t->VGA_R!=t->VGA_B) shot.grey=false;
  }
  m.hs=t->VGA_HS; m.vs=t->VGA_VS; m.de=t->VGA_DE;
}
static void run(long long clocks){ while(clocks-->0) tick(); }
// Settle for a few frames after a change, then measure over the last ones.
static void measure(int settle,int frames){ run(settle*FRAME); shot=Shot(); m.t_hs=m.t_vs=-1; m.seen_vs=false; run(frames*FRAME); }
static void save(const char *dir,const char *name,const vector<vector<unsigned char>>&im){
  if(im.empty()) return;
  FILE*f=fopen((std::string(dir)+"/core_"+name+".pgm").c_str(),"wb"); if(!f) return;
  fprintf(f,"P5\n%d %d\n255\n",(int)im[0].size(),(int)im.size());
  for(auto r:im){ r.resize(im[0].size()); fwrite(r.data(),1,r.size(),f); }
  fclose(f);
}
static bool one_size(const vector<vector<unsigned char>>&im,int w,int h){
  if((int)im.size()!=h) return false;
  for(auto&r:im) if((int)r.size()!=w) return false;
  return true;
}
static bool lit(const vector<vector<unsigned char>>&im){ int c=0; for(auto&r:im) for(int v:r) c+=v>0; return c>200; }

// ---- MiSTer Main's side of hps_io ------------------------------------------------------------
static int last=0;
static void word(int w){ t->io_din=w; t->io_strobe=1; tick(); t->io_strobe=0; tick(); last=t->io_dout; }
static void io(vector<int> v){ t->io_enable=1; for(int w:v) word(w); t->io_enable=0; tick(); tick(); }
static void fp(vector<int> v){ t->fp_enable=1; for(int w:v) word(w); t->fp_enable=0; tick(); tick(); }
static unsigned long long osd=0;
static void send_osd(){ io({0x1e,(int)(osd&0xffff),(int)(osd>>16&0xffff),(int)(osd>>32&0xffff),(int)(osd>>48&0xffff),0,0,0,0}); }
static void set(int bit,int bits,unsigned v){ unsigned long long k=((1ull<<bits)-1)<<bit; osd=(osd&~k)|((unsigned long long)v<<bit&k); send_osd(); }
static void pad(int player,int bits){ io({player==1?2:3,bits,0}); }
static void left_stick(int i,int x,int y){ io({0x1a,i,(y&255)<<8|(x&255)}); }
static void right_stick(int i,int x,int y){ io({0x3d,i,(y&255)<<8|(x&255)}); }
static void triggers(int i,int rt,int lt){ io({0x46,i,rt<<8|lt}); }
static void spinner(int i,int d){ io({0x1a,0x8f+i*16,d&255}); }
static void key(int code,bool down){ vector<int> v={5}; if(code>>8) v.push_back(0xe0); if(!down) v.push_back(0xf0); v.push_back(code&255); io(v); }
static void mouse(int buttons,int dx,int dy){ io({4,buttons|8|(dx<0?16:0)|(dy<0?32:0),dx&255,dy&255}); }
static int menumask(){ io({0x2e,0}); return last; }
// What Main polls: a count that goes up when it should measure again, and the HSyncs from
// VSync and the clocks from HSync to the picture, which it passes on in Direct Video.
static int vres(int i){ vector<int> v={0x23}; for(int k=0;k<i;k++) v.push_back(0); io(v); return last; }
static vector<int> rom;
static void load(int id){
  fp({0x55,1}); fp({0x53,1}); fp({0x54,0x00,0x80}); fp({0x53,0});   // the MRA's index 1 bytes
  check(!t->LED_USER,"index 1 is not the ROM");
  int was=t->game_dr;
  fp({0x55,0}); fp({0x53,1}); run(20);
  check(t->LED_USER && t->rst,"LED on and game held during the download");
  vector<int> d={0x54}; for(int b:rom) d.push_back(b);
  d[1]=id; fp(d); check(t->rst,"game held until the download ends"); fp({0x53,0}); run(100);
  check(!t->LED_USER && !t->rst,"game runs after the download");
  same(t->game_dr,id&1,"game selected by byte 0"); (void)was;
}
static int wheel(const unsigned char &p,int &old){   // quadrature step since last call
  int a=old,b=p; old=b; if(a==b) return 0;
  static const int next[4]={1,3,0,2}; return next[a]==b?1:next[b]==a?-1:1000;
}
// Turn of both dials over some clocks.
static int turn1,turn2,turn_s1,turn_s2;
static void turning(long long clocks){
  int a=t->dial1,b=t->dial2,c=t->steer1,d=t->steer2; turn1=turn2=turn_s1=turn_s2=0;
  while(clocks-->0){ tick(); turn1+=wheel(t->dial1,a); turn2+=wheel(t->dial2,b); turn_s1+=wheel(t->steer1,c); turn_s2+=wheel(t->steer2,d); }
}

int main(int argc,char**argv){
  if(argc<4) return 2;
  std::string what=argv[1]; const char *dir=argv[3];
  FILE*f=fopen(argv[2],"r"); if(!f){ printf("no %s\n",argv[2]); return 2; }
  unsigned v; while(fscanf(f,"%x",&v)==1) rom.push_back(v);
  fclose(f);
  t=new Vvl_core; t->USER_IN=0x7f; t->HDMI_WIDTH=1920; t->HDMI_HEIGHT=1080;
  t->RESET=1; run(100); check(t->rst,"reset at power up"); t->RESET=0; run(200); check(!t->rst,"reset released");

  if(what=="native_dv"){
    load(2|(rom.at(0)&1)); io({1,0x400});
    for(int v:{0,-8,7}){
      set(57,4,v&15); measure(4,2);
      printf("V%+d: cut %d samples in two frames, hit %d, rows %zu, V to DE %d\n",
             v,shot.cut,shot.hit,shot.image.size(),shot.vs_to_de.at(0));
      same(t->native,1,"native mode");
      same(shot.cut,0,"Direct Video keeps every native sample");
      same(shot.hit,0,"native VSync clear of active video");
      same(shot.vs_min,FRAME,"native frame period"); same(shot.vs_max,FRAME,"native frame period");
      same(shot.hs_min,6656,"native line period"); same(shot.hs_max,6656,"native line period");
      check(one_size(shot.image,640,256),"full native raster");
      check(shot.image==board,"unchanged native pixels");
      check(lit(shot.image),"not blank"); fflush(stdout);
    }
    // One board frame for the faster sweep in sim/native_window.cpp.
    FILE *trace=fopen((std::string(dir)+"/native.trace").c_str(),"wb");
    if(!trace) return 2;
    for(long long i=0;i<FRAME;i++){
      tick();
      if(t->ce_native){
        fputc(t->hs_native+2*t->vs_native+4*t->hb_native+8*t->vb_native,trace);
        fputc(t->video_native,trace);
      }
    }
    if(fclose(trace)) return 2;
    // To the interlaced picture and back, then Direct Video off: only native gets the ten lines.
    set(57,4,0); measure(4,2); int dv_lines=shot.vs_to_de.at(0);
    set(27,1,1); measure(5,4); same(t->native,0,"swapped to interlaced"); same(shot.hs_max,7304,"15.8 kHz line");
    same(shot.cut,0,"interlaced after the swap keeps every row"); same(shot.hit,0,"interlaced VSync clear after the swap");
    set(27,1,0); measure(5,2); same(t->native,1,"back to native"); same(shot.vs_to_de.at(0),dv_lines,"same position after the swap");
    same(shot.cut,0,"native after the swap keeps every row"); same(shot.hit,0,"native VSync clear after the swap");
    check(shot.image==board,"native pixels after the swap");
    io({1,0}); measure(4,2); same(shot.vs_to_de.at(0),dv_lines+10,"the board's own VSync without Direct Video");
    same(shot.vs_max,FRAME,"native frame without Direct Video"); check(shot.image==board,"native pixels without Direct Video");
  } else if(what=="native"){
    load(2|(rom.at(0)&1)); measure(4,3);
    same(t->native,1,"MRA asks for the board's picture");
    same(shot.hs_min,6656,"17.3 kHz line"); same(shot.hs_max,6656,"17.3 kHz line"); same(shot.hs_width,512,"HSync width");
    same(shot.vs_min,FRAME,"60.07 Hz frame"); same(shot.vs_max,FRAME,"60.07 Hz frame");
    check(one_size(shot.image,640,256),"640 x 256",shot.image.size(),256); check(lit(shot.image),"there is a picture");
    check(shot.grey,"grey"); check(shot.f1.size()>0 && !shot.f1[0],"no field flag");
    check(shot.image==board,"picture on VGA is the board's, pixel for pixel");
    save(dir,"native",shot.image);
    Shot base=shot;
    for(int o:{3,7,-8}){
      set(53,4,o&15); set(57,4,o&15); measure(4,2);
      same(shot.hs_to_de,base.hs_to_de-o*16,"CRT H offset, two pixels a step");
      same(shot.vs_to_de[0],base.vs_to_de[0]-o,"CRT V offset, a line a step");
      same(shot.vs_after_hs[0],base.vs_after_hs[0],"VSync moves with HSync"); same(shot.hs_width,512,"HSync width with offset");
      same(shot.vs_lines[0],base.vs_lines[0],"VSync length with offset"); same(shot.vs_max,FRAME,"frame with offset");
      // The board starts VSync right under its picture, so there is no room for a negative offset.
      if(o>0){ same(shot.cut,0,"Direct Video keeps every row"); same(shot.hit,0,"VSync clear of the picture"); }
    }
    set(53,8,0); set(27,1,1); measure(4,2); same(t->native,0,"Video output swaps to interlaced"); same(shot.hs_max,7304,"15.8 kHz line");
  } else if(what=="interlaced"){
    load(rom.at(0)&1); measure(4,4);
    same(t->native,0,"MRA asks for the interlaced picture");
    same(shot.hs_min,7296,"15.77 kHz line"); same(shot.hs_max,7304,"15.77 kHz line"); same(shot.hs_width,544,"HSync width");
    check(shot.vs_after_hs.size()>=4,"four fields");
    auto alternates=[&](const char*w){
      for(size_t i=0;i+1<shot.vs_after_hs.size();i++){
        int a=shot.vs_after_hs[i],b=shot.vs_after_hs[i+1]; if(a>b) std::swap(a,b);
        same(a,0,w); check(b>=3640&&b<=3656,w,b,3648); check(shot.f1[i]!=shot.f1[i+1],"field flag alternates");
        same(shot.f1[i],shot.vs_after_hs[i]>100,"field 1 is the one half a line later");
      } };
    alternates("VSync alternates between HSync and half a line");
    check(shot.vs_max-shot.vs_min<=16,"fields equally long",shot.vs_max-shot.vs_min,0);
    check(shot.image.size()==239||shot.image.size()==240||shot.image.size()==241||shot.image.size()==242||shot.image.size()==234||shot.image.size()==233,"lines a field",shot.image.size(),233);
    check(lit(shot.image),"there is a picture"); save(dir,"interlaced",shot.image);
    Shot base=shot;
    for(int o:{5,-6,-8,7}){
      set(53,4,o&15); set(57,4,o&15); measure(4,4); alternates("VSync alternates with an offset");
      same(shot.hs_to_de,base.hs_to_de-o*16,"CRT H offset interlaced"); 
      same(shot.vs_to_de[0]+shot.vs_to_de[1],base.vs_to_de[0]+base.vs_to_de[1]-2*o,"CRT V offset interlaced");
      same(shot.cut,0,"Direct Video keeps every row, interlaced"); same(shot.hit,0,"VSync clear of the picture, interlaced");
    }
    set(53,8,0); set(48,1,1); set(49,4,4); measure(4,4); alternates("VSync alternates with the CRT scale");
    same(shot.vs_to_de[0]+shot.vs_to_de[1],base.vs_to_de[0]+base.vs_to_de[1],"CRT scale does not move the picture down");
  } else if(what=="vmode"||what=="vmode15"){
    // An offset in Direct Video must make Main measure again, after the syncs have moved.
    bool il=what=="vmode15"; load(il?1:3); run((il?5:19)*FRAME);
    int count=vres(1)&255,h=vres(17),v=vres(18),old=t->new_vmode,flips=0;
    auto wait=[&](int frames){ flips=0; for(long long i=0;i<frames*FRAME;i++){ tick(); flips+=t->new_vmode!=old; old=t->new_vmode; } };
    set(53,4,1); set(57,4,1); wait(3); same(flips,0,"no new mode without Direct Video");
    set(53,8,0); wait(2); io({1,0x400}); wait(3); v=vres(18); same(flips,0,"no new mode while nothing moves");
    set(53,4,1); set(57,4,1); wait(4); same(flips,1,"one new mode for an offset");
    same(vres(17),h-16,"the H offset is in what Main reads"); same(vres(18),v-1,"the V offset is in what Main reads");
    if(!il){ same(vres(1)&255,count,"syncs settle first"); wait(16); same(flips,0,"nothing more"); same(vres(1)&255,count+1,"Main sees a new mode"); }
  } else if(what=="width"){
    load(3); measure(4,2); Shot base=shot; set(48,1,1);
    for(int s:{0,7,-8,3}){
      set(49,4,s&15); measure(4,2);
      check(one_size(shot.image,640,256),"CRT scale keeps 640 x 256"); same(shot.vs_to_de[0],base.vs_to_de[0],"CRT scale keeps the first line");
      same(shot.hs_to_de,base.hs_to_de,"CRT scale keeps HSync");
      auto want=board; int wrong=0;
      for(size_t y=0;y<want.size();y++) for(int x=0;x<640;x++){ int p=(int)floor((-320.0*s+x*(64.0+s))/64); want[y][x]=p<0||p>=640?0:board[y][p]; }
      for(size_t y=0;y<want.size()&&y<shot.image.size();y++) for(int x=0;x<640&&x<(int)shot.image[y].size();x++) wrong+=want[y][x]!=shot.image[y][x];
      same(wrong,0,"CRT scale draws the picture (64+scale)/64 narrower, about its middle");
      if(s==7) save(dir,"narrow",shot.image); if(s==-8) save(dir,"wide",shot.image);
    }
    same(menumask()&4,0,"CRT scale factor shown when enabled"); set(48,1,0); same(menumask()&4,4,"and hidden when not");
  } else if(what=="doubler"){
    load(3);
    for(int fx:{2,3,4,1}){
      set(3,3,fx); measure(3,2);
      same(shot.hs_max,3328,"scandoubler line"); same(t->VGA_SL,fx-1,"scanline depth"); check(one_size(shot.image,640,512),"doubled lines",shot.image.size(),512);
      if(fx==2){ int wrong=0; for(size_t y=1;y<shot.image.size()&&y/2<board.size();y++) for(size_t x=0;x<640&&x<shot.image[y].size();x++) wrong+=shot.image[y][x]!=board[(y-1)/2][x]; same(wrong,0,"every line twice, pixel for pixel (the stock doubler starts half a line late)"); save(dir,"doubled",shot.image); }
    }
    set(3,3,0); io({1,16}); measure(3,2); same(shot.hs_max,3328,"mister.ini forced_scandoubler"); same(t->VGA_SL,0,"and no scanlines"); io({1,0});
  } else if(what=="crop"){
    load(3); measure(3,2); same(t->VIDEO_ARX,4,"aspect 4:3"); same(t->VIDEO_ARY,3,"aspect 4:3");
    same(menumask()&0x21,0x20,"crop options shown at 1080p, aspect ratio shown");
    for(int a=1;a<4;a++){ set(16,2,a); run(FRAME); same(t->VIDEO_ARX,a-1,"aspect choice"); same(t->VIDEO_ARY,0,"aspect choice"); }
    set(16,2,0); set(41,1,1); measure(3,2); same(shot.image.size(),216,"216 lines"); 
    auto top=shot.image; for(int i:{2,7}){ set(42,4,i); measure(3,2); int off=i<6?i*2:i*2-24; same(shot.image.size(),216,"216 lines with offset");
      int wrong=0; for(int y=0;y<216&&y<(int)shot.image.size();y++) wrong+=shot.image[y]!=board[20+off+y]; same(wrong,0,"crop offset"); }
    set(42,4,0); t->HDMI_WIDTH=1280; t->HDMI_HEIGHT=720; measure(3,2); same(shot.image.size(),256,"no crop at 720p"); same(menumask()&0x20,0,"crop options hidden at 720p");
    t->HDMI_WIDTH=1920; t->HDMI_HEIGHT=1080; set(41,1,0); set(46,2,1); measure(2,2); check(t->VIDEO_ARX>>12&&t->VIDEO_ARY>>12,"integer scaling gives sizes");
    same((t->VIDEO_ARY&4095)%256,0,"whole multiple of 256 lines"); same(menumask()&0x20,0,"no crop with integer scaling");
    set(46,2,0); io({1,0x400}); run(100); same(menumask()&0x21,1,"direct video hides aspect ratio and crop"); io({1,0});
  } else if(what=="controls"){
    load(1); run(2*FRAME);
    auto both=[&](int c,int s,const char*w){ run(100); same(t->coin,c,w); same(t->start,s,w); };
    both(0,0,"idle"); check(!t->gas1&&!t->gas2&&!t->gear1&&!t->gear2,"idle controls");
    pad(1,0x100); both(1,0,"P1 Coin"); pad(1,0x80); both(0,1,"P1 Start"); pad(1,0); pad(2,0x100); both(1,0,"P2 Coin"); pad(2,0x80); both(0,1,"P2 Start"); pad(2,0);
    pad(1,0x10); run(100); same(t->gas1,2,"P1 Accelerate"); same(t->gas2,0,"P1 only"); pad(1,0); pad(2,0x10); run(100); same(t->gas2,2,"P2 Accelerate"); same(t->gas1,0,"P2 only"); pad(2,0);
    pad(1,0x40); run(100); same(t->gear1,1,"P1 Reverse"); pad(1,0); run(100); same(t->gear1,1,"Reverse stays"); same(t->gear2,0,"P1's shifter"); pad(1,0x20); run(100); same(t->gear1,0,"P1 Drive");
    pad(1,0); pad(2,0x40); run(100); same(t->gear2,1,"P2 Reverse"); pad(2,0x20); run(100); same(t->gear2,0,"P2 Drive"); pad(2,0);
    set(22,1,1); run(100); for(int i=1;i<4;i++){ pad(1,0x20); run(100); same(t->gear1,i&1,"Drive toggles"); pad(1,0); run(100); } pad(1,0x20); run(100); pad(1,0); set(22,1,0); run(100); same(t->gear1,0,"shifter back in Drive");
    pad(1,0x20c|0); both(0,0,"up, down and a sixth button do nothing"); check(!t->gas1&&!t->gear1,"up, down and a sixth button do nothing"); pad(1,0);
    // Keyboard: MAME's keys
    struct K{int code;const char*n;}; 
    auto tap=[&](int code,auto test,const char*n){ key(code,1); run(100); check(test(),n); key(code,0); run(100); };
    tap(0x2e,[]{return t->coin&&!t->start;},"key 5 coin"); tap(0x36,[]{return t->coin&&!t->start;},"key 6 coin"); tap(0x16,[]{return t->start&&!t->coin;},"key 1 start"); tap(0x1e,[]{return t->start&&!t->coin;},"key 2 start");
    tap(0x14,[]{return t->gas1==2&&!t->gas2;},"Ctrl"); tap(0x1c,[]{return t->gas2==2&&!t->gas1;},"A"); tap(0x29,[]{return t->gear1==1;},"Space"); tap(0x11,[]{return t->gear1==0;},"Alt");
    tap(0x15,[]{return t->gear2==1;},"Q"); tap(0x1b,[]{return t->gear2==0;},"S"); both(0,0,"keys released"); check(!t->gas1&&!t->gas2,"keys released");
    // Resets
    auto resets=[&](const char*w){ run(100); check(!t->rst,w); };
    key(0x04,1); int seen=0; for(int i=0;i<60;i++){ tick(); seen|=t->rst; } check(seen,"F3 resets"); run(FRAME/10); check(!t->rst,"F3 held does not stay in reset"); key(0x04,0);
    set(0,1,1); run(20); check(t->rst,"OSD reset"); set(0,1,0); resets("OSD reset released"); io({1,2}); run(20); check(t->rst,"user button reset"); io({1,0}); resets("button released");
    // Analog pedals in every axis mode
    struct P{int mode,idle,left; }; run(100);
    for(int mode=0;mode<4;mode++) for(int p=0;p<2;p++){
      int idle=mode&2?0x7f:0; for(int i=0;i<2;i++){ if(mode&1) left_stick(i,0,idle); else right_stick(i,0,idle); } set(25,2,mode); run(100);
      auto gas=[&](int q){ return (int)(q?t->gas2:t->gas1); };
      same(gas(p),0,"pedal released"); if(mode&1) left_stick(p,0,-128); else right_stick(p,0,-128); run(200); same(gas(p),2,"pedal floored"); same(gas(1-p),0,"the other pedal still");
      if(mode&1) left_stick(p,0,idle); else right_stick(p,0,idle); run(200); same(gas(p),0,"pedal released again");
      triggers(p,255,0); run(200); same(gas(p),2,"right trigger"); same(gas(1-p),0,"right trigger is one player's"); triggers(p,0,255); run(200); same(gas(p),0,"left trigger does nothing"); triggers(p,0,0);
      for(int i=0;i<2;i++){ left_stick(i,0,0); right_stick(i,0,0); }
    }
    set(25,2,0); run(200);
    triggers(0,100,0); run(100); same(t->gas1,1,"trigger a quarter pressed: slow"); triggers(0,150,0); run(100); same(t->gas1,3,"half: medium"); triggers(0,255,0); run(100); same(t->gas1,2,"floored: fast"); triggers(0,0,0); run(200);
    // Game options
    const int dur[4]={2,1,2,0}; for(int i=0;i<4;i++){ set(20,2,i); run(4); same(t->duration,dur[i],"Game time"); } for(int i=0;i<3;i++){ set(23,2,i); run(4); same(t->tone,i,"Soundboard tone"); }
  } else if(what=="steering"){
    load(1); run(2*FRAME);
    const int steps[4]={6,8,2,4};
    run(FRAME); 
    for(int s=0;s<4;s++){ set(32,2,s); run(2*FRAME); 
      pad(1,1); turning(3*FRAME); check(abs(turn1-3*steps[s])<=1*steps[s]&&turn1>0,"P1 right: steps a frame by Sensitivity",turn1,3*steps[s]); same(turn2,0,"P1 only"); check(turn_s1>0,"the board's wheel turns a third");
      pad(1,0); pad(2,2); turning(3*FRAME); check(abs(turn2+3*steps[s])<=1*steps[s]&&turn2<0,"P2 left",turn2,-3*steps[s]); same(turn1,0,"P2 only"); pad(2,0);
      const int shift[4]={2,3,0,1}; mouse(0,5,0); turning(FRAME/2); same(turn1,5<<shift[s],"mouse right turns P1 right, like the pad"); mouse(0,0,-4); turning(FRAME/2); same(turn2,-(4<<shift[s]),"mouse down turns P2 left");
      spinner(0,3); turning(FRAME/2); same(turn1,-(3<<shift[s]),"spinner 1 turns by its count"); spinner(1,-3); turning(FRAME/2); same(turn2,3<<shift[s],"spinner 2 turns by its count"); }
    // Reports that come while the wheel still turns. Sensitivity high: 4 steps a count.
    set(32,2,0); run(FRAME); const long long LINE=7304;
    mouse(0,10,0); turning(16*LINE); int part=turn1; mouse(0,10,0); turning(FRAME/2); same(part+turn1,80,"two mouse reports 16 lines apart both count");
    mouse(0,10,0); turning(16*LINE); part=turn1; mouse(0,-15,0); turning(FRAME/2); same(part+turn1,-20,"a turn back is taken off");
    for(int n:{1,10,127}){ spinner(0,n); turning(2*FRAME); same(turn1,-std::min(4*n,511),"spinner distance"); }
    mouse(0,0,9); spinner(1,2); turning(FRAME/2); same(turn2,28,"mouse and spinner add up");
    int all=0; for(int i=0;i<6;i++){ mouse(0,127,0); turning(4*LINE); all+=turn1; } turning(2*FRAME); all+=turn1; check(all>=511&&all<=511+24,"fast movement is capped",all,511); turning(FRAME); same(turn1,0,"and the wheel stops within two frames");
  } else if(what=="wheels"){
    load(1); run(3*FRAME); key(0x174,1); turning(2*FRAME); check(turn1>=6,"right arrow"); key(0x16b,1); turning(FRAME); run(100); check(turn1<=6,"both arrows cancel"); turning(FRAME); same(turn1,0,"both arrows cancel"); key(0x174,0); turning(2*FRAME); check(turn1<=-6,"left arrow"); key(0x16b,0);
    key(0x34,1); turning(2*FRAME); check(turn2>=6,"G"); key(0x34,0); key(0x23,1); turning(2*FRAME); check(turn2<=-6,"D"); key(0x23,0);
    left_stick(0,40,0); turning(4*FRAME); check(turn1>=6&&turn1<=18,"left stick a little: some frames",turn1,12); left_stick(0,100,0); turning(4*FRAME); check(turn1>=20,"left stick far: every frame",turn1,24);
    left_stick(0,0,0); left_stick(1,-100,0); turning(4*FRAME); check(turn2<=-20,"P2 left stick",turn2,-24); left_stick(1,0,0);
    mouse(1,0,0); run(100); same(t->gas1,2,"mouse left button"); mouse(4,0,0); run(100); same(t->gear1,1,"mouse middle button"); mouse(2,0,0); run(100); same(t->gear1,0,"mouse right button"); mouse(0,0,0); run(100); same(t->gas1,0,"mouse released");
  } else if(what=="userport"){
    load(1); splitter=true; pad(1,0x100); set(37,1,1); run(40000); check(!t->coin,"USB pads off with the DB15 option");
    auto db=[&](unsigned a,unsigned b){ pad_a=a; pad_b=b; run(20000); };
    db(0,0); check(!t->coin&&!t->start&&!t->gas1&&!t->gas2,"DB15 idle"); db(0x10,0); same(t->gas1,2,"DB15 A"); same(t->gas2,0,"DB15 pad 1 only"); db(0,0x10); same(t->gas2,2,"DB15 pad 2 A");
    db(0x40,0); same(t->gear1,1,"DB15 C"); db(0x20,0); same(t->gear1,0,"DB15 B"); db(0x800,0); check(t->coin&&!t->start,"DB15 Select is Coin"); db(0,0x400); check(t->start&&!t->coin,"DB15 Start"); same(t->BUTTONS,0,"OSD not asked");
    db(0x440,0); same(t->BUTTONS,1,"DB15 Start + C opens the OSD"); db(0,0x440); same(t->BUTTONS,1,"on pad 2 too"); db(1,0); turning(2*FRAME); check(turn1>=6&&turn2==0,"DB15 right"); db(0,2); turning(2*FRAME); check(turn2<=-6&&turn1==0,"DB15 pad 2 left");
    db(0,0); set(37,1,0); run(1000); same(t->USER_OUT,0x7f,"user port free without the option"); check(t->coin,"USB pads back"); 
  } else if(what=="play"){
    // A credit, Start and the accelerator: the game must start, move and sound.
    // Pressed in the half second of quiet after reset, which deathrac_credit keeps.
    load(3); pad(1,0x100); run(2*FRAME); pad(1,0); run(2*FRAME); pad(1,0x80); run(2*FRAME); pad(1,0); check(!t->started,"not started yet");
    long long limit=now+115151515LL; while(!t->started&&now<limit) tick(); check(t->active&&t->started,"coin and Start begin a game");
    run(3*FRAME); auto before=board; pad(1,0x10); int lo=0,hi=0,diff=0; bool mono=true;
    for(long long i=0;i<6*FRAME;i++){ tick(); int l=(short)t->AUDIO_L; lo=std::min(lo,l); hi=std::max(hi,l); if(t->AUDIO_L!=t->AUDIO_R) mono=false; }
    check(hi-lo>300,"the motor sounds",hi-lo,300); check(mono,"Mixed: the same on both channels");
    for(size_t y=0;y<board.size()&&y<before.size();y++) for(size_t x=0;x<640;x++) diff+=board[y][x]!=before[y][x]; check(diff>50,"the picture moves",diff,50);
    save(dir,"play",board); set(29,1,1); int wrong=0; for(int i=0;i<200000;i++){ tick(); wrong+=(short)t->AUDIO_L!=(short)t->amp1||(short)t->AUDIO_R!=(short)t->amp2; } same(wrong,0,"One per player: P1 left, P2 right");
  } else return 2;
  printf("%s %s: %d checks, %d failed\n",bad?"FAIL":"PASS",what.c_str(),checks,bad);
  return bad!=0;
}
