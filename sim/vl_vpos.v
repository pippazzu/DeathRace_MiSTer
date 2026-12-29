// The 15 kHz picture under every CRT offset, for tools/test_vpos.py: a plain 640 x 256
// source at the board's timing, deathrac_interlace, deathrac_video and the Direct Video window.
module vl_vpos(
 input wire clk,input wire signed [3:0] h_offset,v_offset,input wire scale_en,
 output wire ce,hs,vs,de,vde
);
 reg [1:0] div=0; reg [9:0] x=0; reg [8:0] y=0;
 always @(posedge clk) begin
  div<=div+1'b1;
  if(&div) begin x<=x==831 ? 10'd0 : x+1'b1; if(x==831) y<=y==287 ? 9'd0 : y+1'b1; end
 end
 wire ihs,ivs,ihb,ivb,field,hb,vb; wire [7:0] iv;
 deathrac_interlace interlace(.clk(clk),.reset(1'b0),.ce_in(&div),.ce2_in(1'b0),.hb_in(x>=640),.vb_in(y>=256),
  .video_in(8'hff),.ce_out(ce),.ce2_out(),.hs_out(ihs),.vs_out(ivs),.hb_out(ihb),.vb_out(ivb),.field(field),.video_out(iv));
 deathrac_video position(.clk(clk),.ce(ce),.hs_in(ihs),.vs_in(ivs),.hb_in(ihb),.vb_in(ivb),.video_in(iv),
  .native_dv(1'b0),
  .h_offset(h_offset),.v_offset(v_offset),.scale(4'sd0),.scale_en(scale_en),
  .hs_out(hs),.vs_out(vs),.hb_out(hb),.vb_out(vb),.video_out());
 assign de=!hb && !vb;
 dv_window window_i(clk,ce,hs,vs,vde);
endmodule
