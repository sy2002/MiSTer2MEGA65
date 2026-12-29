----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Test of qnice_csr.vhd: every address of its window can be on the bus, and the
-- CPU reads the registers and the error texts that belong to it
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library work;
use work.qnice_csr_pkg.all;

entity qnice_csr_test is
end entity qnice_csr_test;

architecture test of qnice_csr_test is

   -- a different text for each error code, with a zero at the end
   function make_texts return string_vector is
      variable result : string_vector(0 to 15);
   begin
      for i in result'range loop
         for c in result(i)'range loop
            result(i)(c) := character'val(character'pos('A') + (3 * i + c) mod 26);
         end loop;
         result(i)(C_ERROR_STRING_LENGTH) := character'val(0);
      end loop;
      return result;
   end function make_texts;

   constant C_TEXTS : string_vector(0 to 15) := make_texts;

   signal clk          : std_logic := '0';
   signal rst          : std_logic := '1';
   signal running      : std_logic := '1';
   signal addr         : std_logic_vector(27 downto 0) := (others => '0');
   signal wr_data      : std_logic_vector(15 downto 0) := (others => '0');
   signal ce           : std_logic := '0';
   signal we           : std_logic := '0';
   signal rd_data      : std_logic_vector(15 downto 0);
   signal req_status   : std_logic_vector( 3 downto 0);
   signal req_length   : std_logic_vector(22 downto 0);
   signal resp_error   : std_logic_vector( 3 downto 0) := "0000";

   constant C_RESP_STATUS  : std_logic_vector( 3 downto 0) := C_CSR_RESP_ERROR;
   constant C_RESP_ADDRESS : std_logic_vector(22 downto 0) := "101" & x"6789A";

begin

   clk <= not clk after 10 ns when running = '1';

   dut : entity work.qnice_csr
      generic map (
         G_ERROR_STRINGS      => C_TEXTS
      )
      port map (
         qnice_clk_i          => clk,
         qnice_rst_i          => rst,
         qnice_addr_i         => addr,
         qnice_data_i         => wr_data,
         qnice_ce_i           => ce,
         qnice_we_i           => we,
         qnice_data_o         => rd_data,
         qnice_wait_o         => open,
         qnice_csr_o          => open,
         qnice_req_status_o   => req_status,
         qnice_req_length_o   => req_length,
         qnice_resp_status_i  => C_RESP_STATUS,
         qnice_resp_error_i   => resp_error,
         qnice_resp_address_i => C_RESP_ADDRESS
      );

   test_proc : process
      variable errors : natural := 0;

      procedure write_reg(offset : natural; data : std_logic_vector(15 downto 0)) is
      begin
         wait until rising_edge(clk);
         addr    <= x"FFFF" & std_logic_vector(to_unsigned(offset, 12));
         wr_data <= data;
         ce      <= '1';
         we      <= '1';
         wait until rising_edge(clk);
         ce      <= '0';
         we      <= '0';
      end procedure write_reg;

      procedure check_reg(offset : natural; expected : std_logic_vector(15 downto 0)) is
      begin
         addr <= x"FFFF" & std_logic_vector(to_unsigned(offset, 12));
         ce   <= '1';
         wait for 20 ns;
         if rd_data /= expected then
            errors := errors + 1;
            report "error code " & to_hstring(resp_error) & " offset " & to_hstring(to_unsigned(offset, 12)) &
                   ": got " & to_hstring(rd_data) & ", expected " & to_hstring(expected)
               severity warning;
         end if;
      end procedure check_reg;

      variable expected : std_logic_vector(15 downto 0);
      variable pos      : natural;
   begin
      wait until rising_edge(clk);
      wait until rising_edge(clk);
      rst <= '0';

      -- the address bus of a CPU that reads something else
      for i in 0 to 4095 loop
         addr <= x"FFFF" & std_logic_vector(to_unsigned(i, 12));
         wait for 1 ns;
      end loop;

      write_reg(16#000#, x"000" & C_CSR_REQ_OK);
      write_reg(16#001#, x"CDEF");
      write_reg(16#002#, x"0056");

      for code in 0 to 15 loop
         resp_error <= std_logic_vector(to_unsigned(code, 4));
         for i in 0 to 4095 loop
            expected := x"0000";
            case i is
               when 16#000# => expected := x"000" & C_CSR_REQ_OK;
               when 16#001# => expected := x"CDEF";
               when 16#002# => expected := x"0056";
               when 16#010# => expected := x"000" & C_RESP_STATUS;
               when 16#011# => expected := x"000" & std_logic_vector(to_unsigned(code, 4));
               when 16#012# => expected := C_RESP_ADDRESS(15 downto 0);
               when 16#013# => expected := "000000000" & C_RESP_ADDRESS(22 downto 16);
               when 16#100# to 16#1FF# =>
                  pos := i mod 32 + 1;
                  if pos <= C_ERROR_STRING_LENGTH then
                     expected := std_logic_vector(to_unsigned(character'pos(C_TEXTS(code)(pos)), 16));
                  end if;
               when others => null;
            end case;
            check_reg(i, expected);
         end loop;
      end loop;

      assert req_status = C_CSR_REQ_OK and req_length = "101" & x"6CDEF"
         report "qnice_csr_test: wrong request registers"
         severity failure;
      assert errors = 0
         report "qnice_csr_test: " & integer'image(errors) & " wrong answers"
         severity failure;
      report "qnice_csr_test: done";
      running <= '0';
      wait;
   end process test_proc;

end architecture test;
