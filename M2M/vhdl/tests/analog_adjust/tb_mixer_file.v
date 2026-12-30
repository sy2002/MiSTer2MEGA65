`timescale 1ns/1ps
// Sends mixer_in.txt of mixer_file.vhd through the real video_mixer.sv with the scandoubler on, and
// writes mixer_out.txt. The core shows a white picture. A pixel of it lasts CE clocks. Run by
// check_analog_pins.py.
module tb_mixer_file;
parameter LD = 1;      // video_mixer LINEDOUBLER
parameter SD = 1;      // scandoubler on
parameter CE = 4;      // clocks per pixel

reg clk = 0;
always #5 clk = ~clk;

reg  [3:0] in = 4'b0011;      // HSYNC, VSYNC, HBLANK, VBLANK
reg  [7:0] pixel = 0;
integer    clock = 0;
wire [7:0] R, G, B;
wire       VS, HS, DE, CE_PIXEL;
wire [21:0] gamma_bus;

video_mixer #(.LINEDOUBLER(LD)) dut (
   .CLK_VIDEO(clk), .CE_PIXEL(CE_PIXEL), .ce_pix(pixel == 0), .scandoubler(SD != 0), .hq2x(1'b0),
   .gamma_bus(gamma_bus), .R(8'hFF), .G(8'hFF), .B(8'hFF),
   .HSync(in[3]), .VSync(in[2]), .HBlank(in[1]), .VBlank(in[0]),
   .HDMI_FREEZE(1'b0), .freeze_sync(),
   .VGA_R(R), .VGA_G(G), .VGA_B(B), .VGA_VS(VS), .VGA_HS(HS), .VGA_DE(DE));

integer   f_in, f_out, n;
reg [3:0] value;
reg [2:0] last = 3'b000;
wire [2:0] out = {HS === 1'b1, VS === 1'b1, DE === 1'b1};

always @(posedge clk) begin
   clock <= clock + 1;
   pixel <= (pixel == CE - 1) ? 8'd0 : pixel + 1'd1;
   if (out !== last) $fwrite(f_out, "%0d %b\n", clock, out);
   last <= out;
end

initial begin
   f_in  = $fopen("mixer_in.txt", "r");
   f_out = $fopen("mixer_out.txt", "w");
   while ($fscanf(f_in, "%d %b\n", n, value) == 2) begin
      in <= value;
      repeat (n) @(posedge clk);
   end
   $fclose(f_out);
   $finish;
end
endmodule
