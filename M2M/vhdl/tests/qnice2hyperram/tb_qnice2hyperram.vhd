----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: a reset of the HyperRAM while QNICE reads and writes (issue #82)
--
--    QNICE bus -> qnice2hyperram -> avm_fifo -> bridge_memory.vhd
--    |------- not reset ----------|----- reset, like hr_rst ----|
--
-- The bench plays the QNICE CPU. It runs short programs of reads and writes, and
-- while a program runs, the reset comes: in every clock cycle of the HyperRAM once,
-- as a long one and as a short one. In the random part both happen at any time.
-- After each program the bench waits, and reads back what it has written.
--
-- The rules:
--    hang      QNICE never waits forever.
--    wrong     Every read returns the data of its own address.
--    unpaired  Every read gets exactly one answer. A second one could be taken for
--              the answer of a later read.
--    twice     Every write leaves the queue of avm_fifo exactly once and in order.
--    lost      A reset may only cost the write that was the last command to leave the
--              queue before the reset: the memory was still working on it. All
--              writes that wait in the queue are done after the reset.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library xpm;
use xpm.vcomponents.all;

use work.avm_test_pkg.all;

entity tb_qnice2hyperram is
   generic (
      -- What happens at the QNICE side when the HyperRAM is in reset:
      --    hold    the watchdog of the bridge stands still
      --    none    nothing
      --    flush   the QNICE end of avm_fifo is reset, too
      G_CURE           : string   := "hold";
      G_TIMEOUT_CYCLES : natural  := 200;      -- watchdog of the bridge
      G_REAL           : boolean  := false;    -- see bridge_memory.vhd
      G_INIT_CLOCKS    : natural  := 60;       -- see bridge_memory.vhd
      G_STALL          : natural  := 20;       -- see bridge_memory.vhd
      G_FIRST_PROGRAM  : positive := 1;
      G_LAST_PROGRAM   : positive := 10;
      G_OFFSETS        : natural  := 120;      -- how many places for the reset in each program
      G_STEP           : positive := 1;        -- clocks between two places
      G_LONG_RESET     : positive := 1500;     -- clocks
      G_SHORT_RESET    : natural  := 40;       -- clocks, 0: only long resets
      G_RANDOM         : natural  := 0;        -- number of random commands instead of the programs
      G_SURPLUS        : boolean  := false;    -- an answer that belongs to nobody comes with each read
      G_QNICE_HALF_PS  : positive := 10000;
      G_HR_HALF_PS     : positive := 5000;
      G_PHASE_PS       : natural  := 0;        -- of the QNICE clock
      G_SEED           : positive := 1
   );
end entity tb_qnice2hyperram;

architecture simulation of tb_qnice2hyperram is

   -- R read, W write, D an instruction that reads two addresses: ADD @R0, @R1. Before
   -- each command QNICE fetches and decodes the instruction, at least 3 cycles.
   constant C_PROGRAM_LENGTH : positive := 28;
   subtype  program_t is string(1 to C_PROGRAM_LENGTH);
   type     program_array is array (positive range <>) of program_t;
   constant C_PROGRAMS : program_array := (
      "R                           ",
      "RRRRRRRR                    ",
      "WRWRWRWR                    ",
      -- 16 commands fit into the queue
      "WWWWWWWWWWWWWWRRRR          ",
      "WWWWWWWWWWWWWWWRRRR         ",
      "WWWWWWWWWWWWWWWWRRRR        ",
      "WWWWWWWWWWWWWWWWWRRRR       ",
      "WWWWWWWWWWWWWWWWWWWWWWWWRR  ",
      "RWRRWWRRR                   ",
      "DDRDWD                      ");

   -- The bench reads below C_WRITE_BASE and writes above it
   constant C_WRITE_BASE  : natural := 1024;
   constant C_WRITE_WORDS : natural := 2048;

   -- QNICE may have to wait for the reset, for the start of the memory, for a full
   -- queue and twice for the watchdog. After that the bench calls it a hang. Random
   -- resets can catch the same read many times.
   constant C_LIMIT : positive := (2 * G_LONG_RESET + 2 * G_INIT_CLOCKS + 5000) * (1 + 20 * boolean'pos(G_RANDOM > 0));

   ----------------------------------------------------------------------------------
   -- Log of the writes: what QNICE has sent, and when it left the queue
   ----------------------------------------------------------------------------------

   constant C_MAX_WRITES : positive := 32768;

   type log_t is protected
      procedure sent(address, data : natural);
      procedure left_queue(address, data : natural);
      procedure read_left_queue;
      procedure reset_begins;
      impure function writes return natural;
      impure function address_of(index : natural) return natural;
      impure function data_of(index : natural) return natural;
      impure function may_be_lost(index : natural) return boolean;
      impure function order_errors return natural;
      impure function writes_left return natural;
      impure function reads_left return natural;
      procedure clear;
   end protected log_t;

   type log_t is protected body
      type natural_array is array (0 to C_MAX_WRITES - 1) of natural;
      type boolean_array is array (0 to C_MAX_WRITES - 1) of boolean;
      variable addresses     : natural_array;
      variable datas         : natural_array;
      variable endangered    : boolean_array := (others => false);
      variable sent_count    : natural := 0;
      variable left_count    : natural := 0;
      variable read_count    : natural := 0;
      variable errors        : natural := 0;
      variable last_is_write : boolean := false;

      procedure sent(address, data : natural) is
      begin
         addresses(sent_count)  := address;
         datas(sent_count)      := data;
         endangered(sent_count) := false;
         sent_count             := sent_count + 1;
      end procedure sent;

      procedure left_queue(address, data : natural) is
      begin
         if left_count < sent_count and
            addresses(left_count) = address and datas(left_count) = data then
            left_count := left_count + 1;
         else
            errors := errors + 1;
         end if;
         last_is_write := true;
      end procedure left_queue;

      procedure read_left_queue is
      begin
         read_count    := read_count + 1;
         last_is_write := false;
      end procedure read_left_queue;

      procedure reset_begins is
      begin
         if last_is_write and left_count > 0 then
            endangered(left_count - 1) := true;
         end if;
      end procedure reset_begins;

      impure function writes return natural is
      begin
         return sent_count;
      end function writes;

      impure function address_of(index : natural) return natural is
      begin
         return addresses(index);
      end function address_of;

      impure function data_of(index : natural) return natural is
      begin
         return datas(index);
      end function data_of;

      impure function may_be_lost(index : natural) return boolean is
      begin
         return endangered(index);
      end function may_be_lost;

      impure function order_errors return natural is
      begin
         return errors;
      end function order_errors;

      impure function writes_left return natural is
      begin
         return left_count;
      end function writes_left;

      impure function reads_left return natural is
      begin
         return read_count;
      end function reads_left;

      procedure clear is
      begin
         sent_count    := 0;
         left_count    := 0;
         last_is_write := false;
      end procedure clear;
   end protected body log_t;

   shared variable write_log : log_t;

   ----------------------------------------------------------------------------------
   -- Signals
   ----------------------------------------------------------------------------------

   signal qnice_clk       : std_logic := '0';
   signal qnice_rst       : std_logic := '1';
   signal hr_clk          : std_logic := '0';
   signal hr_rst          : std_logic;
   signal hr_arst         : std_logic := '1';    -- the reset button, not synchronous to any clock
   signal qnice_hr_rst    : std_logic;           -- hr_rst in the clock domain of QNICE
   signal bridge_hold     : std_logic;
   signal fifo_rst        : std_logic;

   signal qnice_cs        : std_logic := '0';
   signal qnice_we        : std_logic := '0';
   signal qnice_addr      : std_logic_vector(31 downto 0) := (others => '0');
   signal qnice_wdata     : std_logic_vector(15 downto 0) := (others => '0');
   signal qnice_rdata     : std_logic_vector(15 downto 0);
   signal qnice_wait      : std_logic;

   signal q_write         : std_logic;
   signal q_read          : std_logic;
   signal q_address       : std_logic_vector(31 downto 0);
   signal q_writedata     : std_logic_vector(15 downto 0);
   signal q_byteenable    : std_logic_vector(1 downto 0);
   signal q_burstcount    : std_logic_vector(7 downto 0);
   signal q_readdata      : std_logic_vector(15 downto 0);
   signal q_readdatavalid : std_logic;
   signal q_waitrequest   : std_logic;

   -- What the bridge sees: the answers of the queue, and the surplus ones
   signal surplus         : std_logic := '0';
   signal b_readdata      : std_logic_vector(15 downto 0);
   signal b_readdatavalid : std_logic;

   signal m_write         : std_logic;
   signal m_read          : std_logic;
   signal m_address       : std_logic_vector(31 downto 0);
   signal m_writedata     : std_logic_vector(15 downto 0);
   signal m_byteenable    : std_logic_vector(1 downto 0);
   signal m_burstcount    : std_logic_vector(7 downto 0);
   signal m_readdata      : std_logic_vector(15 downto 0);
   signal m_readdatavalid : std_logic;
   signal m_waitrequest   : std_logic;

   -- From the CPU to the reset process
   signal press           : boolean := false;    -- toggles
   signal press_after     : natural := 0;        -- clocks
   signal press_length    : natural := 0;        -- clocks
   signal random_resets   : boolean := false;

   signal answers         : natural := 0;        -- that came back to the bridge
   signal resets          : natural := 0;
   signal queue_full      : natural := 0;        -- how often the queue got full

begin

   qnice_clk_proc : process
   begin
      wait for G_PHASE_PS * 1 ps;
      loop
         wait for G_QNICE_HALF_PS * 1 ps;
         qnice_clk <= not qnice_clk;
      end loop;
   end process qnice_clk_proc;

   hr_clk    <= not hr_clk after G_HR_HALF_PS * 1 ps;
   qnice_rst <= '0' after 1 us;

   -- As in clk_m2m.vhd: the button resets the HyperRAM at once, and the end of the
   -- reset is synchronous to the clock
   hr_rst_inst : xpm_cdc_async_rst
      generic map (
         RST_ACTIVE_HIGH => 1,
         DEST_SYNC_FF    => 6
      )
      port map (
         src_arst  => hr_arst,
         dest_clk  => hr_clk,
         dest_arst => hr_rst
      ); -- hr_rst_inst

   -- As in framework.vhd
   qnice_hr_rst_inst : xpm_cdc_single
      port map (
         src_clk  => hr_clk,
         src_in   => hr_rst,
         dest_clk => qnice_clk,
         dest_out => qnice_hr_rst
      ); -- qnice_hr_rst_inst

   assert G_CURE = "hold" or G_CURE = "none" or G_CURE = "flush"
      report "Unknown G_CURE" severity failure;

   bridge_hold <= qnice_hr_rst when G_CURE = "hold" else '0';
   fifo_rst    <= qnice_rst or qnice_hr_rst when G_CURE = "flush" else qnice_rst;

   b_readdata      <= X"DEAD" when surplus = '1' else q_readdata;
   b_readdatavalid <= q_readdatavalid or surplus;

   dut_inst : entity work.qnice2hyperram
      generic map (
         G_TIMEOUT_CYCLES => G_TIMEOUT_CYCLES
      )
      port map (
         clk_i                 => qnice_clk,
         rst_i                 => qnice_rst,
         s_qnice_wait_o        => qnice_wait,
         s_qnice_address_i     => qnice_addr,
         s_qnice_cs_i          => qnice_cs,
         s_qnice_write_i       => qnice_we,
         s_qnice_writedata_i   => qnice_wdata,
         s_qnice_byteenable_i  => "11",
         s_qnice_readdata_o    => qnice_rdata,
         m_avm_rst_i           => bridge_hold,
         m_avm_write_o         => q_write,
         m_avm_read_o          => q_read,
         m_avm_address_o       => q_address,
         m_avm_writedata_o     => q_writedata,
         m_avm_byteenable_o    => q_byteenable,
         m_avm_burstcount_o    => q_burstcount,
         m_avm_readdata_i      => b_readdata,
         m_avm_readdatavalid_i => b_readdatavalid,
         m_avm_waitrequest_i   => q_waitrequest
      ); -- dut_inst

   -- With the generics of framework.vhd
   fifo_inst : entity work.avm_fifo
      generic map (
         G_WR_DEPTH     => 16,
         G_RD_DEPTH     => 16,
         G_FILL_SIZE    => 1,
         G_ADDRESS_SIZE => 32,
         G_DATA_SIZE    => 16
      )
      port map (
         s_clk_i               => qnice_clk,
         s_rst_i               => fifo_rst,
         s_avm_waitrequest_o   => q_waitrequest,
         s_avm_write_i         => q_write,
         s_avm_read_i          => q_read,
         s_avm_address_i       => q_address,
         s_avm_writedata_i     => q_writedata,
         s_avm_byteenable_i    => q_byteenable,
         s_avm_burstcount_i    => q_burstcount,
         s_avm_readdata_o      => q_readdata,
         s_avm_readdatavalid_o => q_readdatavalid,
         m_clk_i               => hr_clk,
         m_rst_i               => hr_rst,
         m_avm_waitrequest_i   => m_waitrequest,
         m_avm_write_o         => m_write,
         m_avm_read_o          => m_read,
         m_avm_address_o       => m_address,
         m_avm_writedata_o     => m_writedata,
         m_avm_byteenable_o    => m_byteenable,
         m_avm_burstcount_o    => m_burstcount,
         m_avm_readdata_i      => m_readdata,
         m_avm_readdatavalid_i => m_readdatavalid
      ); -- fifo_inst

   memory_inst : entity work.bridge_memory
      generic map (
         G_REAL        => G_REAL,
         G_INIT_CLOCKS => G_INIT_CLOCKS,
         G_STALL       => G_STALL,
         G_SEED        => G_SEED
      )
      port map (
         clk_i               => hr_clk,
         rst_i               => hr_rst,
         avm_waitrequest_o   => m_waitrequest,
         avm_write_i         => m_write,
         avm_read_i          => m_read,
         avm_address_i       => m_address,
         avm_writedata_i     => m_writedata,
         avm_byteenable_i    => m_byteenable,
         avm_burstcount_i    => m_burstcount,
         avm_readdata_o      => m_readdata,
         avm_readdatavalid_o => m_readdatavalid
      ); -- memory_inst

   ----------------------------------------------------------------------------------
   -- Observers
   ----------------------------------------------------------------------------------

   queue_proc : process (hr_clk)
      variable hr_rst_d : std_logic := '1';
   begin
      if rising_edge(hr_clk) then
         if m_waitrequest = '0' then
            if m_write = '1' then
               write_log.left_queue(to_integer(unsigned(m_address(15 downto 0))),
                                    to_integer(unsigned(m_writedata)));
            elsif m_read = '1' then
               write_log.read_left_queue;
            end if;
         end if;
         -- A command that leaves the queue in the first clock of the reset counts as before
         if hr_rst = '1' and hr_rst_d = '0' then
            write_log.reset_begins;
         end if;
         hr_rst_d := hr_rst;
      end if;
   end process queue_proc;

   answer_proc : process (qnice_clk)
      variable waitrequest_d : std_logic := '0';
   begin
      if rising_edge(qnice_clk) then
         if q_readdatavalid = '1' then
            answers <= answers + 1;
         end if;
         if q_waitrequest = '1' and waitrequest_d = '0' then
            queue_full <= queue_full + 1;
         end if;
         waitrequest_d := q_waitrequest;
      end if;
   end process answer_proc;

   ----------------------------------------------------------------------------------
   -- The reset button
   ----------------------------------------------------------------------------------

   reset_proc : process
      variable seed1 : positive := G_SEED + 11;
      variable seed2 : positive := G_SEED + 1717;
      variable clocks : natural;

      procedure press_button(length : natural) is
      begin
         hr_arst <= '1';
         resets  <= resets + 1;
         wait for length * 2 * G_HR_HALF_PS * 1 ps;
         hr_arst <= '0';
      end procedure press_button;
   begin
      wait for 1 us;
      hr_arst <= '0';
      loop
         if random_resets then
            -- many short gaps, a few long ones
            random(seed1, seed2, 1, 4, clocks);
            if clocks = 1 then
               random(seed1, seed2, 1, 6000, clocks);
            else
               random(seed1, seed2, 1, 600, clocks);
            end if;
            wait for clocks * 2 * G_HR_HALF_PS * 1 ps + 3 ns;
            random(seed1, seed2, 1, 3, clocks);
            if clocks = 1 then
               random(seed1, seed2, G_SHORT_RESET, G_LONG_RESET, clocks);
            else
               random(seed1, seed2, G_SHORT_RESET, 3 * G_SHORT_RESET, clocks);
            end if;
            if random_resets then
               press_button(clocks);
            end if;
         else
            wait on press, random_resets;
            if press'event then
               wait for press_after * 2 * G_HR_HALF_PS * 1 ps + 3 ns;
               press_button(press_length);
            end if;
         end if;
      end loop;
   end process reset_proc;

   ----------------------------------------------------------------------------------
   -- QNICE
   ----------------------------------------------------------------------------------

   cpu_proc : process
      variable seed1         : positive := G_SEED + 5;
      variable seed2         : positive := G_SEED + 4711;
      variable reads         : natural  := 0;
      variable next_read     : natural  := 0;
      variable next_write    : natural  := 0;
      variable next_data     : natural  := 1;
      variable hang          : natural  := 0;
      variable wrong         : natural  := 0;
      variable unpaired      : natural  := 0;
      variable lost_allowed  : natural  := 0;
      variable lost_queued   : natural  := 0;
      variable most          : natural  := 0;    -- queued writes that one reset has cost
      variable longest       : natural  := 0;    -- cycles that QNICE had to wait for one access
      variable answers_start : integer;
      variable length        : natural;
      variable number        : natural;
      variable gap           : natural;
      variable yes           : boolean;

      type memory_t is array (0 to C_WRITE_BASE + C_WRITE_WORDS - 1) of natural;
      variable expected : memory_t;

      procedure finish is
      begin
         report "COUNTERS hang=" & to_string(hang) &
                " wrong="        & to_string(wrong) &
                " unpaired="     & to_string(unpaired) &
                " twice="        & to_string(write_log.order_errors) &
                " lost="         & to_string(lost_queued) &
                " most="         & to_string(most) &
                " in_work="      & to_string(lost_allowed) &
                " resets="       & to_string(resets) &
                " reads="        & to_string(reads) &
                " repeated="     & to_string(write_log.reads_left - reads) &
                " queue_full="   & to_string(queue_full) &
                " longest="      & to_string(longest);
         if hang + wrong + unpaired + write_log.order_errors + lost_queued = 0 then
            report "tb_qnice2hyperram: ok";
         else
            report "tb_qnice2hyperram: failed";
         end if;
         std.env.finish;
      end procedure finish;

      -- The CPU changes its bus at the rising edge, and looks at the wait signal there
      procedure wait_until_ready is
         variable cycles : natural := 0;
      begin
         loop
            wait until rising_edge(qnice_clk);
            surplus <= '0';
            exit when qnice_wait = '0';
            cycles := cycles + 1;
            if cycles > C_LIMIT then
               hang := hang + 1;
               report "QNICE hangs, address " & to_hstring(qnice_addr) severity warning;
               finish;
            end if;
         end loop;
         if cycles > longest then
            longest := cycles;
         end if;
      end procedure wait_until_ready;

      procedure bus_read(address : natural; data : out natural) is
      begin
         qnice_cs   <= '1';
         qnice_we   <= '0';
         qnice_addr <= std_logic_vector(to_unsigned(address, 32));
         -- In the first cycle the bridge does not wait for an answer yet, so this one has to be ignored
         surplus    <= '1' when G_SURPLUS else '0';
         wait_until_ready;
         data  := to_integer(unsigned(qnice_rdata));
         reads := reads + 1;
      end procedure bus_read;

      procedure check_read(address : natural) is
         variable data : natural;
      begin
         bus_read(address, data);
         if data /= expected(address) then
            wrong := wrong + 1;
            if wrong <= 5 then
               report "Read of address " & to_string(address) & " returned " & to_string(data) &
                      " and not " & to_string(expected(address)) severity warning;
            end if;
         end if;
      end procedure check_read;

      -- The state cs_execute of the CPU: the address of the last read is still on the bus,
      -- but the CPU neither needs the data nor looks at the wait signal
      procedure execute is
      begin
         wait until rising_edge(qnice_clk);
         qnice_cs <= '0';
         qnice_we <= '0';
      end procedure execute;

      procedure pause(cycles : natural) is
      begin
         for i in 1 to cycles loop
            wait until rising_edge(qnice_clk);
         end loop;
      end procedure pause;

      -- The addresses to read are all different, so an answer that belongs to another
      -- read is always wrong
      impure function read_address return natural is
      begin
         next_read := (next_read + 1) mod C_WRITE_BASE;
         return next_read;
      end function read_address;

      procedure command(what : character) is
      begin
         case what is
            when 'R' =>
               check_read(read_address);
               execute;
            when 'D' =>
               check_read(read_address);
               check_read(read_address);
               execute;
            when 'W' =>
               number     := C_WRITE_BASE + next_write;
               next_write := (next_write + 1) mod C_WRITE_WORDS;
               next_data  := (next_data + 1) mod 65536;
               write_log.sent(number, next_data);
               qnice_cs    <= '1';
               qnice_we    <= '1';
               qnice_addr  <= std_logic_vector(to_unsigned(number, 32));
               qnice_wdata <= std_logic_vector(to_unsigned(next_data, 16));
               wait_until_ready;
               qnice_cs    <= '0';
               qnice_we    <= '0';
            when others =>
               null;
         end case;
      end procedure command;

      -- Call it after the last reset: let everything come to rest, then compare
      procedure check_writes is
         variable data        : natural;
         variable lost_before : natural := lost_queued;
      begin
         while hr_arst = '1' or hr_rst = '1' or qnice_hr_rst = '1' loop
            wait until rising_edge(qnice_clk);
         end loop;
         -- the memory starts, and answers that nobody needs come in
         pause(G_INIT_CLOCKS + G_TIMEOUT_CYCLES mod 100000 + 300);
         unpaired := unpaired + abs (answers - answers_start - reads);
         for i in 0 to write_log.writes - 1 loop
            bus_read(write_log.address_of(i), data);
            execute;
            pause(2);
            if data = write_log.data_of(i) then
               expected(write_log.address_of(i)) := data;
            elsif data /= expected(write_log.address_of(i)) then
               wrong := wrong + 1;
            elsif write_log.may_be_lost(i) then
               lost_allowed := lost_allowed + 1;
            else
               lost_queued := lost_queued + 1;
            end if;
         end loop;
         if lost_queued - lost_before > most then
            most := lost_queued - lost_before;
         end if;
         answers_start := answers - reads;
         write_log.clear;
      end procedure check_writes;

   begin
      for i in expected'range loop
         expected(i) := to_integer(unsigned(std_logic_vector'(init_byte(2 * i + 1) & init_byte(2 * i))));
      end loop;

      wait until qnice_rst = '0' and hr_rst = '0';
      pause(G_INIT_CLOCKS + 100);
      answers_start := answers;

      if G_RANDOM = 0 then
         for p in G_FIRST_PROGRAM to G_LAST_PROGRAM loop
            for offset in 0 to G_OFFSETS - 1 loop
               for short in 0 to 1 loop
                  next when short = 1 and G_SHORT_RESET = 0;
                  length := G_SHORT_RESET when short = 1 else G_LONG_RESET;

                  press_after  <= offset * G_STEP;
                  press_length <= length;
                  press        <= not press;
                  for i in program_t'range loop
                     command(C_PROGRAMS(p)(i));
                     pause(3);
                  end loop;
                  -- the reset can come after the end of the program
                  wait for G_OFFSETS * G_STEP * 2 * G_HR_HALF_PS * 1 ps;
                  wait until rising_edge(qnice_clk);
                  check_writes;
               end loop;
            end loop;
         end loop;
      else
         random_resets <= true;
         for i in 1 to G_RANDOM loop
            random(seed1, seed2, 0, 99, number);
            if number < 40 then
               command('R');
            elsif number < 50 then
               command('D');
            elsif number < 52 then
               -- fill the queue
               for j in 1 to 20 loop
                  command('W');
                  pause(3);
               end loop;
            else
               command('W');
            end if;
            random(seed1, seed2, 1, 6, gap);
            pause(gap);
            chance(seed1, seed2, 2, yes);
            if yes then
               random(seed1, seed2, 50, 800, gap);
               pause(gap);
            end if;
            if i mod 1000 = 0 or i = G_RANDOM then
               random_resets <= false;
               pause(8000 + G_LONG_RESET);
               check_writes;
               random_resets <= true;
            end if;
         end loop;
      end if;
      finish;
   end process cpu_proc;

end architecture simulation;
