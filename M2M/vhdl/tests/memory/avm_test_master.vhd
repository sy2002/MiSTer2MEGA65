----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Master with an Avalon port for the benches of M2M/vhdl/memory
--
-- Sends random reads and writes to a small region, so that the requests overlap
-- often, and compares every word that comes back with its own copy of the memory.
-- At the end it reads the whole region once more.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.avm_test_pkg.all;

entity avm_test_master is
   generic (
      G_ADDRESS_SIZE : positive;        -- in bits
      G_DATA_SIZE    : positive;        -- in bits
      G_BURST_SIZE   : positive := 8;   -- in bits
      G_BASE         : natural  := 0;   -- first word of the region
      G_WORDS        : positive := 64;  -- number of words in the region
      G_MAX_BURST    : positive := 8;   -- longest burst in words
      G_REQUESTS     : positive := 10000;
      G_WRITE        : natural  := 30;  -- percent of the requests
      G_BURST        : natural  := 30;  -- percent of the requests that are longer than one word
      G_SEQUENTIAL   : natural  := 60;  -- percent of the requests that go on where the last one ended
      G_IDLE         : natural  := 20;  -- percent of the cycles without a request, also inside a write burst
      G_PENDING      : positive := 4;   -- number of reads that may wait for their data
      G_SEED         : positive := 1
   );
   port (
      clk_i               : in    std_logic;
      rst_i               : in    std_logic;
      avm_waitrequest_i   : in    std_logic;
      avm_write_o         : out   std_logic := '0';
      avm_read_o          : out   std_logic := '0';
      avm_address_o       : out   std_logic_vector(G_ADDRESS_SIZE - 1 downto 0)  := (others => '0');
      avm_writedata_o     : out   std_logic_vector(G_DATA_SIZE - 1 downto 0)     := (others => '0');
      avm_byteenable_o    : out   std_logic_vector(G_DATA_SIZE / 8 - 1 downto 0) := (others => '0');
      avm_burstcount_o    : out   std_logic_vector(G_BURST_SIZE - 1 downto 0)    := (others => '0');
      avm_readdata_i      : in    std_logic_vector(G_DATA_SIZE - 1 downto 0);
      avm_readdatavalid_i : in    std_logic;

      -- For the bench
      done_o              : out   boolean   := false;
      errors_o            : out   natural   := 0
   );
end entity avm_test_master;

architecture simulation of avm_test_master is

   constant C_BYTES   : positive := G_DATA_SIZE / 8;
   constant C_QUEUE   : positive := (G_PENDING + 1) * 2 ** G_BURST_SIZE;
   constant C_TIMEOUT : positive := 5000;

   type byte_array is array (natural range <>) of std_logic_vector(7 downto 0);
   type word_array is array (natural range <>) of std_logic_vector(G_DATA_SIZE - 1 downto 0);
   type natural_array is array (natural range <>) of natural;
   type flag_array is array (natural range <>) of boolean;

begin

   master_proc : process (clk_i)
      variable copy       : byte_array(0 to G_WORDS * C_BYTES - 1);
      variable started    : boolean  := false;
      variable seed1      : positive := G_SEED;
      variable seed2      : positive := G_SEED + 815;
      variable yes        : boolean;
      variable number     : integer;

      -- Words that the memory owes us
      variable queue      : word_array(0 to C_QUEUE - 1);
      variable queue_addr : natural_array(0 to C_QUEUE - 1);
      variable queue_last : flag_array(0 to C_QUEUE - 1);
      variable head, tail : natural range 0 to C_QUEUE - 1 := 0;
      variable pending    : natural := 0;

      -- The request on the bus
      variable active     : boolean := false;
      variable is_write   : boolean := false;
      variable word       : natural := 0; -- counts from the start of the region
      variable next_word  : natural := 0;
      variable length     : natural := 1;
      variable beat       : natural := 0;

      variable requests   : natural := 0;
      variable silence    : natural := 0;
      variable errors     : natural := 0;

      procedure fail(constant message : in string) is
      begin
         errors := errors + 1;
         if errors <= 20 then
            report avm_test_master'path_name & " " & message severity error;
         end if;
      end procedure fail;

      impure function read_word(address : natural) return std_logic_vector is
         variable data : std_logic_vector(G_DATA_SIZE - 1 downto 0);
      begin
         for i in 0 to C_BYTES - 1 loop
            data(8 * i + 7 downto 8 * i) := copy(address * C_BYTES + i);
         end loop;
         return data;
      end function read_word;

      -- Put one word of the write burst on the bus and into our copy
      procedure send_word is
         variable byte : integer;
      begin
         avm_write_o <= '1';
         for i in 0 to C_BYTES - 1 loop
            random(seed1, seed2, 0, 255, byte);
            chance(seed1, seed2, 70, yes);
            avm_writedata_o(8 * i + 7 downto 8 * i) <= std_logic_vector(to_unsigned(byte, 8));
            avm_byteenable_o(i)                     <= '1' when yes else '0';
            if yes then
               copy((word + beat) * C_BYTES + i) := std_logic_vector(to_unsigned(byte, 8));
            end if;
         end loop;
         active := true;
      end procedure send_word;

   begin
      if not started then
         for i in copy'range loop
            copy(i) := init_byte(G_BASE * C_BYTES + i);
         end loop;
         started := true;
      end if;

      if rising_edge(clk_i) then
         silence := silence + 1;

         -- An answer
         if avm_readdatavalid_i = '1' and rst_i = '0' then
            silence := 0;
            if head = tail then
               fail("Read data that nobody asked for");
            else
               if avm_readdata_i /= queue(tail) then
                  fail("Word " & integer'image(queue_addr(tail)) & " reads " & to_hstring(avm_readdata_i) &
                       ", expected " & to_hstring(queue(tail)));
               end if;
               if queue_last(tail) then
                  pending := pending - 1;
               end if;
               tail := (tail + 1) mod C_QUEUE;
            end if;
         end if;

         -- The request on the bus is accepted
         if active and avm_waitrequest_i = '0' then
            silence     := 0;
            avm_write_o <= '0';
            avm_read_o  <= '0';
            active      := false;
            if is_write then
               beat := beat + 1;
            else
               for i in 0 to length - 1 loop
                  queue(head)      := read_word(word + i);
                  queue_addr(head) := G_BASE + word + i;
                  queue_last(head) := i = length - 1;
                  head             := (head + 1) mod C_QUEUE;
               end loop;
               pending := pending + 1;
               beat    := length;
            end if;
         end if;

         -- The next one
         if not active and rst_i = '0' then
            chance(seed1, seed2, G_IDLE, yes);
            if yes then
               null;
            elsif beat < length and is_write then
               send_word;
            elsif requests < G_REQUESTS + G_WORDS and pending < G_PENDING then
               if requests < G_REQUESTS then
                  chance(seed1, seed2, G_WRITE, is_write);
                  chance(seed1, seed2, G_BURST, yes);
                  length := 1;
                  if yes and G_MAX_BURST > 1 then
                     random(seed1, seed2, 2, G_MAX_BURST, length);
                  end if;
                  chance(seed1, seed2, G_SEQUENTIAL, yes);
                  word := next_word;
                  if not yes or word + length > G_WORDS then
                     random(seed1, seed2, 0, G_WORDS - length, word);
                  end if;
                  -- Two accesses to the same word are common: a client that reads bytes does that
                  chance(seed1, seed2, 50, yes);
                  next_word := word + length when yes else word;
               else
                  is_write := false;
                  length   := 1;
                  word     := requests - G_REQUESTS;
               end if;
               requests         := requests + 1;
               beat             := 0;
               avm_address_o    <= std_logic_vector(to_unsigned(G_BASE + word, G_ADDRESS_SIZE));
               avm_burstcount_o <= std_logic_vector(to_unsigned(length, G_BURST_SIZE));
               if is_write then
                  send_word;
               else
                  random(seed1, seed2, 1, 2 ** C_BYTES - 1, number);
                  avm_byteenable_o <= std_logic_vector(to_unsigned(number, C_BYTES));
                  avm_read_o       <= '1';
                  active           := true;
               end if;
            end if;
         end if;

         if requests = G_REQUESTS + G_WORDS and not active and pending = 0 then
            done_o <= true;
         elsif silence > C_TIMEOUT then
            fail("Nothing happens any more: " & integer'image(pending) & " reads wait for their data");
            done_o <= true;
         end if;

         if rst_i = '1' then
            silence := 0;
         end if;
         errors_o <= errors;
      end if;
   end process master_proc;

end architecture simulation;
