// Player controls: USB or DB15 pads, keyboard, mouse and spinner, merged into two cars'
// buttons and two quadrature steering wheels. Everything here is active high.
// The key map, the stick and pad emulation and their rates are those of JTFRAME
// (Jose Tejada, GPL-3.0-or-later), which this core used before.
//
// Pad bits, as in the J1 line of Arcade-DeathRace.sv: 0 right, 1 left, 2 down, 3 up,
// 4 Accelerate, 5 Drive, 6 Reverse, 7 Start, 8 Coin. The game has no up or down.
module deathrac_inputs(
 input wire clk,reset,
 input wire hblank,vblank,vsync,         // the picture paces the steering
 input wire [1:0] sensitivity,           // OSD: high, highest, lowest, low
 input wire db15_en,
 input wire [8:0] usb1,usb2,
 input wire [7:0] stick1_x,stick2_x,     // left sticks, signed
 input wire [8:0] spinner1,spinner2,     // {toggles on every report, signed movement}
 input wire [10:0] ps2_key,              // {toggle, pressed, extended, code}
 input wire [24:0] ps2_mouse,            // {toggle, dy, dx, flags}
 input wire [6:0] user_in,
 output wire [6:0] user_out,
 output reg osd_button,                  // Start + C on a DB15 pad
 output reg accel1,drive1,reverse1,
 output reg accel2,drive2,reverse2,
 output reg coin,start,                  // either player
 output wire [1:0] dial1,dial2,
 output reg key_reset                    // F3, one clock
);
 // ---- Pads ---------------------------------------------------------------
 wire db_shift,db_load_n;
 wire [11:0] db1,db2;
 deathrac_db15 db15(clk,db15_en,user_in[5],db_shift,db_load_n,db1,db2);
 assign user_out=db15_en ? {5'h1f,db_shift,db_load_n} : 7'h7f;
 reg [8:0] pad1,pad2;
 always @(posedge clk) begin
  pad1<=db15_en ? {db1[11:10],db1[6:0]} : usb1;
  pad2<=db15_en ? {db2[11:10],db2[6:0]} : usb2;
  osd_button<=db15_en && ((db1[10] && db1[6]) || (db2[10] && db2[6]));
 end

 // ---- Keyboard -----------------------------------------------------------
 reg [4:0] key1=0,key2=0;                // reverse, drive, accelerate, left, right
 reg [1:0] key_coin=0,key_start=0;
 reg key_f3=0,old_f3=0,old_key=0;
 always @(posedge clk) begin
  old_key<=ps2_key[10];
  if(old_key!=ps2_key[10]) case(ps2_key[8:0])
   9'h174: key1[0]<=ps2_key[9];          // right
   9'h16b: key1[1]<=ps2_key[9];          // left
   9'h014: key1[2]<=ps2_key[9];          // left Ctrl
   9'h011: key1[3]<=ps2_key[9];          // left Alt
   9'h029: key1[4]<=ps2_key[9];          // Space
   9'h034: key2[0]<=ps2_key[9];          // G
   9'h023: key2[1]<=ps2_key[9];          // D
   9'h01c: key2[2]<=ps2_key[9];          // A
   9'h01b: key2[3]<=ps2_key[9];          // S
   9'h015: key2[4]<=ps2_key[9];          // Q
   9'h02e: key_coin[0]<=ps2_key[9];      // 5
   9'h036: key_coin[1]<=ps2_key[9];      // 6
   9'h016: key_start[0]<=ps2_key[9];     // 1
   9'h01e: key_start[1]<=ps2_key[9];     // 2
   9'h004: key_f3<=ps2_key[9];           // F3
   default:;
  endcase
  old_f3<=key_f3;
  key_reset<=key_f3 && !old_f3;
 end

 // ---- Mouse --------------------------------------------------------------
 // Left, right and middle are player 1's Accelerate, Drive and Reverse. Moving sideways
 // turns player 1's wheel, up and down player 2's.
 reg old_mouse=0;
 reg [2:0] mouse_buttons=0;
 wire mouse_strobe=old_mouse!=ps2_mouse[24];
 always @(posedge clk) begin
  old_mouse<=ps2_mouse[24];
  if(mouse_strobe) mouse_buttons<=ps2_mouse[2:0];
 end

 // ---- Left stick as left and right ----------------------------------------
 // The further the stick, the more frames in four the direction is held.
 reg [1:0] frames=0;
 reg old_vs=0;
 always @(posedge clk) begin
  old_vs<=vsync;
  if(vsync && !old_vs) frames<=frames+2'd1;
 end
 function stick_on(input [7:0] travel,input pad,input [1:0] frame);
  if(travel[7]) stick_on=pad;
  else case(travel[6:4])
   0: stick_on=pad;
   1: stick_on=frame==0;
   2: stick_on=frame[0];
   3: stick_on=frame!=0;
   default: stick_on=1;
  endcase
 endfunction
 reg [1:0] stick1,stick2;                // left, right
 always @(posedge clk) begin
  stick1<={stick_on(~stick1_x,pad1[1],frames),stick_on(stick1_x,pad1[0],frames)};
  stick2<={stick_on(~stick2_x,pad2[1],frames),stick_on(stick2_x,pad2[0],frames)};
 end

 // ---- Merge ----------------------------------------------------------------
 // Left and right together, on a pad or on the keyboard, cancel.
 reg left1,right1,left2,right2;
 always @(posedge clk) begin
  {left1,right1}<=(&stick1 ? 2'b00 : stick1) | (&key1[1:0] ? 2'b00 : key1[1:0]);
  {left2,right2}<=(&stick2 ? 2'b00 : stick2) | (&key2[1:0] ? 2'b00 : key2[1:0]);
  {reverse1,drive1,accel1}<=pad1[6:4] | key1[4:2] | {mouse_buttons[2],mouse_buttons[1],mouse_buttons[0]};
  {reverse2,drive2,accel2}<=pad2[6:4] | key2[4:2];
  start<=pad1[7] || pad2[7] || key_start!=0;
  coin <=pad1[8] || pad2[8] || key_coin!=0;
 end

 // ---- Steering ---------------------------------------------------------------
 // speed: 0 to 3, low to high. A held direction turns the dial 2, 4, 6 or 8 steps a frame,
 // one a line from the top of the picture.
 wire [1:0] speed=sensitivity^2'b10;
 reg old_hb=1,old_vb=1;
 reg [3:0] pad_steps=0;
 wire line=!hblank && old_hb;
 wire pad_step=line && pad_steps!=0;
 always @(posedge clk) begin
  old_hb<=hblank; old_vb<=vblank;
  if(!vblank && old_vb) pad_steps<={1'b0,speed,1'b0}+4'd2;
  else if(pad_step) pad_steps<=pad_steps-4'd1;
 end
 deathrac_dial wheel1(clk,reset,line,pad_step,speed,right1,left1,spinner1,
  mouse_strobe,{ps2_mouse[4],ps2_mouse[15:8]},dial1);
 deathrac_dial wheel2(clk,reset,line,pad_step,speed,right2,left2,spinner2,
  mouse_strobe,{ps2_mouse[5],ps2_mouse[23:16]},dial2);
endmodule

// One steering wheel: quadrature from a held direction, a mouse axis or a spinner.
// forward is 00 01 11 10. Right on a pad or a mouse is forward; a positive spinner count is not.
// Every mouse or spinner report adds its movement, times 1, 2, 4 or 8 by Sensitivity, to the
// steps the wheel still owes, and the wheel turns one step a line until it owes none. It never
// owes more than MOST, about two frames of turning, so it cannot run on long after the hand stops.
module deathrac_dial(
 input wire clk,reset,line,pad_step,
 input wire [1:0] speed,
 input wire right,left,
 input wire [8:0] spinner,
 input wire mouse_strobe,input wire signed [8:0] mouse_move,
 output reg [1:0] dial
);
 localparam signed [13:0] MOST=14'sd511;
 reg signed [13:0] report=0;             // steps in the reports of this clock, forward positive
 reg signed [9:0] owed=0;
 reg old_spinner=0,step=0,forward=0;
 wire signed [7:0] spin_move=spinner[7:0];
 wire signed [13:0] mouse_steps=mouse_strobe ? mouse_move : 14'sd0;
 wire signed [13:0] spin_steps=spinner[8]!=old_spinner ? spin_move : 14'sd0;
 wire turn=line && owed!=0;
 wire signed [13:0] paid=!turn ? 14'sd0 : owed[9] ? -14'sd1 : 14'sd1;
 wire signed [13:0] total=owed+report-paid;
 always @(posedge clk) begin
  old_spinner<=spinner[8];
  report<=(mouse_steps-spin_steps)<<<speed;
  owed<=total>MOST ? MOST[9:0] : total<-MOST ? -MOST[9:0] : total[9:0];
  step<=turn || (pad_step && (right || left));
  forward<=turn ? !owed[9] : right;
  if(reset) begin dial<=0; owed<=0; end
  else if(step) dial<=forward ? {dial[0],~dial[1]} : {~dial[0],dial[1]};
 end
endmodule
