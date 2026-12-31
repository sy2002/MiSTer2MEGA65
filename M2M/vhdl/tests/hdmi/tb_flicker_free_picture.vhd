----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: a few pictures of a core with flicker-free on their way to HDMI
--
-- The real framework.vhd, av_pipeline.vhd, digital_pipeline.vhd and scaler with the
-- timing of a real HDMI mode, the raster of the demo core (720 x 288 pixels in
-- 864 x 313) and a frame buffer that is as slow as the real one. An HDMI frame takes
-- about a minute of simulation. So the bench does not wait until the control loop has
-- found its place, it starts the core there: G_AHEAD tenths of a line before the scaler
-- reads the first line.
--
-- The red and the lower half of the blue channel hold the number of the line, green and
-- the upper half of blue the number of the pixel, both from 1 on: a border is black. In
-- the first pixel of a line the number of the pixel is that of the picture instead.
-- The bench prints a line for each HDMI frame:
--
--    FRAME rows=<line>:<picture>,... columns=<first> <last> missing=<pixels> high=<n> low=<n> top=<n> distance=<n>
--
-- rows: what the first visible pixel of each row shows. columns: the first and the last pixel of the core in
-- the row in the middle, and how many are missing between them. top and distance as in scaler_accesses.vhd.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library std;
use std.env.all;
use std.textio.all;

library work;
use work.video_modes_pkg.all;

entity tb_flicker_free_picture is
   generic (
      G_MODE     : natural;                -- position in video_mode_type
      G_ZOOM     : natural := 0;           -- 1: "Zoom-in"
      G_SIZE     : natural := 0;           -- number of the size in HDMI_VIEW for "Zoom-in"
      G_CLOCK_PS : positive := 37037;      -- two of them are a pixel of the core: 27 MHz
      G_AHEAD    : natural;                -- tenths of a line of the core
      G_FRAMES   : positive := 5
   );
end entity tb_flicker_free_picture;

architecture simulation of tb_flicker_free_picture is

   constant C_TIMING    : video_modes_t      := C_VIDEO_MODES(G_MODE).TIMING;
   constant C_RECT      : hdmi_output_rect_t := make_hdmi_output_rect(C_VIDEO_MODES(G_MODE).MODE, C_HDMI_FIT_LEGACY);
   constant C_HDMI_LINE : time := (1 ms / (C_TIMING.CLK_KHZ * C_TIMING.CTS_FRAC_D + C_TIMING.CTS_FRAC_N)) *
                                  ((C_TIMING.H_PIXELS + C_TIMING.H_FP + C_TIMING.H_PULSE + C_TIMING.H_BP) * C_TIMING.CTS_FRAC_D);
   constant C_CORE_LINE : time := 2 * 864 * (G_CLOCK_PS * 1 ps);

   signal video_clk  : std_logic := '0';
   signal hdmi_clk   : std_logic := '0';
   signal hr_clk     : std_logic := '0';
   signal rst        : std_logic := '1';

   signal ce         : std_logic := '0';
   signal hblank     : std_logic := '1';
   signal vblank     : std_logic := '1';
   signal hs         : std_logic := '0';
   signal vs         : std_logic := '0';
   signal red, green, blue : std_logic_vector(7 downto 0) := (others => '0');

   signal readdata      : std_logic_vector(15 downto 0) := (others => '0');
   signal readdatavalid : std_logic := '0';
   signal waitrequest   : std_logic := '0';

   signal zoom       : std_logic;
   signal hdmi_vs    : std_logic;
   signal top        : integer := 0;       -- of the frame that runs
   signal distance   : integer := 0;

begin

   i_box : entity work.framework_box;

   video_clk <= not video_clk after (G_CLOCK_PS * 1 ps) / 2;
   hdmi_clk  <= not hdmi_clk  after (500 us * C_TIMING.CTS_FRAC_D) / (C_TIMING.CLK_KHZ * C_TIMING.CTS_FRAC_D + C_TIMING.CTS_FRAC_N);
   hr_clk    <= not hr_clk    after 5 ns;
   rst       <= '0' after 500 ns;
   zoom      <= '1' when G_ZOOM = 1 else '0';
   hdmi_vs   <= <<signal .tb_flicker_free_picture.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_video_overlay.vga_vs_i : std_logic>>;

   p_video : process
      variable picture : natural := 1;

      procedure pixel(x, y : natural) is
         variable number : natural;
      begin
         number := x + 1;
         if x = 0 then
            number := picture;
         end if;
         hblank <= '1' when x >= 720 else '0';
         vblank <= '1' when y >= 288 else '0';
         hs     <= '1' when x >= 732 and x < 795 else '0';
         vs     <= '1' when y >= 291 and y < 294 else '0';
         red    <= std_logic_vector(to_unsigned((y + 1) mod 256, 8));
         green  <= std_logic_vector(to_unsigned(number mod 256, 8));
         blue   <= std_logic_vector(to_unsigned(number / 256, 4) & to_unsigned((y + 1) / 256, 4));
         ce     <= '1';
         wait until falling_edge(video_clk);
         ce     <= '0';
         wait until falling_edge(video_clk);
      end procedure pixel;
   begin
      -- From the vertical sync of HDMI to the first read access: the scaler begins three lines above the picture
      wait until hdmi_vs = '1' and hdmi_vs'event and hdmi_vs'last_value = '0';
      wait for (C_TIMING.V_PULSE + C_TIMING.V_BP + C_RECT.V_MIN - 3) * C_HDMI_LINE + 313 * C_CORE_LINE -
               G_AHEAD * C_CORE_LINE / 10;
      wait until falling_edge(video_clk);
      loop
         for y in 0 to 312 loop
            for x in 0 to 863 loop
               pixel(x, y);
            end loop;
         end loop;
         picture := picture + 1;
      end loop;
   end process p_video;

   p_drive : process (all)
   begin
      <<signal .tb_flicker_free_picture.i_box.video_clk_i    : std_logic>> <= force video_clk;
      <<signal .tb_flicker_free_picture.i_box.video_rst_i    : std_logic>> <= force rst;
      <<signal .tb_flicker_free_picture.i_box.video_ce_i     : std_logic>> <= force ce;
      <<signal .tb_flicker_free_picture.i_box.video_hblank_i : std_logic>> <= force hblank;
      <<signal .tb_flicker_free_picture.i_box.video_vblank_i : std_logic>> <= force vblank;
      <<signal .tb_flicker_free_picture.i_box.video_hs_i     : std_logic>> <= force hs;
      <<signal .tb_flicker_free_picture.i_box.video_vs_i     : std_logic>> <= force vs;
      <<signal .tb_flicker_free_picture.i_box.video_fl_i     : std_logic>> <= force '0';
      <<signal .tb_flicker_free_picture.i_box.video_red_i    : std_logic_vector(7 downto 0)>> <= force red;
      <<signal .tb_flicker_free_picture.i_box.video_green_i  : std_logic_vector(7 downto 0)>> <= force green;
      <<signal .tb_flicker_free_picture.i_box.video_blue_i   : std_logic_vector(7 downto 0)>> <= force blue;

      <<signal .tb_flicker_free_picture.i_box.qnice_video_mode_i : video_mode_type>> <= force C_VIDEO_MODES(G_MODE).MODE;
      <<signal .tb_flicker_free_picture.i_box.qnice_zoom_crop_i  : std_logic>> <= force zoom;
      <<signal .tb_flicker_free_picture.i_box.qnice_hdmi_view_size_i : std_logic_vector(1 downto 0)>> <=
         force std_logic_vector(to_unsigned(G_SIZE, 2));

      -- instead of the clock generators, the arbiter and QNICE, which are empty here
      <<signal .tb_flicker_free_picture.i_box.i_framework.hdmi_clk             : std_logic>> <= force hdmi_clk;
      <<signal .tb_flicker_free_picture.i_box.i_framework.hdmi_rst             : std_logic>> <= force rst;
      <<signal .tb_flicker_free_picture.i_box.i_framework.qnice_clk            : std_logic>> <= force video_clk;
      <<signal .tb_flicker_free_picture.i_box.i_framework.hr_clk               : std_logic>> <= force hr_clk;
      <<signal .tb_flicker_free_picture.i_box.i_framework.hr_rst               : std_logic>> <= force rst;
      <<signal .tb_flicker_free_picture.i_box.i_framework.hr_dig_readdata      : std_logic_vector(15 downto 0)>> <= force readdata;
      <<signal .tb_flicker_free_picture.i_box.i_framework.hr_dig_readdatavalid : std_logic>> <= force readdatavalid;
      <<signal .tb_flicker_free_picture.i_box.i_framework.hr_dig_waitrequest   : std_logic>> <= force waitrequest;
      -- the scaler takes the nearest pixel, without a filter
      <<signal .tb_flicker_free_picture.i_box.i_framework.qnice_ascal_mode     : std_logic_vector(4 downto 0)>> <= force "00000";
   end process p_drive;

   -- The frame buffer: 16 bits per clock, 12 clocks before the first word of a read and 9 after a write, like
   -- the SDRAM. It also measures the distance between the two sides.
   p_memory : process (hr_clk)
      alias write      is <<signal .tb_flicker_free_picture.i_box.i_framework.hr_dig_write      : std_logic>>;
      alias read       is <<signal .tb_flicker_free_picture.i_box.i_framework.hr_dig_read       : std_logic>>;
      alias address    is <<signal .tb_flicker_free_picture.i_box.i_framework.hr_dig_address    : std_logic_vector(31 downto 0)>>;
      alias writedata  is <<signal .tb_flicker_free_picture.i_box.i_framework.hr_dig_writedata  : std_logic_vector(15 downto 0)>>;
      alias burstcount is <<signal .tb_flicker_free_picture.i_box.i_framework.hr_dig_burstcount : std_logic_vector(7 downto 0)>>;
      constant C_WORDS   : natural := 2**20;
      type memory_t is array(0 to C_WORDS - 1) of natural range 0 to 2**16 - 1;
      variable memory    : memory_t := (others => 0);
      variable w_addr    : natural := 0;
      variable w_left    : natural := 0;
      variable r_addr    : natural := 0;
      variable r_left    : natural := 0;
      variable delay     : natural := 0;
      variable writer    : natural := 0;       -- address of the last block
      variable last_read : natural := 0;
      variable picture_end : natural := 0;     -- address of the last block of a picture
      variable following : boolean := false;
      variable smallest  : integer := 0;
   begin
      if rising_edge(hr_clk) then
         readdatavalid <= '0' after 1 ns;
         if delay > 0 then
            delay := delay - 1;
            if delay = 0 and r_left = 0 then
               waitrequest <= '0' after 1 ns;
            end if;
         elsif r_left > 0 then
            readdata      <= std_logic_vector(to_unsigned(memory(r_addr), 16)) after 1 ns;
            readdatavalid <= '1' after 1 ns;
            r_addr        := (r_addr + 1) mod C_WORDS;
            r_left        := r_left - 1;
            if r_left = 0 then
               waitrequest <= '0' after 1 ns;
            end if;
         elsif waitrequest = '0' and rst = '0' then
            if write = '1' then
               if w_left = 0 then
                  w_addr := to_integer(unsigned(address(19 downto 0)));
                  w_left := to_integer(unsigned(burstcount));
                  if w_addr < writer then
                     picture_end := writer;
                     following   := false;
                  end if;
                  writer := w_addr;
                  if writer >= picture_end then
                     following := false;
                  end if;
               end if;
               memory(w_addr) := to_integer(unsigned(writedata));
               w_addr := (w_addr + 1) mod C_WORDS;
               w_left := w_left - 1;
               if w_left = 0 then
                  delay       := 9;
                  waitrequest <= '1' after 1 ns;
               end if;
            elsif read = '1' then
               r_addr      := to_integer(unsigned(address(19 downto 0)));
               r_left      := to_integer(unsigned(burstcount));
               delay       := 12;
               waitrequest <= '1' after 1 ns;
               if r_addr = 0 and last_read /= 0 then
                  top       <= writer;
                  smallest  := writer;
                  following := writer < picture_end;
               elsif following then
                  smallest  := minimum(smallest, writer - r_addr);
               end if;
               last_read := r_addr;
               distance  <= smallest;
            end if;
         end if;
      end if;
   end process p_memory;

   p_check : process
      alias o_r  is <<signal .tb_flicker_free_picture.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_video_overlay.vga_red_i   : std_logic_vector(7 downto 0)>>;
      alias o_g  is <<signal .tb_flicker_free_picture.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_video_overlay.vga_green_i : std_logic_vector(7 downto 0)>>;
      alias o_b  is <<signal .tb_flicker_free_picture.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_video_overlay.vga_blue_i  : std_logic_vector(7 downto 0)>>;
      alias o_de is <<signal .tb_flicker_free_picture.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_video_overlay.vga_de_i    : std_logic>>;
      alias o_vs is <<signal .tb_flicker_free_picture.i_box.i_framework.i_av_pipeline.i_digital_pipeline.i_video_overlay.vga_vs_i    : std_logic>>;
      alias high is <<signal .tb_flicker_free_picture.i_box.hr_high_o : std_logic>>;
      alias low  is <<signal .tb_flicker_free_picture.i_box.hr_low_o  : std_logic>>;
      variable l             : line;
      variable x, y          : natural;
      variable value, column : natural;
      variable first, last, missing : natural;
      variable seen          : boolean;
      variable vs_d          : std_logic := '0';
   begin
      wait until rst = '0';
      for frame in 1 to G_FRAMES loop
         write(l, string'("FRAME rows="));
         x       := 0;
         y       := 0;
         first   := 0;
         last    := 0;
         missing := 0;
         seen    := false;
         loop
            wait until rising_edge(hdmi_clk);
            if o_de = '1' then
               x      := x + 1;
               value  := to_integer(unsigned(o_b(3 downto 0))) * 256 + to_integer(unsigned(o_r));
               column := to_integer(unsigned(o_b(7 downto 4))) * 256 + to_integer(unsigned(o_g));
               if value /= 0 then
                  if not seen then
                     write(l, integer'image(value) & ":" & integer'image(column) & ",");
                  end if;
                  if y = C_TIMING.V_PIXELS / 2 and column /= last then
                     if first = 0 then
                        first := x;
                     elsif column > last + 1 and last > 1 then
                        missing := missing + column - last - 1;
                     end if;
                     last := column;
                  end if;
                  seen := true;
               end if;
            elsif x /= 0 then
               if not seen then
                  write(l, string'("0:0,"));
               end if;
               x    := 0;
               y    := y + 1;
               seen := false;
            end if;
            exit when o_vs = '1' and vs_d = '0';
            vs_d := o_vs;
         end loop;
         vs_d := '1';
         write(l, " columns=" & integer'image(first) & "," & integer'image(last) & " missing=" & integer'image(missing) &
                  " high=" & std_logic'image(high) & " low=" & std_logic'image(low) &
                  " top=" & integer'image(top) & " distance=" & integer'image(distance));
         writeline(output, l);
      end loop;
      finish;
   end process p_check;

end architecture simulation;
