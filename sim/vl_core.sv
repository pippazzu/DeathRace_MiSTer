// The whole core as sys_top sees it: emu with the real hps_io, video_mixer and video_freak
// of sys/, for sim/vl_core.cpp. Only the PLL is replaced. Run by tools/test_mister_integration.py.
module pll(input wire refclk,rst,output wire outclk_0,locked);
 assign outclk_0=refclk; assign locked=1'b1;
endmodule
module vl_core(
 input wire clk,RESET,
 input wire [15:0] io_din,input wire io_strobe,io_enable,fp_enable,output wire [15:0] io_dout,
 input wire [11:0] HDMI_WIDTH,HDMI_HEIGHT,
 input wire [6:0] USER_IN,output wire [6:0] USER_OUT,
 output wire CE_PIXEL,VGA_HS,VGA_VS,VGA_DE,VGA_F1,output wire [7:0] VGA_R,VGA_G,VGA_B,
 output wire [1:0] VGA_SL,BUTTONS,output wire [12:0] VIDEO_ARX,VIDEO_ARY,
 output wire LED_USER,output wire [15:0] AUDIO_L,AUDIO_R,
 output wire new_vmode,vde,                       // the picture window of Direct Video
 // Inside the game
 output wire rst,game_dr,native,ce_native,hs_native,vs_native,hb_native,vb_native,output wire [7:0] video_native,
 output wire coin,start,active,started,gear1,gear2,output wire [1:0] gas1,gas2,dial1,dial2,steer1,steer2,tone,duration,
 output wire signed [15:0] amp1,amp2
);
 wire [45:0] HPS_BUS;
 // MiSTer's own measurement of the picture, as sys_top wires it with the HDMI clock on clk.
 assign HPS_BUS[45:38]={VGA_F1,1'b0,1'b0,clk,CE_PIXEL,VGA_DE,VGA_HS,VGA_VS};
 assign HPS_BUS[35:33]={fp_enable,io_enable,io_strobe};
 assign HPS_BUS[31:16]=io_din;
 assign io_dout=HPS_BUS[15:0];
 emu emu(.CLK_50M(clk),.RESET(RESET),.HPS_BUS(HPS_BUS),.HDMI_WIDTH(HDMI_WIDTH),.HDMI_HEIGHT(HDMI_HEIGHT),
  .USER_IN(USER_IN),.USER_OUT(USER_OUT),.CE_PIXEL(CE_PIXEL),.VGA_HS(VGA_HS),.VGA_VS(VGA_VS),.VGA_DE(VGA_DE),.VGA_F1(VGA_F1),
  .VGA_R(VGA_R),.VGA_G(VGA_G),.VGA_B(VGA_B),.VGA_SL(VGA_SL),.BUTTONS(BUTTONS),.VIDEO_ARX(VIDEO_ARX),.VIDEO_ARY(VIDEO_ARY),
  .LED_USER(LED_USER),.AUDIO_L(AUDIO_L),.AUDIO_R(AUDIO_R));
 dv_window dv_window(clk,CE_PIXEL,VGA_HS,VGA_VS,vde);
 assign new_vmode=emu.new_vmode;
 assign rst=emu.game.rst,game_dr=emu.game.game_dr,native=emu.game.native_mode;
 assign ce_native=emu.game.native_ce,hs_native=emu.game.native_hs,vs_native=emu.game.native_vs,hb_native=emu.game.native_hb,vb_native=emu.game.native_vb,video_native=emu.game.native_mono;
 assign coin=emu.game.coin_btn,start=emu.game.start_btn,active=emu.game.active,started=emu.game.started;
 assign gear1=emu.game.gear1,gear2=emu.game.gear2,gas1=emu.game.gas1,gas2=emu.game.gas2;
 assign dial1=emu.game.dial1,dial2=emu.game.dial2,steer1=emu.game.steer1,steer2=emu.game.steer2;
 assign tone=emu.game.tone,duration=emu.game.duration,amp1=emu.game.amp1,amp2=emu.game.amp2;
endmodule
