// ----------------------------------------------------------------------------------------------------
// tb_audio_out: MiSTer's output stage audio_out.v ("Audio improvements") as av_pipeline.vhd uses it
//
// The stage is the real M2M/vhdl/av_pipeline/audio_out.v with M2M/vhdl/controllers/MiSTer/iir_filter.v.
// Its generic and its inputs come from tb_audio_out_params.vh, which stage.py writes from the sources
// (av_pipeline.vhd, framework.vhd, globals.vhd) before every run.
//
// Models: the sound source puts out a new value P_SOURCE_RATE times per second. The consumer stands
// for HDMI and for the AK4432: it takes one sample every P_CONS_DIV clocks.
//
// The bench only records. stage.py judges the two files that it writes:
//   samples.txt   one line per sample of the consumer: index, core_l, core_r, al, ar
//   changes.txt   the clock numbers at which the output of the stage changed, inside the tone window
//
// Details: README.md in this folder
//
// done by sy2002 in 2026 and licensed under GPL v3
// ----------------------------------------------------------------------------------------------------

`timescale 1ns/1ps

module tb_audio_out;

`include "tb_audio_out_params.vh"

   reg clk = 1'b0;
   always #5 clk = ~clk;            // everything here counts clocks, so the period does not matter

   reg         reset  = 1'b1;
   reg  [15:0] core_l = 16'd0;
   reg  [15:0] core_r = 16'd0;
   wire [15:0] al;
   wire [15:0] ar;

   audio_out #(.CLK_RATE(P_CLK_RATE)) dut
   (
      .reset       (reset),
      .clk         (clk),
      .sample_rate (P_SAMPLE_RATE),
      .flt_rate    (P_FLT_RATE),
      .cx          (P_CX),
      .cx0         (P_CX0),
      .cx1         (P_CX1),
      .cx2         (P_CX2),
      .cy0         (P_CY0),
      .cy1         (P_CY1),
      .cy2         (P_CY2),
      .att         (P_ATT),
      .mix         (P_MIX),
      .is_signed   (P_IS_SIGNED),
      .core_l      (core_l),
      .core_r      (core_r),
      .alsa_l      (16'd0),
      .alsa_r      (16'd0),
      .al          (al),
      .ar          (ar)
   );

   // The FPGA starts every register at 0. A simulator starts the ones without a reset and without an
   // initial value at X, and the filters would keep that X for ever.
   initial begin
      dut.cl = 16'd0;
      dut.cr = 16'd0;
      dut.IIR_filter.inp   = 16'd0;
      dut.IIR_filter.inp_m = 16'd0;
      dut.IIR_filter.out_l = 16'd0;
      dut.IIR_filter.out_r = 16'd0;
      dut.IIR_filter.out_m = 16'd0;
      dut.IIR_filter.out   = 32'd0;
      dut.dcb_l.x1 = 40'd0;
      dut.dcb_l.y  = 40'd0;
      dut.dcb_r.x1 = 40'd0;
      dut.dcb_r.y  = 40'd0;
      dut.audmix_l.a1 = 17'd0;
      dut.audmix_l.a2 = 17'd0;
      dut.audmix_l.a3 = 17'd0;
      dut.audmix_l.a4 = 17'd0;
      dut.audmix_l.pre_out = 16'd0;
      dut.audmix_l.out     = 16'd0;
      dut.audmix_r.a1 = 17'd0;
      dut.audmix_r.a2 = 17'd0;
      dut.audmix_r.a3 = 17'd0;
      dut.audmix_r.a4 = 17'd0;
      dut.audmix_r.pre_out = 16'd0;
      dut.audmix_r.out     = 16'd0;
   end

   localparam real TWO_PI = 6.283185307179586;

   integer     n       = 0;         // clock number
   integer     src_acc = 0;         // makes the sample tick of the sound source
   integer     cons    = 0;         // divider of the consumer
   integer     k       = 0;         // sample number of the consumer
   integer     fd_s;
   integer     fd_c;
   integer     vl;
   integer     vr;
   real        t;
   reg  [31:0] out_q = 32'd0;

   initial begin
      fd_s = $fopen("samples.txt", "w");
      fd_c = $fopen("changes.txt", "w");
   end

   always @(posedge clk) begin
      n <= n + 1;
      if (n == P_RESET_CLOCKS - 1)
         reset <= 1'b0;

      // The sound source: tones up to P_K_TONE_END, then silence, then a step of both offsets
      src_acc = src_acc + P_SOURCE_RATE;
      if (src_acc >= P_CLK_RATE) begin
         src_acc = src_acc - P_CLK_RATE;
         t = $itor(n) / $itor(P_CLK_RATE);
         if (n < P_K_TONE_END * P_CONS_DIV) begin
            vl = P_DC_L + $rtoi($floor(P_A_L1 * $sin(TWO_PI * P_F_L1 * t)
                                     + P_A_L2 * $sin(TWO_PI * P_F_L2 * t) + 0.5));
            vr = P_DC_R + $rtoi($floor(P_A_R1 * $sin(TWO_PI * P_F_R1 * t) + 0.5));
         end else if (n < P_K_STEP * P_CONS_DIV) begin
            vl = P_DC_L;
            vr = P_DC_R;
         end else begin
            vl = P_DC_L + P_STEP_L;
            vr = P_DC_R + P_STEP_R;
         end
         core_l <= vl[15:0];
         core_r <= vr[15:0];
      end

      // When does the stage hand out a new sample?
      out_q <= {al, ar};
      if ({al, ar} !== out_q && k >= P_K_WIN && k < P_K_WIN + P_N_WIN)
         $fdisplay(fd_c, "%0d", n);

      // The consumer
      if (cons == P_CONS_PHASE) begin
         $fdisplay(fd_s, "%0d %0d %0d %0d %0d", k, $signed(core_l), $signed(core_r), $signed(al), $signed(ar));
         k = k + 1;
         if (k == P_K_END) begin
            $fclose(fd_s);
            $fclose(fd_c);
            $display("TB: done after %0d clocks", n);
            $finish;
         end
      end
      cons = cons + 1;
      if (cons == P_CONS_DIV)
         cons = 0;
   end

endmodule
