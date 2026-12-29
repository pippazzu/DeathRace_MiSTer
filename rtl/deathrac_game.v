// The whole game on one clock, between the board (deathrac_fpga) and MiSTer's sys/
// (Arcade-DeathRace.sv): reset, PROM download, controls, picture and speakers. No MiSTer or Quartus
// module is used here, so it simulates as it is.
module deathrac_game(
 input wire clk,                         // 115.151515 MHz
 input wire reset_req,                   // OSD, user button, PLL not locked
 // OSD
 input wire [1:0] game_time,             // 0, 2: 2 minutes, 1: 1 minute, 3: 1 1/2 minutes
 input wire drive_toggles,               // 0: Drive and Reverse buttons
 input wire [1:0] tone,                  // Warm, Dark, Bright
 input wire [1:0] pedal_axis,            // see deathrac_pedal
 input wire direct_video,
 input wire swap_video,                  // the other picture than the MRA asks for
 input wire split_speakers,
 input wire [1:0] sensitivity,
 input wire db15_en,
 input wire [3:0] h_offset,v_offset,scale,
 input wire scale_en,
 // ROM download
 input wire ioctl_download,ioctl_wr,
 input wire [15:0] ioctl_index,
 input wire [26:0] ioctl_addr,
 input wire [7:0] ioctl_dout,
 output wire downloading,
 // Controls
 input wire [8:0] joystick_0,joystick_1,
 input wire [15:0] stick_l_0,stick_l_1,stick_r_0,stick_r_1,   // {Y,X}, signed
 input wire [7:0] trigger_0,trigger_1,                        // right triggers, 0 to 255
 input wire [8:0] spinner_0,spinner_1,
 input wire [10:0] ps2_key,
 input wire [24:0] ps2_mouse,
 input wire [6:0] user_in,
 output wire [6:0] user_out,
 output wire osd_button,
 // Picture: syncs and blanks are positive
 output wire ce_pix,hsync,vsync,hblank,vblank,field,
 output wire [7:0] video,
 // Speakers
 output wire signed [15:0] snd_left,snd_right
);
localparam SYS_HZ=115151515;
wire active,started;
wire native_ce,native_ce2,native_hs,native_vs,native_hb,native_vb;
wire il_ce,il_ce2,il_hs,il_vs,il_hb,il_vb,il_field;
wire [7:0] native_mono,il_mono;
wire hsync_g,vsync_g,hblank_g,vblank_g;   // the picture chosen, before deathrac_video

// ---- Reset -------------------------------------------------------------------
// On for the whole ROM download and for four pixels after any request. The crystal and
// the interlaced picture run on, so a TV keeps its sync.
wire key_reset;
assign downloading=ioctl_download && ioctl_index==0;
reg [1:0] req_sr=2'b11;
reg [2:0] hold=3'd4;
reg rst=1;
always @(posedge clk) begin
 req_sr<={req_sr[0],reset_req};
 if(req_sr[1] || key_reset || downloading) hold<=3'd4;
 else if(native_ce && hold!=0) hold<=hold-3'd1;
 rst<=hold!=0;
end

// ---- ROM download --------------------------------------------------------------
// Byte 0: bit 0 = Death Race, bit 1 = this MRA wants the native progressive picture.
// The PROMs follow (tools/make_mra.py).
wire prom_wr=downloading && ioctl_wr;
reg game_dr=0,mra_native=0;
always @(posedge clk) if(prom_wr && ioctl_addr[11:0]==0) {mra_native,game_dr}<=ioctl_dout[1:0];

// ---- Controls ------------------------------------------------------------------
wire accel1,drive1,reverse1,accel2,drive2,reverse2,coin_btn,start_btn;
wire [1:0] dial1,dial2,steer1,steer2,gas1,gas2;
wire gear1,gear2,coin_sw,start_sw;
deathrac_inputs inputs(.clk(clk),.reset(rst),.hblank(hblank_g),.vblank(vblank_g),.vsync(vsync_g),
 .sensitivity(sensitivity),.db15_en(db15_en),.usb1(joystick_0),.usb2(joystick_1),
 .stick1_x(stick_l_0[7:0]),.stick2_x(stick_l_1[7:0]),.spinner1(spinner_0),.spinner2(spinner_1),
 .ps2_key(ps2_key),.ps2_mouse(ps2_mouse),.user_in(user_in),.user_out(user_out),.osd_button(osd_button),
 .accel1(accel1),.drive1(drive1),.reverse1(reverse1),.accel2(accel2),.drive2(drive2),.reverse2(reverse2),
 .coin(coin_btn),.start(start_btn),.dial1(dial1),.dial2(dial2),.key_reset(key_reset));
// Gas pedals: a stick or pedal axis, the player's right trigger, or the button.
deathrac_pedal pedal1(clk,rst,stick_l_0[15:8],stick_r_0[15:8],trigger_0,!accel1,pedal_axis,gas1);
deathrac_pedal pedal2(clk,rst,stick_l_1[15:8],stick_r_1[15:8],trigger_1,!accel2,pedal_axis,gas2);
deathrac_steering_div3 steering1(clk,rst,dial1,steer1);
deathrac_steering_div3 steering2(clk,rst,dial2,steer2);
deathrac_gear shifter1(clk,rst,!drive_toggles,!drive1,!reverse1,gear1);
deathrac_gear shifter2(clk,rst,!drive_toggles,!drive2,!reverse2,gear2);
// Pad Coin and Start, either player, shaped for sheet 2. See deathrac_credit.
deathrac_credit #(.SYS_HZ(SYS_HZ)) credit(clk,rst,coin_btn,start_btn,active,started,coin_sw,start_sw);
// Sheet 3 switch: 2 minutes or 1 minute grounded, or neither for 1 1/2 minutes.
wire [1:0] duration=game_time==1 ? 2'b01 : game_time==3 ? 2'b00 : 2'b10;

// ---- The board -------------------------------------------------------------------
wire signed [15:0] amp1,amp2;
deathrac_fpga #(.SYS_HZ(SYS_HZ)) game(
 .clk_sys(clk),.reset_in(rst),.coin(coin_sw),.start(start_sw),
 .time_select(duration),.steer1(steer1),.steer2(steer2),
 .gas1(gas1),.gas2(gas2),
 .gear1(gear1),.gear2(gear2),
 .ce_pixel(native_ce),.ce_pixel2(native_ce2),.hsync(native_hs),.vsync(native_vs),
 .hblank_out(native_hb),.vblank_out(native_vb),.de(),.video(native_mono),
 .game_active(active),.audio1(amp1),.audio2(amp2),.tone(tone),
 .game_dr(game_dr),.prom_wr(prom_wr),.prom_addr(ioctl_addr[11:0]),.prom_din(ioctl_dout),
 .game_started(started));

// ---- Speakers --------------------------------------------------------------------
// The cabinet has a speaker per player, and player 2's is muted in a one-player game.
// Mixed (default): both amplifiers summed, saturated, on both channels. Split: one per
// player, player 1 left and player 2 right, as the cabinet.
wire signed [16:0] amp_sum=amp1+amp2;
wire signed [15:0] amp_mono=amp_sum>17'sd32767 ? 16'sh7fff : amp_sum< -17'sd32768 ? -16'sh8000 : amp_sum[15:0];
assign snd_left=split_speakers ? amp1 : amp_mono;
assign snd_right=split_speakers ? amp2 : amp_mono;

// ---- Picture ----------------------------------------------------------------------
deathrac_interlace interlace(.clk(clk),.reset(rst),.ce_in(native_ce),.ce2_in(native_ce2),
 .hb_in(native_hb),.vb_in(native_vb),.video_in(native_mono),
 .ce_out(il_ce),.ce2_out(il_ce2),.hs_out(il_hs),.vs_out(il_vs),
 .hb_out(il_hb),.vb_out(il_vb),.field(il_field),.video_out(il_mono));
// The MRA picks the picture: the 15 kHz set gives interlaced 15.7 kHz for TVs, the
// plain set the board's own 17.3 kHz progressive picture. The OSD swaps the two.
// Switched during native VBlank.
reg native_mode=0;
always @(posedge clk) if(native_ce && (rst || native_vb)) native_mode<=mra_native^swap_video;
assign hsync_g=native_mode ? native_hs : il_hs;
assign vsync_g=native_mode ? native_vs : il_vs;
assign hblank_g=native_mode ? native_hb : il_hb;
assign vblank_g=native_mode ? native_vb : il_vb;
wire [7:0] video_g=native_mode ? native_mono : il_mono;
assign ce_pix=native_mode ? native_ce : il_ce;
assign field=!native_mode && il_field;
deathrac_video position(.clk(clk),.ce(ce_pix),
 .native_dv(native_mode && direct_video),
 .hs_in(hsync_g),.vs_in(vsync_g),.hb_in(hblank_g),.vb_in(vblank_g),.video_in(video_g),
 .h_offset(h_offset),.v_offset(v_offset),.scale(scale),.scale_en(scale_en),
 .hs_out(hsync),.vs_out(vsync),.hb_out(hblank),.vb_out(vblank),.video_out(video));
endmodule
