// The picture window of Direct Video: sys_top.v's own rule, copied. It counts HSyncs from
// the end of VSync and closes three lines before the next one, so a VSync too close to the
// picture cuts rows off. Simulation only.
module dv_window(input wire clk,ce_pix,hs,vs,output reg vde);
 reg [12:0] vsz=0,vcnt=0,vcnt_l=0,vcnt_ll=0;
 reg old_hs=0,old_vs=0;
 initial vde=0;
 always @(posedge clk) if(ce_pix) begin
  old_hs<=hs;
  if(~old_hs && hs) begin
   old_vs<=vs;
   if(~&vcnt) vcnt<=vcnt+1'd1;
   if(~old_vs & vs) begin
    if(vcnt!=vcnt_ll || vcnt<vcnt_l) vsz<=vcnt;
    vcnt_l<=vcnt; vcnt_ll<=vcnt_l;
   end
   if(old_vs & ~vs) vcnt<=0;
   if(vcnt==1) vde<=1;
   if(vcnt==vsz-3) vde<=0;
  end
 end
endmodule
