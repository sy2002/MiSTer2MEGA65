----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Test of the devices in qnice_wrapper.vhd
--
-- This is a body for the entity QNICE: it takes the place of the QNICE system
-- inside of the real qnice_wrapper.vhd.
--
-- First it selects every device id from 0x0000 to 0x01FF, and a few high ones, and
-- checks which device gets the access and whose data and wait signal come back. The
-- ids are written here once more, because the firmware uses them as numbers
-- (M2M/rom/sysdef.asm): if one of them changes in the wrapper only, the firmware
-- talks to nobody.
--
-- A new device in the wrapper needs its id and its data in the test_proc below. If
-- the data comes from an entity inside of the wrapper, this entity needs a body like
-- the one of config, otherwise the test reads XXXX. A ROM in a dualport_2clk_ram has
-- one already: it returns the width of its words.
--
-- Then it puts every address of two system info windows on the bus, the one of the
-- drives and the one of the ROMs, and compares the answers with the constants in
-- globals.vhd. The other windows only have to survive every address.
--
-- run.sh writes the top unit of the simulation: it has the ports of the wrapper,
-- and those that have a signal of the same name in the package below are connected
-- to that. So a new port of the wrapper needs no change here.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

package qnice_bus_test_pkg is
   -- Ports of the wrapper: what the devices get and what they answer
   signal qnice_vram_we_o        : std_logic;
   signal qnice_vram_attr_we_o   : std_logic;
   signal qnice_poly_wr_o        : std_logic;
   signal qnice_i2c_ce_o         : std_logic;
   signal qnice_i2c_we_o         : std_logic;
   signal qnice_rtc_ce_o         : std_logic;
   signal qnice_rtc_we_o         : std_logic;
   signal qnice_vram_data_i      : std_logic_vector(15 downto 0) := x"A1B2";
   signal qnice_i2c_rd_data_i    : std_logic_vector(15 downto 0) := x"5151";
   signal qnice_rtc_rd_data_i    : std_logic_vector(15 downto 0) := x"6161";
   signal qnice_ramrom_data_in_i : std_logic_vector(15 downto 0) := x"7171";
   signal qnice_i2c_wait_i       : std_logic := '0';
   signal qnice_rtc_wait_i       : std_logic := '0';
   signal qnice_ramrom_wait_i    : std_logic := '0';

   -- Some devices are inside of the wrapper. They get the bodies below.
   constant C_CONFIG_DATA        : std_logic_vector(15 downto 0) := x"C1C2";
   constant C_HYPERRAM_DATA      : std_logic_vector(15 downto 0) := x"4141";
   signal hyperram_ce            : std_logic;
   signal hyperram_wait          : std_logic := '0';
end package qnice_bus_test_pkg;

architecture bus_test of config is
begin
   data_o <= work.qnice_bus_test_pkg.C_CONFIG_DATA;
end architecture bus_test;

architecture bus_test of dualport_2clk_ram is
begin
   q_a <= (others => '0');
   q_b <= std_logic_vector(to_unsigned(DATA_WIDTH, DATA_WIDTH));
end architecture bus_test;

architecture bus_test of qnice2hyperram is
begin
   s_qnice_readdata_o                <= work.qnice_bus_test_pkg.C_HYPERRAM_DATA;
   s_qnice_wait_o                    <= work.qnice_bus_test_pkg.hyperram_wait;
   work.qnice_bus_test_pkg.hyperram_ce <= s_qnice_cs_i;
end architecture bus_test;

library work;
use work.globals.all;
use work.qnice_bus_test_pkg.all;

architecture bus_test of QNICE is
begin

   test_proc : process
      constant C_SYS_INFO : std_logic_vector(15 downto 0) := x"00FF";
      constant C_EMPTY    : std_logic_vector(15 downto 0) := x"EEEE";
      variable expected   : std_logic_vector(15 downto 0);
      variable errors     : natural := 0;

      -- Ids of the devices
      constant C_VRAM_DATA : natural := 16#0000#;
      constant C_VRAM_ATTR : natural := 16#0001#;
      constant C_CONFIG    : natural := 16#0002#;
      constant C_ASCAL     : natural := 16#0003#;
      constant C_HYPERRAM  : natural := 16#0004#;
      constant C_I2C       : natural := 16#0005#;
      constant C_RTC       : natural := 16#0006#;
      constant C_STRROM    : natural := 16#0007#;
      constant C_VFILTERS  : natural := 16#0008#;
      constant C_INFO      : natural := 16#00FF#;
      constant C_CORE      : natural := 16#0100#;    -- and above

      procedure check_devices is
         variable selected : std_logic_vector(7 downto 0);
         variable wanted   : std_logic_vector(7 downto 0);
         variable ce, we   : std_logic;

         function level(condition : boolean) return std_logic is
         begin
            if condition then
               return '1';
            end if;
            return '0';
         end function level;

         type t_ids is array (natural range <>) of natural;
         constant C_WAITING : t_ids := (C_HYPERRAM, C_I2C, C_RTC, C_CORE);
         constant C_HIGH    : t_ids := (16#0200#, 16#8000#, 16#FFFF#);
         variable id        : natural;
      begin
         ramrom_addr_o <= (others => '0');

         for step in 0 to 16#1FF# + C_HIGH'length loop
            id := step when step <= 16#1FF# else C_HIGH(step - 16#200#);
            ramrom_dev_o <= std_logic_vector(to_unsigned(id, 16));

            for access_type in 0 to 2 loop                       -- nothing, read, write
               ce := '1' when access_type > 0 else '0';
               we := '1' when access_type = 2 else '0';
               ramrom_ce_o <= ce;
               ramrom_we_o <= we;
               wait for 20 ns;
               wanted := (others => '0');
               case id is
                  when C_VRAM_DATA => wanted(0) := we;
                  when C_VRAM_ATTR => wanted(1) := we;
                  when C_ASCAL     => wanted(2) := we;
                  when C_HYPERRAM  => wanted(3) := ce;
                  when C_I2C       => wanted(5 downto 4) := we & ce;
                  when C_RTC       => wanted(7 downto 6) := we & ce;
                  when others      => null;
               end case;
               selected := qnice_rtc_we_o & qnice_rtc_ce_o & qnice_i2c_we_o & qnice_i2c_ce_o & hyperram_ce &
                           qnice_poly_wr_o & qnice_vram_attr_we_o & qnice_vram_we_o;
               if selected /= wanted then
                  errors := errors + 1;
                  report "device 0x" & to_hstring(ramrom_dev_o) & ": the enable signals are " & to_string(selected) &
                         ", expected " & to_string(wanted) severity warning;
               end if;
            end loop;
            ramrom_ce_o <= '0';
            ramrom_we_o <= '0';

            case id is
               when C_VRAM_DATA => expected := x"00" & qnice_vram_data_i(7 downto 0);
               when C_VRAM_ATTR => expected := x"00" & qnice_vram_data_i(15 downto 8);
               when C_CONFIG    => expected := C_CONFIG_DATA;
               when C_HYPERRAM  => expected := C_HYPERRAM_DATA;
               when C_I2C       => expected := qnice_i2c_rd_data_i;
               when C_RTC       => expected := qnice_rtc_rd_data_i;
               when C_STRROM    => expected := x"0008";
               when C_VFILTERS  => expected := x"0010";
               when C_INFO      => expected := std_logic_vector(to_unsigned(C_VDNUM, 16));
               when others      => expected := qnice_ramrom_data_in_i when id >= C_CORE else C_EMPTY;
            end case;
            if ramrom_data_i /= expected then
               errors := errors + 1;
               report "device 0x" & to_hstring(ramrom_dev_o) & ": got " & to_hstring(ramrom_data_i) &
                      ", expected " & to_hstring(expected) severity warning;
            end if;

            -- One device waits at a time, and only its own id makes the CPU wait
            for i in C_WAITING'range loop
               hyperram_wait       <= level(C_WAITING(i) = C_HYPERRAM);
               qnice_i2c_wait_i    <= level(C_WAITING(i) = C_I2C);
               qnice_rtc_wait_i    <= level(C_WAITING(i) = C_RTC);
               qnice_ramrom_wait_i <= level(C_WAITING(i) = C_CORE);
               wait for 20 ns;
               if ramrom_wait_i /= level(id = C_WAITING(i) or (id >= C_CORE and C_WAITING(i) = C_CORE)) then
                  errors := errors + 1;
                  report "device 0x" & to_hstring(ramrom_dev_o) & ": wrong wait signal while device 0x" &
                         to_hstring(to_unsigned(C_WAITING(i), 16)) & " waits" severity warning;
               end if;
            end loop;
         end loop;
      end procedure check_devices;

      -- what the CPU has to read in the window of the virtual drives
      function drives(offset : natural) return std_logic_vector is
      begin
         if offset = 0 then
            return std_logic_vector(to_unsigned(C_VDNUM, 16));
         elsif offset = 1 then
            return C_VD_DEVICE;
         elsif offset >= 16#100# and offset <= 16#100# + C_VD_BUFFER'high and offset <= 16#10F# then
            return C_VD_BUFFER(offset - 16#100#);
         end if;
         return C_EMPTY;
      end function drives;

      -- what the CPU has to read in the window of the cartridges and ROMs
      function crts_and_roms(offset : natural) return std_logic_vector is
      begin
         if offset = 0 then
            return std_logic_vector(to_unsigned(C_CRTROMS_MAN_NUM, 16));
         elsif offset = 1 then
            return std_logic_vector(to_unsigned(C_CRTROMS_AUTO_NUM, 16));
         elsif offset >= 16#100# and offset <= 16#1FF# and offset - 16#100# <= C_CRTROMS_MAN'high then
            return C_CRTROMS_MAN(offset - 16#100#);
         elsif offset >= 16#200# and offset <= 16#2FF# and offset - 16#200# <= C_CRTROMS_AUTO'high then
            return C_CRTROMS_AUTO(offset - 16#200#);
         elsif offset >= 16#300# and offset - 16#300# < C_CRTROMS_AUTO_NAMES'length then
            return std_logic_vector(to_unsigned(character'pos(C_CRTROMS_AUTO_NAMES(offset - 16#300# + 1)), 16));
         end if;
         return C_EMPTY;
      end function crts_and_roms;

      procedure put_address(window : std_logic_vector(15 downto 0); offset : natural) is
      begin
         ramrom_addr_o <= window & std_logic_vector(to_unsigned(offset, 12));
         wait for 20 ns;
      end procedure put_address;

      procedure check(window : std_logic_vector(15 downto 0); offset : natural) is
      begin
         if ramrom_data_i /= expected then
            errors := errors + 1;
            report "window " & to_hstring(window) & " offset " & to_hstring(to_unsigned(offset, 12)) &
                   ": got " & to_hstring(ramrom_data_i) & ", expected " & to_hstring(expected)
               severity warning;
         end if;
      end procedure check;

      type t_windows is array (natural range <>) of std_logic_vector(15 downto 0);
      constant C_OTHERS : t_windows := (x"0010", x"0011", x"0030", x"0040", x"0041", x"1234", x"FFFF");
   begin
      ramrom_ce_o   <= '0';
      ramrom_we_o   <= '0';
      ramrom_data_o <= (others => '0');
      check_devices;

      ramrom_dev_o <= C_SYS_INFO;
      for i in 0 to 4095 loop
         put_address(x"0000", i);
         expected := drives(i);
         check(x"0000", i);
         put_address(x"0020", i);
         expected := crts_and_roms(i);
         check(x"0020", i);
      end loop;

      -- the other windows only have to survive every address
      for w in C_OTHERS'range loop
         for i in 0 to 4095 loop
            put_address(C_OTHERS(w), i);
         end loop;
      end loop;

      assert errors = 0
         report "qnice_bus_test: " & integer'image(errors) & " wrong answers"
         severity failure;
      report "qnice_bus_test: done, " & integer'image(C_CRTROMS_AUTO_NAMES'length) & " characters of ROM names";
      wait;
   end process test_proc;

end architecture bus_test;
