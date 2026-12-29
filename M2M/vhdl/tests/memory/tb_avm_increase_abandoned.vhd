----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench for avm_increase.vhd, part 2: a write burst that nobody finishes
--
-- A master announces a write burst, sends some of its words and then dies, for
-- example because only the master was reset. The next request is a read. It has
-- to be answered with the right data, the words that were sent have to be in the
-- memory, and the rest of the burst must not change anything.
--
-- With G_READ_AND_WRITE the master breaks the rules: inside a write burst it sends
-- a read together with a word. The block cannot do that right, so its assertion has
-- to stop the simulation. run.sh expects that.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.avm_test_pkg.all;

entity tb_avm_increase_abandoned is
   generic (
      G_SHIFT          : positive := 2; -- 2**G_SHIFT narrow words in a wide word
      G_STALL          : natural  := 30;
      G_GAP            : natural  := 20;
      G_READ_AND_WRITE : boolean  := false
   );
end entity tb_avm_increase_abandoned;

architecture simulation of tb_avm_increase_abandoned is

   constant C_NARROW_ADDRESS : positive := 20;
   constant C_NARROW_DATA    : positive := 16;
   constant C_WIDE_ADDRESS   : positive := C_NARROW_ADDRESS - G_SHIFT;
   constant C_WIDE_DATA      : positive := C_NARROW_DATA * 2 ** G_SHIFT;
   constant C_WORDS          : positive := 64;
   constant C_TIMEOUT        : positive := 1000;

   type word_array is array (natural range <>) of std_logic_vector(C_NARROW_DATA - 1 downto 0);

   signal clk     : std_logic := '0';
   signal rst     : std_logic := '1';
   signal running : boolean   := true;

   signal s_waitrequest   : std_logic;
   signal s_write         : std_logic := '0';
   signal s_read          : std_logic := '0';
   signal s_address       : std_logic_vector(C_NARROW_ADDRESS - 1 downto 0) := (others => '0');
   signal s_writedata     : std_logic_vector(C_NARROW_DATA - 1 downto 0)    := (others => '0');
   signal s_burstcount    : std_logic_vector(7 downto 0) := x"01";
   signal s_readdata      : std_logic_vector(C_NARROW_DATA - 1 downto 0);
   signal s_readdatavalid : std_logic;

   signal m_waitrequest   : std_logic;
   signal m_write         : std_logic;
   signal m_read          : std_logic;
   signal m_address       : std_logic_vector(C_WIDE_ADDRESS - 1 downto 0);
   signal m_writedata     : std_logic_vector(C_WIDE_DATA - 1 downto 0);
   signal m_byteenable    : std_logic_vector(C_WIDE_DATA / 8 - 1 downto 0);
   signal m_burstcount    : std_logic_vector(7 downto 0);
   signal m_readdata      : std_logic_vector(C_WIDE_DATA - 1 downto 0);
   signal m_readdatavalid : std_logic;

   signal memory_errors : natural;

begin

   clk <= not clk after 5 ns when running else '0';
   rst <= '1', '0' after 33 ns;

   i_dut : entity work.avm_increase
      generic map (
         G_SLAVE_ADDRESS_SIZE  => C_NARROW_ADDRESS,
         G_SLAVE_DATA_SIZE     => C_NARROW_DATA,
         G_MASTER_ADDRESS_SIZE => C_WIDE_ADDRESS,
         G_MASTER_DATA_SIZE    => C_WIDE_DATA
      )
      port map (
         clk_i                 => clk,
         rst_i                 => rst,
         s_avm_write_i         => s_write,
         s_avm_read_i          => s_read,
         s_avm_address_i       => s_address,
         s_avm_writedata_i     => s_writedata,
         s_avm_byteenable_i    => (others => '1'),
         s_avm_burstcount_i    => s_burstcount,
         s_avm_readdata_o      => s_readdata,
         s_avm_readdatavalid_o => s_readdatavalid,
         s_avm_waitrequest_o   => s_waitrequest,
         m_avm_write_o         => m_write,
         m_avm_read_o          => m_read,
         m_avm_address_o       => m_address,
         m_avm_writedata_o     => m_writedata,
         m_avm_byteenable_o    => m_byteenable,
         m_avm_burstcount_o    => m_burstcount,
         m_avm_readdata_i      => m_readdata,
         m_avm_readdatavalid_i => m_readdatavalid,
         m_avm_waitrequest_i   => m_waitrequest
      ); -- i_dut

   i_memory : entity work.avm_test_memory
      generic map (
         G_ADDRESS_SIZE => C_WIDE_ADDRESS,
         G_DATA_SIZE    => C_WIDE_DATA,
         G_STALL        => G_STALL,
         G_GAP          => G_GAP,
         G_MIN_LATENCY  => 0,
         G_MAX_LATENCY  => 6
      )
      port map (
         clk_i               => clk,
         rst_i               => rst,
         avm_waitrequest_o   => m_waitrequest,
         avm_write_i         => m_write,
         avm_read_i          => m_read,
         avm_address_i       => m_address,
         avm_writedata_i     => m_writedata,
         avm_byteenable_i    => m_byteenable,
         avm_burstcount_i    => m_burstcount,
         avm_readdata_o      => m_readdata,
         avm_readdatavalid_o => m_readdatavalid,
         errors_o            => memory_errors
      ); -- i_memory

   test_proc : process
      variable expected : word_array(0 to C_WORDS - 1);
      variable count    : natural := 16#A000#;

      procedure accept(name : string) is
         variable cycles : natural := 0;
      begin
         loop
            wait until rising_edge(clk);
            exit when s_waitrequest = '0';
            cycles := cycles + 1;
            assert cycles < C_TIMEOUT
               report name & ": the request is never accepted"
               severity failure;
         end loop;
      end procedure accept;

      procedure read(first, length : natural; name : string) is
         variable cycles : natural := 0;
      begin
         s_address    <= std_logic_vector(to_unsigned(first, C_NARROW_ADDRESS));
         s_burstcount <= std_logic_vector(to_unsigned(length, 8));
         s_read       <= '1';
         accept(name);
         s_read       <= '0';
         for i in first to first + length - 1 loop
            loop
               wait until rising_edge(clk);
               exit when s_readdatavalid = '1';
               cycles := cycles + 1;
               assert cycles < C_TIMEOUT
                  report name & ": the read is accepted, but no data comes back"
                  severity failure;
            end loop;
            assert s_readdata = expected(i)
               report name & ": word " & integer'image(i) & " reads " & to_hstring(s_readdata) &
                      ", expected " & to_hstring(expected(i))
               severity failure;
         end loop;
      end procedure read;

      procedure abandoned_burst(first, length, sent : natural) is
         constant C_NAME : string := "Burst of " & integer'image(length) & " words to word " &
                                     integer'image(first) & ", " & integer'image(sent) & " sent";
      begin
         s_address    <= std_logic_vector(to_unsigned(first, C_NARROW_ADDRESS));
         s_burstcount <= std_logic_vector(to_unsigned(length, 8));
         s_write      <= '1';
         for i in 0 to sent - 1 loop
            count               := count + 1;
            s_writedata         <= std_logic_vector(to_unsigned(count, C_NARROW_DATA));
            expected(first + i) := std_logic_vector(to_unsigned(count, C_NARROW_DATA));
            accept(C_NAME);
         end loop;
         s_write      <= '0';

         read(first, 1, C_NAME);
         read(0, C_WORDS, C_NAME);
      end procedure abandoned_burst;

   begin
      for i in expected'range loop
         expected(i) := init_byte(2 * i + 1) & init_byte(2 * i);
      end loop;
      wait until rst = '0';
      wait until rising_edge(clk);

      if G_READ_AND_WRITE then
         s_address    <= std_logic_vector(to_unsigned(16, C_NARROW_ADDRESS));
         s_burstcount <= x"04";
         s_write      <= '1';
         accept("First word of a burst");
         s_read       <= '1';
         wait until rising_edge(clk);
         wait until rising_edge(clk);
         report "tb_avm_increase_abandoned: a read together with a write goes unnoticed"
            severity failure;
      end if;

      for first in 16 to 16 + 2 ** G_SHIFT - 1 loop
         for length in 2 to 3 * 2 ** G_SHIFT loop
            for sent in 1 to length - 1 loop
               abandoned_burst(first, length, sent);
            end loop;
         end loop;
      end loop;

      wait until rising_edge(clk);
      assert memory_errors = 0
         report "tb_avm_increase_abandoned: " & integer'image(memory_errors) & " bus errors"
         severity failure;
      report "tb_avm_increase_abandoned: PASS";
      running <= false;
      wait;
   end process test_proc;

end architecture simulation;
