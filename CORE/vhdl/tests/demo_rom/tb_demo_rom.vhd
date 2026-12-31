----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: the ROM of the demo core, from the bus of QNICE to the picture
--
-- Loads files into MEGA65_Core as the firmware does it (HANDLE_CRTROM_M in
-- M2M/rom/crts-and-roms.asm), and looks at the ball in the next picture of the core.
-- "files.txt" has a line for each step:
--
--    L <picture> <number of bytes> <bytes in hex>    load a file
--    U <picture>                                     unload it
--    N <picture>                                     do nothing
--
-- <picture> is 1 if the bench shall look at the ball in the next picture, otherwise 0:
-- this takes nearly all of the time. The bench prints for each step
--
--    STEP answer=<PARSEST> error=<PARSEE1> status=<STATUS> early=<the core got "loaded" before the file was complete>
--         head=<which bytes of the head were right> text=<error text up to its end, a blank is _>
--    RAM <what QNICE reads back, up to 256 bytes>                       after a file
--    BALL <200 colors, from the upper left to the lower right corner>   with a picture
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
use work.globals.all;

entity tb_demo_rom is
end entity tb_demo_rom;

architecture simulation of tb_demo_rom is

   -- CRTROM_CSR_... in M2M/rom/sysdef.asm
   constant C_CSR     : natural := 16#FFFF#;
   constant C_STATUS  : natural := 16#000#;
   constant C_FS_LO   : natural := 16#001#;
   constant C_FS_HI   : natural := 16#002#;
   constant C_PARSEST : natural := 16#010#;
   constant C_PARSEE1 : natural := 16#011#;
   constant C_TEXT    : natural := 16#100#;
   constant C_ST_IDLE : natural := 0;
   constant C_ST_LDNG : natural := 1;
   constant C_ST_OK   : natural := 3;

   -- The place of the ball in the picture while the game waits for its start
   constant C_X       : natural := 360;
   constant C_Y       : natural := 144;

   signal qnice_clk   : std_logic := '1';
   signal qnice_rst   : std_logic := '1';
   signal dev_id      : std_logic_vector(15 downto 0) := (others => '0');
   signal dev_addr    : std_logic_vector(27 downto 0) := (others => '0');
   signal dev_data    : std_logic_vector(15 downto 0) := (others => '0');
   signal dev_ce      : std_logic := '0';
   signal dev_we      : std_logic := '0';

begin

   i_box : entity work.core_box;

   qnice_clk <= not qnice_clk after 10 ns;

   p_drive : process (all)
   begin
      <<signal .tb_demo_rom.i_box.qnice_clk_i       : std_logic>> <= force qnice_clk;
      <<signal .tb_demo_rom.i_box.qnice_rst_i       : std_logic>> <= force qnice_rst;
      <<signal .tb_demo_rom.i_box.main_reset_core_i : std_logic>> <= force qnice_rst;
      <<signal .tb_demo_rom.i_box.qnice_dev_id_i    : std_logic_vector(15 downto 0)>> <= force dev_id;
      <<signal .tb_demo_rom.i_box.qnice_dev_addr_i  : std_logic_vector(27 downto 0)>> <= force dev_addr;
      <<signal .tb_demo_rom.i_box.qnice_dev_data_i  : std_logic_vector(15 downto 0)>> <= force dev_data;
      <<signal .tb_demo_rom.i_box.qnice_dev_ce_i    : std_logic>> <= force dev_ce;
      <<signal .tb_demo_rom.i_box.qnice_dev_we_i    : std_logic>> <= force dev_we;
   end process p_drive;

   p_firmware : process
      alias    rst    is <<signal .tb_demo_rom.i_box.main_rst_o : std_logic>>;
      alias    answer is <<signal .tb_demo_rom.i_box.qnice_dev_data_o : std_logic_vector(15 downto 0)>>;
      alias    wait_o is <<signal .tb_demo_rom.i_box.qnice_dev_wait_o : std_logic>>;
      alias    clk    is <<signal .tb_demo_rom.i_box.video_clk_o : std_logic>>;
      alias    ce     is <<signal .tb_demo_rom.i_box.video_ce_o : std_logic>>;
      alias    hblank is <<signal .tb_demo_rom.i_box.video_hblank_o : std_logic>>;
      alias    vblank is <<signal .tb_demo_rom.i_box.video_vblank_o : std_logic>>;
      alias    red    is <<signal .tb_demo_rom.i_box.video_red_o : std_logic_vector(7 downto 0)>>;
      alias    green  is <<signal .tb_demo_rom.i_box.video_green_o : std_logic_vector(7 downto 0)>>;
      alias    blue   is <<signal .tb_demo_rom.i_box.video_blue_o : std_logic_vector(7 downto 0)>>;
      alias    loaded is <<signal .tb_demo_rom.i_box.i_core.main_demo_rom_loaded : std_logic>>;
      alias    head   is <<signal .tb_demo_rom.i_box.i_core.i_demo_rom.head_ok : std_logic_vector(0 to 3)>>;
      file     f_in   : text open read_mode is "files.txt";
      variable l_in   : line;
      variable l      : line;
      variable what   : character;
      variable look   : natural;
      variable early  : std_logic;
      variable count  : natural;
      variable byte   : std_logic_vector(7 downto 0);
      variable value  : natural;
      variable x, y   : natural;

      -- QNICE reads and writes at the falling edge of its clock
      procedure bus_access(window, offset : natural; write : boolean; data : natural) is
      begin
         wait until rising_edge(qnice_clk);
         dev_id   <= C_DEV_DEMO_ROM;
         dev_addr <= std_logic_vector(to_unsigned(window, 16) & to_unsigned(offset, 12));
         dev_data <= std_logic_vector(to_unsigned(data, 16));
         dev_ce   <= '1';
         if write then
            dev_we <= '1';
         end if;
         wait until falling_edge(qnice_clk);
         assert wait_o = '0' report "the device waits" severity failure;
         wait until rising_edge(qnice_clk);
         value    := to_integer(unsigned(answer));
         dev_ce   <= '0';
         dev_we   <= '0';
      end procedure bus_access;

   begin
      wait until rst = '0';                      -- the clock of the core runs
      wait until rising_edge(qnice_clk);
      qnice_rst <= '0';
      while not endfile(f_in) loop
         readline(f_in, l_in);
         read(l_in, what);
         read(l_in, look);
         early := '0';
         case what is
            when 'L' =>
               read(l_in, count);
               bus_access(C_CSR, C_STATUS, true, C_ST_LDNG);
               for i in 0 to count - 1 loop
                  hread(l_in, byte);
                  bus_access(i / 4096, i mod 4096, true, to_integer(unsigned(byte)));
                  if i = count / 2 or i = count - 1 then
                     wait for 1 us;                                        -- the way into the clock of the core
                     early := early or loaded;
                  end if;
               end loop;
               bus_access(C_CSR, C_FS_LO, true, count mod 65536);
               bus_access(C_CSR, C_FS_HI, true, count / 65536);
               bus_access(C_CSR, C_STATUS, true, C_ST_OK);
               loop
                  bus_access(C_CSR, C_PARSEST, false, 0);
                  exit when value >= 2;
               end loop;
            when 'U' =>
               bus_access(C_CSR, C_STATUS, true, C_ST_IDLE);
            when others =>
               null;
         end case;
         bus_access(C_CSR, C_PARSEST, false, 0);
         write(l, "STEP answer=" & integer'image(value));
         bus_access(C_CSR, C_PARSEE1, false, 0);
         write(l, " error=" & integer'image(value));
         bus_access(C_CSR, C_STATUS, false, 0);
         write(l, " status=" & integer'image(value) & " early=" & to_string(early) & " head=" & to_string(head) & " text=");
         for i in 0 to 255 loop
            bus_access(C_CSR, C_TEXT + i, false, 0);
            exit when value = 0;
            if value = 32 then
               value := character'pos('_');
            end if;
            write(l, character'val(value));
         end loop;
         writeline(output, l);

         if what = 'L' then
            write(l, string'("RAM"));
            for i in 0 to minimum(count, 256) - 1 loop
               bus_access(0, i, false, 0);
               write(l, " " & to_hstring(to_unsigned(value, 8)));
            end loop;
            writeline(output, l);
         end if;

         if look = 1 then                        -- the next picture
            wait until vblank = '1';
            write(l, string'("BALL"));
            x := 0;
            y := 0;
            loop
               wait until rising_edge(clk) and ce = '1';
               if vblank = '0' and hblank = '0' then
                  if x >= C_X and x < C_X + 20 and y >= C_Y and y < C_Y + 10 then
                     write(l, " " & to_hstring(red & green & blue));
                  end if;
                  x := x + 1;
               elsif x /= 0 then
                  x := 0;
                  y := y + 1;
               end if;
               exit when y > C_Y + 10;
            end loop;
            writeline(output, l);
         end if;
      end loop;
      finish;
   end process p_firmware;

end architecture simulation;
