----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench for avm_cache.vhd, part 1: the cases that matter, one after the other
--
-- 1. A client that fetches every word as two bytes must not cause extra traffic:
--    the window slides after the second byte, not after the first one.
-- 2. A single-word write into the buffer changes the buffer, too.
-- 3. A read burst that is longer than the buffer is complete.
-- 4. A write burst never leaves old data in the buffer, wherever it overlaps and
--    also when it is accepted in the cycle in which the buffer becomes full. A
--    write burst that does not touch the buffer leaves it alone.
-- 5. A read burst fetches the lines that it needs and no further one.
-- 6. The window also slides when the client jumps over the word in the middle.
-- 7. A reset empties the buffer. The memory can change while the cache is in reset.
--
-- In all cases the cache has to read whole words from the memory, also for a client
-- that only wants one byte.
--
-- Cases 1 to 3 are the bench of C64MEGA65 issue #243.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library std;
use std.env.all;

use work.avm_test_pkg.all;

entity tb_avm_cache is
   generic (
      G_CACHE_SIZE   : natural := 8;
      G_ADDRESS_SIZE : natural := 32;
      G_LATENCY      : natural := 8
   );
end entity tb_avm_cache;

architecture simulation of tb_avm_cache is

   constant C_BASE  : natural := 256;
   constant C_SWEEP : natural := 64;
   constant C_WORDS : natural := 4096;

   type word_array is array (natural range <>) of std_logic_vector(15 downto 0);

   signal clk     : std_logic := '0';
   signal rst     : std_logic := '1';
   signal invert  : std_logic := '0';
   signal running : boolean   := true;

   signal s_waitrequest   : std_logic;
   signal s_write         : std_logic := '0';
   signal s_read          : std_logic := '0';
   signal s_address       : std_logic_vector(G_ADDRESS_SIZE - 1 downto 0) := (others => '0');
   signal s_writedata     : std_logic_vector(15 downto 0) := (others => '0');
   signal s_byteenable    : std_logic_vector(1 downto 0)  := (others => '1');
   signal s_burstcount    : std_logic_vector(7 downto 0)  := x"01";
   signal s_readdata      : std_logic_vector(15 downto 0);
   signal s_readdatavalid : std_logic;

   signal m_waitrequest   : std_logic;
   signal m_write         : std_logic;
   signal m_read          : std_logic;
   signal m_address       : std_logic_vector(G_ADDRESS_SIZE - 1 downto 0);
   signal m_writedata     : std_logic_vector(15 downto 0);
   signal m_byteenable    : std_logic_vector(1 downto 0);
   signal m_burstcount    : std_logic_vector(7 downto 0);
   signal m_readdata      : std_logic_vector(15 downto 0);
   signal m_readdatavalid : std_logic;

   signal words_read    : natural;
   signal memory_errors : natural;

begin

   clk <= not clk after 5 ns when running else '0';

   i_dut : entity work.avm_cache
      generic map (
         G_CACHE_SIZE   => G_CACHE_SIZE,
         G_ADDRESS_SIZE => G_ADDRESS_SIZE,
         G_DATA_SIZE    => 16
      )
      port map (
         clk_i                 => clk,
         rst_i                 => rst,
         s_avm_waitrequest_o   => s_waitrequest,
         s_avm_write_i         => s_write,
         s_avm_read_i          => s_read,
         s_avm_address_i       => s_address,
         s_avm_writedata_i     => s_writedata,
         s_avm_byteenable_i    => s_byteenable,
         s_avm_burstcount_i    => s_burstcount,
         s_avm_readdata_o      => s_readdata,
         s_avm_readdatavalid_o => s_readdatavalid,
         m_avm_waitrequest_i   => m_waitrequest,
         m_avm_write_o         => m_write,
         m_avm_read_o          => m_read,
         m_avm_address_o       => m_address,
         m_avm_writedata_o     => m_writedata,
         m_avm_byteenable_o    => m_byteenable,
         m_avm_burstcount_o    => m_burstcount,
         m_avm_readdata_i      => m_readdata,
         m_avm_readdatavalid_i => m_readdatavalid
      ); -- i_dut

   i_memory : entity work.avm_test_memory
      generic map (
         G_ADDRESS_SIZE => G_ADDRESS_SIZE,
         G_DATA_SIZE    => 16,
         G_MEM_BYTES    => 2 * C_WORDS,
         G_MIN_LATENCY  => G_LATENCY,
         G_MAX_LATENCY  => G_LATENCY,
         G_FULL_READS   => true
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
         invert_i            => invert,
         words_read_o        => words_read,
         errors_o            => memory_errors
      ); -- i_memory

   test_proc : process
      variable expected : word_array(0 to C_WORDS - 1);
      variable errors   : natural := 0;
      variable count    : natural := 0;
      variable before   : natural;

      procedure accept is
      begin
         loop
            wait until rising_edge(clk);
            exit when s_waitrequest = '0';
         end loop;
      end procedure accept;

      procedure check(address : natural; name : string) is
      begin
         loop
            wait until rising_edge(clk);
            exit when s_readdatavalid = '1';
         end loop;
         if s_readdata /= expected(address) then
            errors := errors + 1;
            report name & ": word " & integer'image(address) & " reads " & to_hstring(s_readdata) &
                   ", expected " & to_hstring(expected(address)) severity error;
         end if;
      end procedure check;

      procedure read(address : natural; name : string; byteenable : std_logic_vector(1 downto 0) := "11";
                     length : positive := 1) is
      begin
         s_address    <= std_logic_vector(to_unsigned(address, G_ADDRESS_SIZE));
         s_burstcount <= std_logic_vector(to_unsigned(length, 8));
         s_byteenable <= byteenable;
         s_read       <= '1';
         accept;
         s_read       <= '0';
         for i in 0 to length - 1 loop
            check(address + i, name);
         end loop;
      end procedure read;

      procedure write(address : natural; length : positive := 1;
                      byteenable : std_logic_vector(1 downto 0) := "11") is
      begin
         s_address    <= std_logic_vector(to_unsigned(address, G_ADDRESS_SIZE));
         s_burstcount <= std_logic_vector(to_unsigned(length, 8));
         s_byteenable <= byteenable;
         s_write      <= '1';
         for i in 0 to length - 1 loop
            count       := count + 1;
            s_writedata <= std_logic_vector(to_unsigned(count, 16));
            for lane in 0 to 1 loop
               if byteenable(lane) = '1' then
                  expected(address + i)(8 * lane + 7 downto 8 * lane) :=
                     std_logic_vector(to_unsigned(count, 16)(8 * lane + 7 downto 8 * lane));
               end if;
            end loop;
            accept;
         end loop;
         s_write      <= '0';
      end procedure write;

      -- Wait until the line has arrived completely
      procedure settle is
      begin
         for i in 1 to G_LATENCY + G_CACHE_SIZE + 10 loop
            wait until rising_edge(clk);
         end loop;
      end procedure settle;

      procedure write_burst_case(first, length : integer; during_fill : boolean) is
         constant C_LINE : natural := 1024;
         constant C_NAME : string  := "Write burst of " & integer'image(length) & " words at offset " &
                                      integer'image(first) & ", during the fill: " & boolean'image(during_fill);
      begin
         -- Load a line that starts at C_LINE, then write over it
         read(C_LINE + 512, C_NAME);
         read(C_LINE, C_NAME);
         if not during_fill then
            settle;
         end if;
         write(C_LINE + first, length);

         if first >= G_CACHE_SIZE or first + length <= 0 then
            settle;
            before := words_read;
            read(C_LINE, C_NAME);
            if words_read /= before then
               errors := errors + 1;
               report C_NAME & ": the buffer is gone, although the burst did not touch it" severity error;
            end if;
         end if;

         -- From the end to the start, so that the window does not move first
         for i in G_CACHE_SIZE - 1 downto 0 loop
            read(C_LINE + i, C_NAME, "01");
         end loop;
         for i in -G_CACHE_SIZE to 2 * G_CACHE_SIZE loop
            read(C_LINE + i, C_NAME);
         end loop;
      end procedure write_burst_case;

      procedure check_traffic(words : natural; name : string) is
      begin
         settle;
         if words_read /= before + words then
            errors := errors + 1;
            report name & ": the cache fetches " & integer'image(words_read - before) &
                   " words, expected " & integer'image(words) severity error;
         end if;
      end procedure check_traffic;

      -- The reset comes some cycles after the cache has accepted a read
      procedure reset_case(first, cycles : natural) is
         constant C_NAME : string := "Reset " & integer'image(cycles) & " cycles after a read of word " &
                                     integer'image(first);
      begin
         s_address    <= std_logic_vector(to_unsigned(first, G_ADDRESS_SIZE));
         s_burstcount <= x"01";
         s_read       <= '1';
         accept;
         s_read       <= '0';
         for i in 1 to cycles loop
            wait until rising_edge(clk);
         end loop;
         rst    <= '1';
         invert <= '1';
         wait until rising_edge(clk);
         invert <= '0';
         for i in expected'range loop
            expected(i) := not expected(i);
         end loop;
         wait until rising_edge(clk);
         rst    <= '0';
         for i in 0 to G_CACHE_SIZE - 1 loop
            read(first + i, C_NAME);
         end loop;
      end procedure reset_case;

   begin
      for i in expected'range loop
         expected(i) := init_byte(2 * i + 1) & init_byte(2 * i);
      end loop;
      for i in 1 to 4 loop
         wait until rising_edge(clk);
      end loop;
      rst <= '0';
      wait until rising_edge(clk);

      -- 1. Every word as two bytes
      before := words_read;
      for i in 0 to C_SWEEP - 1 loop
         read(C_BASE + i, "Two bytes", "01");
         read(C_BASE + i, "Two bytes", "10");
      end loop;
      report "Two bytes per word: the client reads " & integer'image(C_SWEEP) & " words, the cache fetches " &
             integer'image(words_read - before);
      if words_read - before > C_SWEEP + 2 * G_CACHE_SIZE then
         errors := errors + 1;
         report "Two bytes per word: the cache fetches words again that it just had" severity error;
      end if;

      -- 2. Single-word writes, outside and inside of the buffer
      write(2048, byteenable => "01");
      write(2048, byteenable => "10");
      read(2049, "Neighbor of a single write");
      read(2048, "Two single writes");
      for i in 0 to G_CACHE_SIZE - 1 loop
         write(2048 + i, byteenable => "01");
         read(2048 + i, "Single write into the buffer", "01");
      end loop;

      -- 3. A burst that needs three lines
      read(1280, "Long read burst", length => 2 * G_CACHE_SIZE + 1);

      -- 4. Write bursts
      for length in 2 to G_CACHE_SIZE + 3 loop
         for first in -length - 1 to G_CACHE_SIZE + 1 loop
            write_burst_case(first, length, false);
            write_burst_case(first, length, true);
         end loop;
      end loop;

      -- 5. The traffic of read bursts
      for length in 2 to 3 * G_CACHE_SIZE loop
         settle;
         before := words_read;
         read(1280, "Traffic of a read burst", length => length);
         check_traffic((length + G_CACHE_SIZE - 1) / G_CACHE_SIZE * G_CACHE_SIZE,
                       "Read burst of " & integer'image(length) & " words");
      end loop;

      -- 6. From the start of a line to the second half
      read(1536, "Jump over the middle");
      settle;
      before := words_read;
      read(1536 + G_CACHE_SIZE / 2, "Jump over the middle");
      check_traffic(G_CACHE_SIZE / 2, "Jump over the middle");

      -- 7. Resets. The address register is 0 after a reset, so look at the line there, too.
      for cycles in 0 to G_LATENCY + G_CACHE_SIZE + 5 loop
         reset_case(0, cycles);
         reset_case(1024, cycles);
      end loop;

      settle;
      assert errors = 0 and memory_errors = 0
         report "tb_avm_cache: " & integer'image(errors) & " wrong results, " &
                integer'image(memory_errors) & " bus errors"
         severity failure;
      report "tb_avm_cache: PASS";
      running <= false;
      wait;
   end process test_proc;

   watchdog_proc : process
   begin
      wait for 20 ms;
      assert not running
         report "tb_avm_cache: hangs"
         severity failure;
      wait;
   end process watchdog_proc;

end architecture simulation;
