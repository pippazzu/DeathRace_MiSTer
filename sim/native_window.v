// Replay the board outputs recorded in the native_dv scenario.
module native_window(input wire clk,ce,native_dv,scale_en,
 input wire [3:0] h,v,flags,input wire [7:0] pixel,
 output wire hs,vs,de,vde,output wire [7:0] data);
 wire hb,vb;
 deathrac_video position(.clk(clk),.ce(ce),.native_dv(native_dv),
  .hs_in(flags[0]),.vs_in(flags[1]),.hb_in(flags[2]),.vb_in(flags[3]),.video_in(pixel),
  .h_offset(h),.v_offset(v),.scale(4'sd0),.scale_en(scale_en),
  .hs_out(hs),.vs_out(vs),.hb_out(hb),.vb_out(vb),.video_out(data));
 assign de=!hb && !vb;
 dv_window window_i(clk,ce,hs,vs,vde);
endmodule
