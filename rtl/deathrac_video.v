// CRT position and width (OSD page Video). Both pictures pass through here, the board's
// own and the interlaced one, one sample late.
//
// Position: the sync pulses are measured from the start of the picture and played back
// moved by the offset, two samples or one line a step. The two fields of an interlaced
// frame are measured apart, so the half line between their VSyncs survives.
// Width: the line before is drawn again from a line buffer, (64+scale)/64 of a sample at a
// time from the middle of the picture out, so + is narrower and - wider. VSync then comes
// one line later too. The idea of both is JTFRAME's (Jose Tejada, GPL-3.0-or-later).
module deathrac_video(
 input wire native_dv,
 input wire clk,ce,
 input wire hs_in,vs_in,hb_in,vb_in,
 input wire [7:0] video_in,
 input wire signed [3:0] h_offset,v_offset,scale,
 input wire scale_en,
 output reg hs_out,vs_out,hb_out,vb_out,
 output reg [7:0] video_out
);
 initial begin hs_out=0;vs_out=0;hb_out=1;vb_out=1;video_out=0; end
 reg old_hb=1,old_hs=0,old_vs=0,line_vb=1,field=0;
 reg [9:0] last_x=0,last_y=0;
 wire line_start=!hb_in && old_hb;
 wire top=line_start && !vb_in && line_vb;          // first line of the picture
 wire [9:0] x=line_start ? 10'd0 : last_x+10'd1;    // of the sample on the inputs
 wire [9:0] y=top ? 10'd0 : line_start ? last_y+10'd1 : last_y;
 wire now=field^top;

 // ---- Sync ----------------------------------------------------------------
 reg [9:0] hs_x=0,hs_len=0,hs_left=0,vs_left=0;
 reg [9:0] vs_x[0:1],vs_y[0:1],vs_len[0:1];
 integer i;
 initial for(i=0;i<2;i=i+1) begin vs_x[i]=0;vs_y[i]=0;vs_len[i]=0; end
 wire [9:0] dx={{5{h_offset[3]}},h_offset,1'b0};
 // Native VSync begins at the bottom edge. Direct Video needs two more
 // lines, plus eight so the earliest CRT offset still shows all 256 rows.
 wire [9:0] dy={{6{v_offset[3]}},v_offset}+{9'd0,scale_en}+(native_dv ? 10'd10 : 10'd0);
 always @(posedge clk) if(ce) begin
  old_hb<=hb_in; old_hs<=hs_in; old_vs<=vs_in;
  last_x<=x; last_y<=y; field<=now;
  if(line_start) line_vb<=vb_in;
  if(hs_in && !old_hs) hs_x<=x;
  if(!hs_in && old_hs) hs_len<=x-hs_x;
  if(vs_in && !old_vs) begin vs_x[now]<=x; vs_y[now]<=y; end
  if(!vs_in && old_vs) vs_len[now]<=y-vs_y[now];
  if(x==hs_x+dx && hs_len!=0) begin hs_out<=1; hs_left<=hs_len-10'd1; end
  else if(hs_left!=0) hs_left<=hs_left-10'd1;
  else hs_out<=0;
  if(x==vs_x[now]+dx) begin
   if(y==vs_y[now]+dy && vs_len[now]!=0) begin vs_out<=1; vs_left<=vs_len[now]-10'd1; end
   else if(vs_left!=0) vs_left<=vs_left-10'd1;
   else vs_out<=0;
  end
 end

 // ---- Width ---------------------------------------------------------------
 (* ramstyle = "M10K, no_rw_check" *) reg [7:0] lines[0:2047];
 reg bank=0,rd_bank=0;                   // line being written, line being shown
 reg [9:0] width=0;                      // samples in the picture
 reg signed [16:0] pos=0,pos_start=0;    // place in the shown line, 1/64 sample
 reg [7:0] rd=0;
 wire wr_bank=bank^line_start;
 wire signed [10:0] src=pos[16:6];
 wire in_line=!src[10] && src[9:0]<width;
 wire signed [7:0] pos_step=8'sd64+scale;
 always @(posedge clk) begin
  if(ce && !hb_in) lines[{wr_bank,x}]<=video_in;
  rd<=lines[{rd_bank,src[9:0]}];
 end
 always @(posedge clk) if(ce) begin
  bank<=wr_bank;
  if(hb_in && !old_hb) width<=x;
  pos_start<=-($signed({1'b0,width[9:1]})*scale);
  if(hb_in) begin rd_bank<=bank; pos<=pos_start; end
  else pos<=pos+pos_step;
  hb_out<=hb_in;
  if(line_start) vb_out<=scale_en ? line_vb : vb_in;
  video_out<=!scale_en ? video_in : (!hb_in && in_line) ? rd : 8'd0;
 end
endmodule
