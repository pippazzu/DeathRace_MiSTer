// See vl_vpos.v. Usage: vl_vpos [quiet]. For each CRT offset and scale setting, counts the
// picture rows of each field, those outside the Direct Video window and those that meet VSync.
#include "Vvl_vpos.h"
#include <cstdio>
double sc_time_stamp(){ return 0; }
int main(int argc,char**){
  int bad=0,sets=0;
  for(int scale=0;scale<2;scale++) for(int v=-8;v<8;v++) for(int h:{-8,0,7}){
    Vvl_vpos t; t.h_offset=h&15; t.v_offset=v&15; t.scale_en=scale;
    int de=0,vs=0,hs=0,rows=0,cut=0,hit=0,field=0,since=0,front=0,back=0,wide=0; bool c=false,o=false,first=false;
    int r[2]={0,0},k[2]={0,0},m[2]={0,0},fr[2]={0,0},ba[2]={0,0};
    while(field<14){                        // fields; the last two count
      t.clk=0; t.eval(); t.clk=1; t.eval(); if(!t.ce) continue;
      if(t.hs&&!hs) since++;
      if(t.de&&!de){ c=o=false; wide=0; if(first){ back=since; first=false; } }
      if(t.de){ wide++; c|=!t.vde; o|=t.vs; }
      if(!t.de&&de){ rows++; cut+=c; hit+=o; front=since; if(wide!=640) bad++; }
      if(t.vs&&!vs){ if(field>=12){ int f=field-12; r[f]=rows; k[f]=cut; m[f]=hit; fr[f]=since-front; ba[f]=back; } field++; rows=cut=hit=0; since=0; first=true; }
      de=t.de; vs=t.vs; hs=t.hs;
    }
    sets++; bool fail=r[0]+r[1]!=467||k[0]||k[1]||m[0]||m[1]; bad+=fail;
    if(h==0&&argc<2) printf("scale %d V %+d: rows %d+%d, cut %d+%d, in VSync %d+%d, HSyncs before VSync %d %d, after %d %d%s\n",scale,v,r[0],r[1],k[0],k[1],m[0],m[1],fr[0],fr[1],ba[0],ba[1],fail?"  FAIL":"");
  }
  printf("%s vertical position: %d settings, %d with rows lost or VSync in the picture\n",bad?"FAIL":"PASS",sets,bad); return bad!=0;
}
