`timescale 1ns/1ps
// deathrac_db15 on a model of the DB15 splitter: two chained shift registers, on lines that
// MiSTer's user port only pulls low, so they rise slowly (600 ns here). Every button of both
// pads alone, then random mixes.
// iverilog -g2012 -s tb_db15 sim/tb_db15.v rtl/deathrac_db15.v
module tb_db15;
 reg clk=0; always #4.342 clk=~clk;
 reg [11:0] p1=0,p2=0; reg en=0;                       // pressed = 1
 // chain order after load, first bit out first: see joydb15.v
 function [23:0] chain(input [11:0] a,b); chain=~{b[4],b[5],b[6],b[7],b[10],b[11],b[8],b[9],a[10],a[11],a[8],a[9],b[3],b[2],b[1],b[0],a[3],a[2],a[1],a[0],a[4],a[5],a[6],a[7]}; endfunction
 // slow edges on the open drain lines: 600 ns to rise
 wire s_dr,l_dr; reg s_pin=1,l_pin=1; integer sup=0,lup=0;
 always @(posedge clk) begin if(!s_dr) begin s_pin<=0;sup<=0; end else if(sup<69) sup<=sup+1; else s_pin<=1;
  if(!l_dr) begin l_pin<=0;lup<=0; end else if(lup<69) lup<=lup+1; else l_pin<=1; end
 reg [23:0] sr=~0;
 always @(posedge s_pin or negedge l_pin) if(!l_pin) sr<=chain(p1,p2); else sr<=#30 {1'b1,sr[23:1]};
 wire [11:0] d1,d2;
 deathrac_db15 dut(clk,en,sr[0],s_dr,l_dr,d1,d2);
 integer i,bad=0;
 initial begin
  #20000 if(d1||d2||!l_dr) $fatal(1,"active while off"); en=1;
  for(i=0;i<60;i=i+1) begin p1=i<24?(i<12?1<<i:0):$random;p2=i<24?(i<12?0:1<<(i-12)):$random; #130000;
   if(d1!==p1||d2!==p2) begin bad=bad+1; $display("new: wanted %h %h got %h %h",p1,p2,d1,d2); end
  end
  if(bad) $display("FAIL %0d",bad); else $display("PASS DB15 pads: every button, 600 ns rise time");
  $finish; end
endmodule
