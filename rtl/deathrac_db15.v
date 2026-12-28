// Two DB15 pads on the user port, through Antonio Villena's splitter: a parallel-load
// shift register read one button per clock. The bit order is the one of joydb15.v by
// Aitor Pelaez (NeuroRulez), which MiSTer's DB15 forks and JTFRAME use.
// Pins: USER_OUT[0] load (low), USER_OUT[1] clock, USER_IN[5] data, pressed = 0.
// MiSTer's user port is open drain, so the lines rise through pull-ups only. The clock is
// clk/256 (450 kHz) to give them time; a whole read still takes only 58 us.
module deathrac_db15(
 input wire clk,enable,data,
 output reg shift,load_n,
 output reg [11:0] pad1,pad2   // pressed = 1: Select Start F E D C B A up down left right
);
 reg [7:0] div;
 reg [4:0] count;
 reg [1:0] data_sr;
 initial begin shift=0;load_n=1;pad1=0;pad2=0;div=0;count=0;data_sr=2'b11; end
 always @(posedge clk) begin
  data_sr<={data_sr[0],data};
  if(!enable) begin shift<=0;load_n<=1;pad1<=0;pad2<=0;div<=0;count<=0; end
  else begin
   div<=div+8'd1;
   shift<=div[7];
   if(div==8'hff) load_n<=count!=1;     // the clock falls next: load moves away from its edge
   if(div==8'h7f) begin                 // the clock rises next, and shifts unless loading
    count<=count==25 ? 5'd0 : count+5'd1;
    case(count)
      2: pad1[7]<=!data_sr[1];   3: pad1[6]<=!data_sr[1];
      4: pad1[5]<=!data_sr[1];   5: pad1[4]<=!data_sr[1];
      6: pad1[0]<=!data_sr[1];   7: pad1[1]<=!data_sr[1];
      8: pad1[2]<=!data_sr[1];   9: pad1[3]<=!data_sr[1];
     10: pad2[0]<=!data_sr[1];  11: pad2[1]<=!data_sr[1];
     12: pad2[2]<=!data_sr[1];  13: pad2[3]<=!data_sr[1];
     14: pad1[9]<=!data_sr[1];  15: pad1[8]<=!data_sr[1];
     16: pad1[11]<=!data_sr[1]; 17: pad1[10]<=!data_sr[1];
     18: pad2[9]<=!data_sr[1];  19: pad2[8]<=!data_sr[1];
     20: pad2[11]<=!data_sr[1]; 21: pad2[10]<=!data_sr[1];
     22: pad2[7]<=!data_sr[1];  23: pad2[6]<=!data_sr[1];
     24: pad2[5]<=!data_sr[1];  25: pad2[4]<=!data_sr[1];
     default:;
    endcase
   end
  end
 end
endmodule
