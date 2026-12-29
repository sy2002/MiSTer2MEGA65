----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Test of the system info device in qnice_wrapper.vhd
--
-- This is a body for the entity QNICE: it takes the place of the QNICE system
-- inside of the real qnice_wrapper.vhd, puts every address of the system info
-- windows on the bus and compares the answers with the constants in globals.vhd.
-- The wrapper itself is the top unit of the simulation, so a new port of the
-- wrapper needs no change here.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library work;
use work.globals.all;

architecture bus_test of QNICE is
begin

   test_proc : process
      constant C_SYS_INFO : std_logic_vector(15 downto 0) := x"00FF";
      constant C_EMPTY    : std_logic_vector(15 downto 0) := x"EEEE";
      variable expected   : std_logic_vector(15 downto 0);
      variable errors     : natural := 0;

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
      ramrom_dev_o  <= C_SYS_INFO;
      ramrom_ce_o   <= '0';
      ramrom_we_o   <= '0';
      ramrom_data_o <= (others => '0');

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
