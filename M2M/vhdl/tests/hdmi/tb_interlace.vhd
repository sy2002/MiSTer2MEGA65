----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: an interlaced picture on its way through the scaler
--
-- Sends small pictures into the video ports of framework.vhd and looks at what the
-- real scaler makes of them, in three phases:
--
--    0  progressive pictures, video_fl_i does not change
--    1  the two fields of one still picture in turn, video_fl_i changes with each field
--    2  progressive pictures again
--
-- The red channel holds the number of the line in the whole picture. The output has
-- exactly as many rows as the two fields together, so row 5 has to show line 5.
-- The bench prints the red values of the rows of every HDMI frame, and for the second
-- half of phase 0 a checksum of all pixels and one of all writes into the frame buffer.
-- test_interlace.py makes the output small and checks the lines.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library std;
use std.env.all;
use std.textio.all;

entity tb_interlace is
   generic (
      G_PHASES : positive := 3
   );
end entity tb_interlace;

architecture simulation of tb_interlace is

   constant C_DX     : natural := 128;        -- visible pixels of the core's picture
   constant C_DY     : natural := 24;         -- visible lines of a field
   constant C_HTOTAL : natural := 160;
   constant C_VTOTAL : natural := 32;

   signal video_clk  : std_logic := '0';
   signal hdmi_clk   : std_logic := '0';
   signal hr_clk     : std_logic := '0';
   signal rst        : std_logic := '1';

   signal phase      : natural range 0 to 2 := 0;
   signal field      : std_logic := '0';

   signal hblank     : std_logic := '1';
   signal vblank     : std_logic := '1';
   signal hs         : std_logic := '0';
   signal vs         : std_logic := '0';
   signal red        : std_logic_vector(7 downto 0) := (others => '0');
   signal green      : std_logic_vector(7 downto 0) := (others => '0');

   signal readdata      : std_logic_vector(15 downto 0) := (others => '0');
   signal readdatavalid : std_logic := '0';
   signal waitrequest   : std_logic := '0';

   -- Two checksums (FNV-1a), from the fifth frame on. Before that the scaler of a simulation is not settled:
   -- its registers start with 'U' and not with '0', which looks like a change of video_fl_i.
   signal summing    : boolean := false;
   signal sum_pixels : unsigned(31 downto 0) := x"811C9DC5";
   signal sum_writes : unsigned(31 downto 0) := x"811C9DC5";

   pure function mix(sum : unsigned(31 downto 0); value : natural) return unsigned is
   begin
      return resize((sum xor to_unsigned(value, 32)) * to_unsigned(16777619, 32), 32);
   end function mix;

begin

   i_box : entity work.framework_box;

   video_clk <= not video_clk after 20 ns;
   hdmi_clk  <= not hdmi_clk  after 18.5 ns;
   hr_clk    <= not hr_clk    after 5 ns;
   rst       <= '0' after 500 ns;

   -- What the core sends. In phase 1 a field holds every second line of the picture: the lines 0, 2, 4
   -- and so on while the flag is '0', and the lines 1, 3, 5 while it is '1'.
   p_video : process
      variable pictures : natural := 0;
   begin
      for y in 0 to C_VTOTAL - 1 loop
         for x in 0 to C_HTOTAL - 1 loop
            wait until falling_edge(video_clk);
            hblank <= '1' when x >= C_DX else '0';
            vblank <= '1' when y >= C_DY else '0';
            hs     <= '1' when x >= C_DX + 8 and x < C_DX + 16 else '0';
            vs     <= '1' when y >= C_DY + 3 and y < C_DY + 6 else '0';
            red    <= std_logic_vector(to_unsigned(y, 8));
            green  <= std_logic_vector(to_unsigned((x * 7 + y * 13 + pictures * 31) mod 256, 8));
            if phase = 1 then
               red   <= std_logic_vector(to_unsigned(2 * y, 8));
               green <= std_logic_vector(to_unsigned((x * 7) mod 256, 8));
               if field = '1' then
                  red <= std_logic_vector(to_unsigned(2 * y + 1, 8));
               end if;
            end if;
            if y = C_DY + 3 and x = 0 then
               field <= not field when phase = 1 else '0';
            end if;
         end loop;
      end loop;
      pictures := pictures + 1;
   end process p_video;

   p_drive : process (all)
   begin
      <<signal .tb_interlace.i_box.video_clk_i    : std_logic>> <= force video_clk;
      <<signal .tb_interlace.i_box.video_rst_i    : std_logic>> <= force rst;
      <<signal .tb_interlace.i_box.video_ce_i     : std_logic>> <= force '1';
      <<signal .tb_interlace.i_box.video_hblank_i : std_logic>> <= force hblank;
      <<signal .tb_interlace.i_box.video_vblank_i : std_logic>> <= force vblank;
      <<signal .tb_interlace.i_box.video_hs_i     : std_logic>> <= force hs;
      <<signal .tb_interlace.i_box.video_vs_i     : std_logic>> <= force vs;
      <<signal .tb_interlace.i_box.video_fl_i     : std_logic>> <= force field;
      <<signal .tb_interlace.i_box.video_red_i    : std_logic_vector(7 downto 0)>> <= force red;
      <<signal .tb_interlace.i_box.video_green_i  : std_logic_vector(7 downto 0)>> <= force green;

      -- instead of the clock generators, the arbiter and QNICE, which are empty here
      <<signal .tb_interlace.i_box.i_framework.hdmi_clk             : std_logic>> <= force hdmi_clk;
      <<signal .tb_interlace.i_box.i_framework.hdmi_rst             : std_logic>> <= force rst;
      <<signal .tb_interlace.i_box.i_framework.qnice_clk            : std_logic>> <= force video_clk;
      <<signal .tb_interlace.i_box.i_framework.hr_clk               : std_logic>> <= force hr_clk;
      <<signal .tb_interlace.i_box.i_framework.hr_rst               : std_logic>> <= force rst;
      <<signal .tb_interlace.i_box.i_framework.hr_dig_readdata      : std_logic_vector(15 downto 0)>> <= force readdata;
      <<signal .tb_interlace.i_box.i_framework.hr_dig_readdatavalid : std_logic>> <= force readdatavalid;
      <<signal .tb_interlace.i_box.i_framework.hr_dig_waitrequest   : std_logic>> <= force waitrequest;
      -- the scaler takes the nearest pixel, without a filter
      <<signal .tb_interlace.i_box.i_framework.qnice_ascal_mode     : std_logic_vector(4 downto 0)>> <= force "00000";
   end process p_drive;

   -- The frame buffer: takes a word in each clock, and answers a read after a few clocks. Its outputs change
   -- a little after the clock, because the clock itself reaches the framework some delta cycles later.
   -- digital_pipeline.vhd drives only 22 bits of the address.
   p_memory : process (hr_clk)
      alias write      is <<signal .tb_interlace.i_box.i_framework.hr_dig_write      : std_logic>>;
      alias read       is <<signal .tb_interlace.i_box.i_framework.hr_dig_read       : std_logic>>;
      alias address    is <<signal .tb_interlace.i_box.i_framework.hr_dig_address    : std_logic_vector(31 downto 0)>>;
      alias writedata  is <<signal .tb_interlace.i_box.i_framework.hr_dig_writedata  : std_logic_vector(15 downto 0)>>;
      alias burstcount is <<signal .tb_interlace.i_box.i_framework.hr_dig_burstcount : std_logic_vector(7 downto 0)>>;
      type memory_t is array(0 to 2**16 - 1) of std_logic_vector(15 downto 0);
      variable memory  : memory_t := (others => (others => '0'));
      variable w_addr  : natural := 0;
      variable w_left  : natural := 0;
      variable r_addr  : natural := 0;
      variable r_left  : natural := 0;
      variable r_delay : natural := 0;
   begin
      if rising_edge(hr_clk) then
         -- the scaler knows its addresses after the first vertical sync of the core
         assert now < 200 us or (write = '0' and read = '0') or not is_x(address(21 downto 0))
            report "an address with undefined bits" severity failure;
         readdatavalid <= '0' after 1 ns;
         if r_left > 0 then
            if r_delay > 0 then
               r_delay := r_delay - 1;
            else
               readdata      <= memory(r_addr) after 1 ns;
               readdatavalid <= '1' after 1 ns;
               r_addr        := r_addr + 1;
               r_left        := r_left - 1;
            end if;
            waitrequest <= '1' after 1 ns when r_left > 0 else '0' after 1 ns;
         elsif waitrequest = '0' and rst = '0' then
            if write = '1' then
               if w_left = 0 then
                  w_addr := to_integer(unsigned(address(21 downto 0)));
                  w_left := to_integer(unsigned(burstcount));
               end if;
               memory(w_addr) := writedata;
               if summing then
                  sum_writes <= mix(mix(sum_writes, w_addr), to_integer(unsigned(writedata)));
               end if;
               w_addr := w_addr + 1;
               w_left := w_left - 1;
            elsif read = '1' then
               r_addr      := to_integer(unsigned(address(21 downto 0)));
               r_left      := to_integer(unsigned(burstcount));
               r_delay     := 10;
               waitrequest <= '1' after 1 ns;
            end if;
         end if;
      end if;
   end process p_memory;

   p_check : process
      alias o_r  is <<signal .tb_interlace.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_video_overlay.vga_red_i   : std_logic_vector(7 downto 0)>>;
      alias o_g  is <<signal .tb_interlace.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_video_overlay.vga_green_i : std_logic_vector(7 downto 0)>>;
      alias o_de is <<signal .tb_interlace.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_video_overlay.vga_de_i    : std_logic>>;
      alias o_vs is <<signal .tb_interlace.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_video_overlay.vga_vs_i    : std_logic>>;
      variable l : line;
      variable x : natural;

      procedure frame(number : natural) is
      begin
         write(l, "FRAME phase=" & integer'image(number) & " rows=");
         loop
            wait until rising_edge(hdmi_clk);
            exit when o_vs = '0';
         end loop;
         x := 0;
         loop
            wait until rising_edge(hdmi_clk);
            exit when o_vs = '1';
            if o_de = '1' then
               x := x + 1;
               if x = C_DX / 2 then
                  write(l, integer'image(to_integer(unsigned(o_r))) & ",");
               end if;
               if summing then
                  sum_pixels <= mix(sum_pixels, to_integer(unsigned(o_r)) * 256 + to_integer(unsigned(o_g)));
               end if;
            else
               x := 0;
            end if;
         end loop;
         writeline(output, l);
      end procedure frame;
   begin
      wait until rst = '0';
      for number in 0 to G_PHASES - 1 loop
         phase <= number;
         for i in 1 to 7 loop
            summing <= number = 0 and i > 4;
            frame(number);
         end loop;
         summing <= false;
         if number = 0 then
            write(l, "SUM pixels=" & to_hstring(sum_pixels) & " writes=" & to_hstring(sum_writes));
            writeline(output, l);
         end if;
      end loop;
      finish;
   end process p_check;

end architecture simulation;
