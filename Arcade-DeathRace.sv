//============================================================================
//  Death Race / Destruction Derby (Exidy, 1975-76) for MiSTer, on MiSTer-devel's
//  Template_MiSTer. The game is rtl/deathrac_game.v; this file is the Template's emu:
//  hps_io and the OSD, the PLL, the scandoubler and the HDMI crop. sys/ is unchanged.
//
//  This program is free software: you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation, either version 3 of the License, or (at your option)
//  any later version.
//============================================================================

module emu
(
	`include "sys/emu_ports.vh"
);

///////// Ports this core does not use /////////

assign ADC_BUS  = 'Z;
assign {UART_RTS, UART_TXD, UART_DTR} = 0;
assign {SD_SCK, SD_MOSI, SD_CS} = 'Z;
assign {SDRAM_DQ, SDRAM_A, SDRAM_BA, SDRAM_CLK, SDRAM_CKE, SDRAM_DQML, SDRAM_DQMH, SDRAM_nWE, SDRAM_nCAS, SDRAM_nRAS, SDRAM_nCS} = 'Z;
assign {DDRAM_CLK, DDRAM_BURSTCNT, DDRAM_ADDR, DDRAM_DIN, DDRAM_BE, DDRAM_RD, DDRAM_WE} = '0;

assign VGA_SCALER    = 0;
assign VGA_DISABLE   = 0;
assign HDMI_FREEZE   = 0;
assign HDMI_BLACKOUT = 0;
assign HDMI_BOB_DEINT = 0;

assign LED_DISK  = 0;
assign LED_POWER = 0;

///////// OSD /////////
// The status bits and v,5 are those of the JTFRAME builds, so settings saved with one
// still hold. Bit 28 was an old test option: do not use it.
// menumask: 0 direct video, 2 CRT scale off, 5 crop possible.

`include "build_id.v"
localparam CONF_STR = {
	"DeathRace;;",
	"P1,Video;",
	"P1O[56:53],CRT H offset,0,+1,+2,+3,+4,+5,+6,+7,-8,-7,-6,-5,-4,-3,-2,-1;",
	"P1O[60:57],CRT V offset,0,+1,+2,+3,+4,+5,+6,+7,-8,-7,-6,-5,-4,-3,-2,-1;",
	"P1O[48],CRT scale enable,Off,On;",
	"H2P1O[52:49],CRT scale factor,0,+1,+2,+3,+4,+5,+6,+7,-8,-7,-6,-5,-4,-3,-2,-1;",
	"P1-;",
	"P1O[5:3],Scandoubler Fx,None,N/A,CRT 25%,CRT 50%,CRT 75%;",
	"H0P1O[17:16],Aspect ratio,Original,Full screen,[ARC1],[ARC2];",
	"P1O[47:46],Scale,Normal,V-Integer,Narrower HV-Integer,Wider HV-Integer;",
	"d5P1O[41],Vertical Crop,Disabled,216p(5x);",
	"d5P1O[45:42],Crop Offset,0,2,4,8,10,12,-12,-10,-8,-6,-4,-2;",
	"-;",
	"O[21:20],Game time,2 minutes,1 minute,2 minutes,1 1/2 minutes;",
	"O[22],Shifter,Drive + Reverse buttons,Drive button toggles;",
	"O[24:23],Soundboard tone,Warm,Dark,Bright;",
	"O[26:25],Accelerator axis,Right stick,Left stick,Right Y pedal,Left Y pedal;",
	"O[27],Video output,As MRA,Other (15kHz/Native);",
	"O[29],Speakers,Mixed (both channels),One per player;",
	"O[33:32],Sensitivity,high,highest,lowest,low;",
	"O[37],User port,Off,DB15 Joystick;",
	"R[0],Reset;",
	"J1,Accelerate,Drive,Reverse,Start,Coin;",
	"v,5;",
	"V,v",`BUILD_DATE
};

wire         forced_scandoubler, direct_video;
wire   [1:0] buttons;
wire [127:0] status;
wire  [21:0] gamma_bus;
wire  [10:0] ps2_key;
wire  [24:0] ps2_mouse;
wire         ioctl_download, ioctl_wr;
wire  [15:0] ioctl_index;
wire  [26:0] ioctl_addr;
wire   [7:0] ioctl_dout;
wire  [31:0] joystick_0, joystick_1;
wire  [15:0] joystick_l_analog_0, joystick_l_analog_1, joystick_r_analog_0, joystick_r_analog_1;
wire   [7:0] joystick_rt_analog_0, joystick_rt_analog_1;
wire   [8:0] spinner_0, spinner_1;
reg          crop_ok = 0;
reg          new_vmode = 0;

hps_io #(.CONF_STR(CONF_STR)) hps_io
(
	.clk_sys(clk_sys),
	.HPS_BUS(HPS_BUS),
	.EXT_BUS(),
	.gamma_bus(gamma_bus),

	.forced_scandoubler(forced_scandoubler),
	.direct_video(direct_video),
	.video_rotated(1'b0),
	.new_vmode(new_vmode),

	.buttons(buttons),
	.status(status),
	.status_menumask({10'd0, crop_ok, 2'b00, ~status[48], 1'b0, direct_video}),

	.ioctl_download(ioctl_download),
	.ioctl_index(ioctl_index),
	.ioctl_wr(ioctl_wr),
	.ioctl_addr(ioctl_addr),
	.ioctl_dout(ioctl_dout),
	.ioctl_wait(1'b0),

	.joystick_0(joystick_0),
	.joystick_1(joystick_1),
	.joystick_l_analog_0(joystick_l_analog_0),
	.joystick_l_analog_1(joystick_l_analog_1),
	.joystick_r_analog_0(joystick_r_analog_0),
	.joystick_r_analog_1(joystick_r_analog_1),
	.joystick_rt_analog_0(joystick_rt_analog_0),
	.joystick_rt_analog_1(joystick_rt_analog_1),
	.spinner_0(spinner_0),
	.spinner_1(spinner_1),

	.ps2_key(ps2_key),
	.ps2_mouse(ps2_mouse)
);

///////// Clock /////////
// 115.151515 MHz (50 MHz x 76 / 33): eight clocks to the board's crystal period.

wire clk_sys, pll_locked;
pll pll
(
	.refclk(CLK_50M),
	.rst(0),
	.outclk_0(clk_sys),
	.locked(pll_locked)
);

///////// Game /////////

wire       ce_pix, hsync, vsync, hblank, vblank;
wire [7:0] video;
wire       osd_button, downloading;
wire signed [15:0] snd_left, snd_right;

deathrac_game game
(
	.clk(clk_sys),
	.reset_req(RESET | status[0] | buttons[1] | ~pll_locked),

	.game_time(status[21:20]),
	.drive_toggles(status[22]),
	.tone(status[24:23]),
	.pedal_axis(status[26:25]),
	.direct_video(direct_video),
	.swap_video(status[27]),
	.split_speakers(status[29]),
	.sensitivity(status[33:32]),
	.db15_en(status[37]),
	.h_offset(status[56:53]),
	.v_offset(status[60:57]),
	.scale_en(status[48]),
	.scale(status[52:49]),

	.ioctl_download(ioctl_download),
	.ioctl_index(ioctl_index),
	.ioctl_wr(ioctl_wr),
	.ioctl_addr(ioctl_addr),
	.ioctl_dout(ioctl_dout),
	.downloading(downloading),

	.joystick_0(joystick_0[8:0]),
	.joystick_1(joystick_1[8:0]),
	.stick_l_0(joystick_l_analog_0),
	.stick_l_1(joystick_l_analog_1),
	.stick_r_0(joystick_r_analog_0),
	.stick_r_1(joystick_r_analog_1),
	.trigger_0(joystick_rt_analog_0),
	.trigger_1(joystick_rt_analog_1),
	.spinner_0(spinner_0),
	.spinner_1(spinner_1),
	.ps2_key(ps2_key),
	.ps2_mouse(ps2_mouse),
	.user_in(USER_IN),
	.user_out(USER_OUT),
	.osd_button(osd_button),

	.ce_pix(ce_pix),
	.hsync(hsync),
	.vsync(vsync),
	.hblank(hblank),
	.vblank(vblank),
	.field(VGA_F1),
	.video(video),

	.snd_left(snd_left),
	.snd_right(snd_right)
);

assign BUTTONS  = {1'b0, osd_button};
assign LED_USER = downloading;

assign AUDIO_S   = 1;
assign AUDIO_L   = snd_left;
assign AUDIO_R   = snd_right;
assign AUDIO_MIX = 0;

///////// Video /////////
// video_mixer, not arcade_video: arcade_video moves VSync onto an HSync, which would take
// away the half line that makes the 15 kHz picture interlaced. HQ2x is left out, as before.

wire [2:0] fx = status[5:3];
wire [2:0] sl = fx ? fx - 1'd1 : 3'd0;
wire       video_de;

assign CLK_VIDEO = clk_sys;
assign VGA_SL    = sl[1:0];

video_mixer #(.LINE_LENGTH(644), .GAMMA(1)) video_mixer
(
	.CLK_VIDEO(clk_sys),
	.ce_pix(ce_pix),
	.CE_PIXEL(CE_PIXEL),

	.scandoubler(|fx | forced_scandoubler),
	.hq2x(1'b0),
	.gamma_bus(gamma_bus),

	.R(video),
	.G(video),
	.B(video),

	.HSync(hsync),
	.VSync(vsync),
	.HBlank(hblank),
	.VBlank(vblank),

	.HDMI_FREEZE(1'b0),
	.freeze_sync(),

	.VGA_R(VGA_R),
	.VGA_G(VGA_G),
	.VGA_B(VGA_B),
	.VGA_VS(VGA_VS),
	.VGA_HS(VGA_HS),
	.VGA_DE(video_de)
);

// Direct Video: MiSTer tells the scaler where the picture stands, but measures it again only
// when the picture changes size. A CRT offset moves the syncs alone, so report it here, once a
// frame at most: hps_io lets the new sync settle before MiSTer reads it.
always @(posedge clk_sys) begin
	reg [7:0] offsets = 0;
	reg       old_vs = 0;

	old_vs <= vsync;
	if (vsync && !old_vs) begin
		offsets <= status[60:53];
		if (direct_video && offsets != status[60:53]) new_vmode <= ~new_vmode;
	end
end

// Aspect ratio, integer scaling and the 216-line crop for 1080p.
wire [1:0] ar = status[17:16];
wire [3:0] crop_sel = status[45:42];
reg [11:0] crop_size = 0;
reg  [4:0] crop_off = 0;

always @(posedge clk_sys) begin
	crop_ok   <= HDMI_WIDTH == 1920 && HDMI_HEIGHT == 1080 && !fx && !forced_scandoubler && !status[47:46] && !direct_video;
	crop_size <= (crop_ok && status[41]) ? 12'd216 : 12'd0;
	crop_off  <= (crop_sel < 6) ? {crop_sel, 1'b0} : {crop_sel, 1'b0} - 5'd24;
end

video_freak video_freak
(
	.CLK_VIDEO(clk_sys),
	.CE_PIXEL(CE_PIXEL),
	.VGA_VS(VGA_VS),
	.HDMI_WIDTH(HDMI_WIDTH),
	.HDMI_HEIGHT(HDMI_HEIGHT),
	.VGA_DE(VGA_DE),
	.VIDEO_ARX(VIDEO_ARX),
	.VIDEO_ARY(VIDEO_ARY),

	.VGA_DE_IN(video_de),
	.ARX(!ar ? 12'd4 : {10'd0, ar - 2'd1}),
	.ARY(!ar ? 12'd3 : 12'd0),
	.CROP_SIZE(crop_size),
	.CROP_OFF(crop_off),
	.SCALE({1'b0, status[47:46]})
);

endmodule
