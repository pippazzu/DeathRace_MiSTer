// Usage: Vnative_window trace [baseline]. The optional argument disables the native DV correction.
#include "Vnative_window.h"
#include <cstdio>
#include <vector>
double sc_time_stamp(){ return 0; }
int main(int argc,char **argv){
  if(argc<2) return 2;
  constexpr int N=832*288;
  std::vector<unsigned char> trace(2*N),picture;
  FILE *in=fopen(argv[1],"rb");
  if(!in || fread(trace.data(),2,N,in)!=N) return 2;
  fclose(in);
  // Start at the first active sample following vertical blank.
  int start=0;
  while(start<N && ((trace[start*2]&8)||!(trace[2*((start+N-1)%N)]&8))) start++;
  if(start==N) return 2;
  for(int x=0;x<832&&(trace[start*2]&12);x++) start=(start+1)%N;
  if(trace[start*2]&12) return 2;
  for(int j=0;j<N;j++){
    int i=(j+start)%N;
    if(!(trace[2*i]&12)) picture.push_back(trace[2*i+1]);
  }
  if(picture.size()!=640*256) return 2;
  Vnative_window t;
  t.native_dv=argc==2;
  int failures=0,sets=0;
  for(int scale:{0,1}) for(int h:{-8,0,7}) for(int v=-8;v<=7;v++){
    t.scale_en=scale; t.h=h&15; t.v=v&15;
    int count=0,cut=0,hit=0,wrong=0,lines=0,sync=0;
    bool last=false;
    for(int frame=0;frame<6;frame++) for(int j=0;j<N;j++){
      int i=(start+j)%N;
      t.flags=trace[2*i]; t.pixel=trace[2*i+1];
      // One idle clock suffices for the synchronous line-buffer read.
      for(int ce=0;ce<=1;ce++){
        t.ce=ce; t.clk=0; t.eval(); t.clk=1; t.eval();
      }
      if(frame!=5) continue;
      sync+=t.hs && !last; last=t.hs;
      if(t.de){
        lines+=(j%832==0); cut+=!t.vde; hit+=t.vs;
        wrong+=count>=int(picture.size())||t.data!=picture[count]; count++;
      }
    }
    bool bad=count!=640*256||lines!=256||sync!=288||wrong||cut||hit;
    failures+=bad; sets++;
    printf("%d,%d,%d,%d,%d,%d,%d,%d,%d\n",scale,h,v,lines,count,cut,hit,wrong,sync);
  }
  fprintf(stderr,"%d settings, %d failures\n",sets,failures);
  return failures!=0;
}
