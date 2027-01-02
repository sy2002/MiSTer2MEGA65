`timescale 1ns/1ps
// Sends mixer_in.txt of mixer_play.vhd through the real video_mixer.sv, and writes mixer_out.txt.
// Run by check_demo_vga.py.
module tb_mixer_play;
parameter LD = 1;      // video_mixer LINEDOUBLER

reg clk = 0;
always #5 clk = ~clk;

integer     clock = 0;            // number of the next rising edge, as in mixer_play.vhd
integer     first, distance;      // pixel enables
reg         sd = 0;
reg  [3:0]  sync = 4'b0011;       // HSYNC, VSYNC, HBLANK, VBLANK
reg  [23:0] color = 0;
reg         ce = 0;
wire [7:0]  R, G, B;
wire        VS, HS, DE, CE_PIXEL;
wire [21:0] gamma_bus;

video_mixer #(.LINEDOUBLER(LD)) dut (
   .CLK_VIDEO(clk), .CE_PIXEL(CE_PIXEL), .ce_pix(ce), .scandoubler(sd), .hq2x(1'b0),
   .gamma_bus(gamma_bus), .R(color[23:16]), .G(color[15:8]), .B(color[7:0]),
   .HSync(sync[3]), .VSync(sync[2]), .HBlank(sync[1]), .VBlank(sync[0]),
   .HDMI_FREEZE(1'b0), .freeze_sync(),
   .VGA_R(R), .VGA_G(G), .VGA_B(B), .VGA_VS(VS), .VGA_HS(HS), .VGA_DE(DE));

integer     f_in, f_out, at, n;
reg  [4:0]  next_bits;           // scandoubler and sync
reg  [23:0] next_color;
reg  [26:0] last = 27'h7FFFFFF;
wire [26:0] out = {HS === 1'b1, VS === 1'b1, DE === 1'b1, (DE === 1'b1) ? {known(R), known(G), known(B)} : 24'd0};

// 0 for a bit that has no value yet
function [7:0] known(input [7:0] value);
   integer i;
   for (i = 0; i < 8; i = i + 1) known[i] = (value[i] === 1'b1);
endfunction

initial begin
   f_in  = $fopen("mixer_in.txt", "r");
   f_out = $fopen("mixer_out.txt", "w");
   n = $fscanf(f_in, "%d %d\n", first, distance);
   n = $fscanf(f_in, "%d %b %h\n", at, next_bits, next_color);
   // The inputs change at the falling edge, so that the mixer sees them at the next rising edge
   while (n == 3) begin
      @(negedge clk);
      if (out !== last) $fwrite(f_out, "%0d %h\n", clock, {1'b0, out});
      last = out;
      ce = (clock >= first) && ((clock - first) % distance == 0);
      if (clock == at) begin
         {sd, sync, color} = {next_bits, next_color};
         n = $fscanf(f_in, "%d %b %h\n", at, next_bits, next_color);
      end
      clock = clock + 1;
   end
   $fclose(f_out);
   $finish;
end
endmodule
