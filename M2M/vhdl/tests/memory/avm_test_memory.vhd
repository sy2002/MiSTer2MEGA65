----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Memory with an Avalon slave port for the benches of M2M/vhdl/memory
--
-- The timing is random: waitrequest comes at any time, the answer to a read
-- starts after a random number of cycles, and the words of a burst arrive with
-- gaps. The model also watches the master in front of it and counts what breaks
-- the rules of the bus.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.avm_test_pkg.all;

entity avm_test_memory is
   generic (
      G_ADDRESS_SIZE : positive;         -- in bits
      G_DATA_SIZE    : positive;         -- in bits
      G_BURST_SIZE   : positive := 8;    -- in bits
      G_MEM_BYTES    : positive := 4096; -- addresses beyond that wrap around
      G_STALL        : natural  := 0;    -- waitrequest: percent of the cycles
      G_GAP          : natural  := 0;    -- pauses in the read data: percent of the cycles
      G_MIN_LATENCY  : natural  := 4;    -- cycles before the first word of a read
      G_MAX_LATENCY  : natural  := 4;
      G_PENDING      : positive := 1;    -- number of read bursts that can wait for their data
      G_FULL_READS   : boolean  := false; -- true: a read without all byte enables is an error
      G_SEED         : positive := 1
   );
   port (
      clk_i               : in    std_logic;
      rst_i               : in    std_logic;
      avm_waitrequest_o   : out   std_logic := '1';
      avm_write_i         : in    std_logic;
      avm_read_i          : in    std_logic;
      avm_address_i       : in    std_logic_vector(G_ADDRESS_SIZE - 1 downto 0);
      avm_writedata_i     : in    std_logic_vector(G_DATA_SIZE - 1 downto 0);
      avm_byteenable_i    : in    std_logic_vector(G_DATA_SIZE / 8 - 1 downto 0);
      avm_burstcount_i    : in    std_logic_vector(G_BURST_SIZE - 1 downto 0);
      avm_readdata_o      : out   std_logic_vector(G_DATA_SIZE - 1 downto 0);
      avm_readdatavalid_o : out   std_logic := '0';

      -- For the bench
      invert_i            : in    std_logic := '0'; -- inverts the contents, as if somebody else had written
      words_read_o        : out   natural   := 0; -- how many words the master has asked for
      errors_o            : out   natural   := 0
   );
end entity avm_test_memory;

architecture simulation of avm_test_memory is

   constant C_BYTES : positive := G_DATA_SIZE / 8;
   constant C_WORDS : positive := G_MEM_BYTES / C_BYTES;
   constant C_QUEUE : positive := (G_PENDING + 1) * 2 ** G_BURST_SIZE;

   type byte_array is array (natural range <>) of std_logic_vector(7 downto 0);
   type word_array is array (natural range <>) of std_logic_vector(G_DATA_SIZE - 1 downto 0);
   type flag_array is array (natural range <>) of boolean;

begin

   memory_proc : process (clk_i)
      variable mem          : byte_array(0 to G_MEM_BYTES - 1);
      variable started      : boolean  := false;
      variable seed1        : positive := G_SEED;
      variable seed2        : positive := G_SEED + 4711;
      variable yes          : boolean;

      -- Words that wait for their way back to the master
      variable queue        : word_array(0 to C_QUEUE - 1);
      variable queue_first  : flag_array(0 to C_QUEUE - 1);
      variable head, tail   : natural range 0 to C_QUEUE - 1 := 0;
      variable bursts       : natural := 0;
      variable latency      : integer := 0;

      -- The write burst that is running
      variable write_left   : natural := 0;
      variable write_addr   : natural := 0;

      -- What the master said in the last cycle
      variable stalled      : boolean := false;
      variable last_command : std_logic_vector(G_ADDRESS_SIZE + G_BURST_SIZE + 1 downto 0);
      variable last_data    : std_logic_vector(G_DATA_SIZE + C_BYTES - 1 downto 0);

      variable word         : natural;
      variable errors       : natural := 0;

      procedure fail(constant message : in string) is
      begin
         errors := errors + 1;
         report avm_test_memory'path_name & " " & message severity error;
      end procedure fail;

      impure function read_word(address : natural) return std_logic_vector is
         variable data : std_logic_vector(G_DATA_SIZE - 1 downto 0);
      begin
         for i in 0 to C_BYTES - 1 loop
            data(8 * i + 7 downto 8 * i) := mem((address mod C_WORDS) * C_BYTES + i);
         end loop;
         return data;
      end function read_word;

   begin
      if not started then
         for i in mem'range loop
            mem(i) := init_byte(i);
         end loop;
         started := true;
      end if;

      if rising_edge(clk_i) then
         avm_readdatavalid_o <= '0';
         avm_readdata_o      <= (others => 'X');

         -- A command stays as it is until it is accepted
         if stalled and rst_i = '0' then
            if last_command /= avm_write_i & avm_read_i & avm_address_i & avm_burstcount_i then
               fail("The command changed during waitrequest");
            elsif avm_write_i = '1' and last_data /= avm_writedata_i & avm_byteenable_i then
               fail("The write data changed during waitrequest");
            end if;
         end if;
         stalled      := (avm_write_i = '1' or avm_read_i = '1') and avm_waitrequest_o = '1' and rst_i = '0';
         last_command := avm_write_i & avm_read_i & avm_address_i & avm_burstcount_i;
         last_data    := avm_writedata_i & avm_byteenable_i;

         if avm_waitrequest_o = '0' and rst_i = '0' then
            if avm_write_i = '1' and avm_read_i = '1' then
               fail("Read and write in the same cycle");
            end if;
            if (avm_write_i = '1' or avm_read_i = '1') and unsigned(avm_burstcount_i) = 0 then
               fail("A burst of zero words");
            end if;

            if avm_write_i = '1' then
               if write_left = 0 then
                  write_left := to_integer(unsigned(avm_burstcount_i));
                  write_addr := to_integer(unsigned(avm_address_i) mod C_WORDS);
               end if;
               for i in 0 to C_BYTES - 1 loop
                  if avm_byteenable_i(i) = '1' then
                     mem((write_addr mod C_WORDS) * C_BYTES + i) := avm_writedata_i(8 * i + 7 downto 8 * i);
                  end if;
               end loop;
               write_addr := write_addr + 1;
               write_left := write_left - 1;
            end if;

            if avm_read_i = '1' then
               if write_left /= 0 then
                  fail("A read inside a write burst");
               end if;
               if G_FULL_READS and (and avm_byteenable_i) = '0' then
                  fail("A read without all byte enables");
               end if;
               word := to_integer(unsigned(avm_address_i) mod C_WORDS);
               for i in 0 to to_integer(unsigned(avm_burstcount_i)) - 1 loop
                  queue(head)       := read_word(word + i);
                  queue_first(head) := i = 0;
                  head              := (head + 1) mod C_QUEUE;
               end loop;
               bursts       := bursts + 1;
               words_read_o <= words_read_o + to_integer(unsigned(avm_burstcount_i));
               if bursts = 1 then
                  random(seed1, seed2, G_MIN_LATENCY, G_MAX_LATENCY, latency);
               end if;
            end if;
         end if;

         -- Send the next word
         if head /= tail then
            if queue_first(tail) and latency > 0 then
               latency := latency - 1;
            else
               chance(seed1, seed2, G_GAP, yes);
               if not yes then
                  avm_readdatavalid_o <= '1';
                  avm_readdata_o      <= queue(tail);
                  tail                := (tail + 1) mod C_QUEUE;
                  if head = tail or queue_first(tail) then
                     bursts := bursts - 1;
                     random(seed1, seed2, G_MIN_LATENCY, G_MAX_LATENCY, latency);
                  end if;
               end if;
            end if;
         end if;

         chance(seed1, seed2, G_STALL, yes);
         avm_waitrequest_o <= '1' when yes or bursts >= G_PENDING else '0';

         if invert_i = '1' then
            for i in mem'range loop
               mem(i) := not mem(i);
            end loop;
         end if;

         if rst_i = '1' then
            avm_readdatavalid_o <= '0';
            avm_waitrequest_o   <= '1';
            head                := 0;
            tail                := 0;
            bursts              := 0;
            write_left          := 0;
         end if;

         errors_o <= errors;
      end if;
   end process memory_proc;

end architecture simulation;
