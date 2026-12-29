----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- The model of xpm_fifo_axis in xpm_vcomponents.vhd has the clock cycles of the
-- macro. This test holds them fast: what fits into the FIFO, how long a word and
-- a free place need to the other side, what a reset of one clock does to the words
-- before and after it, and how long the FIFO takes no words after it.
-- README.md describes the same numbers.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library xpm;
use xpm.vcomponents.all;

entity fifo_test is
   generic (
      G_COMMON    : boolean := false;              -- one clock for both sides of the FIFO
      G_STAGES    : natural := 2;                  -- CDC_SYNC_STAGES
      G_S_HALF_PS : natural := 5000;               -- half period of the writing clock
      G_M_HALF_PS : natural := 5003;               -- half period of the reading clock
      G_PAUSE     : natural := 29                  -- writing clocks without s_axis_tready after a reset
   );
end entity fifo_test;

architecture test of fifo_test is

   constant C_DEPTH : natural := 16;

   -- one number for a common clock and one for two clocks
   function choose(common, independent : natural) return natural is
   begin
      if G_COMMON then
         return common;
      end if;
      return independent;
   end function choose;

   function clocking_mode return string is
   begin
      if G_COMMON then
         return "common_clock";
      end if;
      return "independent_clock";
   end function clocking_mode;

   constant C_CAPACITY : natural := choose(C_DEPTH + 2, C_DEPTH + 1);

   -- Writing clocks in which the FIFO takes and loses words, from the first clock with the reset on
   constant C_TAKEN    : natural := choose(4, G_STAGES + 1);

   -- Reading clocks in which old words still come out, after s_axis_tready has fallen
   constant C_OLD      : natural := choose(0, G_STAGES + 1);

   -- With two clocks the pause after a reset depends a bit on the phase between them
   constant C_PHASE    : natural := choose(0, 2);

   constant C_UNKNOWN  : std_logic_vector(31 downto 0) := (others => 'X');

   signal running  : std_logic := '1';
   signal s_clk    : std_logic := '0';
   signal m_clk    : std_logic := '0';
   signal r_clk    : std_logic;                    -- the clock of the reading side

   signal s_rst_n  : std_logic := '0';
   signal s_valid  : std_logic := '0';
   signal s_ready  : std_logic;
   signal s_data   : std_logic_vector(31 downto 0) := (others => '0');
   signal s_fill   : std_logic_vector(4 downto 0);
   signal m_ready  : std_logic := '0';
   signal m_valid  : std_logic;
   signal m_data   : std_logic_vector(31 downto 0);
   signal m_fill   : std_logic_vector(4 downto 0);

   -- Every word is a number. "taken" is the number of the next one.
   signal offer    : boolean := false;
   signal taken    : natural := 0;
   signal received : natural := 0;                 -- how many words came out
   signal last     : natural := 0;                 -- the last one of them

   signal waiting  : natural := 0;                 -- writing clocks since s_axis_tready has fallen
   signal pause    : natural := 0;                 -- the last time from falling to rising

begin

   -- The offset keeps the edges of the two clocks apart
   s_clk <= not s_clk after G_S_HALF_PS * 1 ps when running = '1';
   m_clk <= not m_clk after G_M_HALF_PS * 1 ps when running = '1' and now > 0 ps else '1' after 1 ps;
   r_clk <= s_clk when G_COMMON else m_clk;

   -- Inputs change a bit after the edge, so that the order of the delta cycles does not matter
   s_valid <= '1' after 100 ps when offer else '0' after 100 ps;
   s_data  <= std_logic_vector(to_unsigned(taken, 32)) after 100 ps;

   count_proc : process (s_clk, m_clk)
   begin
      if rising_edge(s_clk) then
         if s_valid = '1' and s_ready = '1' then
            taken <= taken + 1;
         end if;
      end if;
      if (G_COMMON and rising_edge(s_clk)) or (not G_COMMON and rising_edge(m_clk)) then
         if m_valid = '1' and m_ready = '1' then
            received <= received + 1;
            last     <= to_integer(unsigned(m_data));
         end if;
      end if;
   end process count_proc;

   pause_proc : process (s_clk)
   begin
      if rising_edge(s_clk) then
         waiting <= waiting + 1;
         if s_ready = '1' then
            waiting <= 0;
            if waiting > 0 then
               pause <= waiting;
            end if;
         end if;
      end if;
   end process pause_proc;

   unknown_proc : process (r_clk)
   begin
      if rising_edge(r_clk) then
         assert m_valid = '1' or m_data = C_UNKNOWN
            report "fifo_test: there is data without m_axis_tvalid" severity failure;
      end if;
   end process unknown_proc;

   fifo_inst : xpm_fifo_axis
      generic map (
         CDC_SYNC_STAGES     => G_STAGES,
         CLOCKING_MODE       => clocking_mode,
         FIFO_DEPTH          => C_DEPTH,
         RD_DATA_COUNT_WIDTH => 5,
         TDATA_WIDTH         => 32,
         USE_ADV_FEATURES    => "1404",
         WR_DATA_COUNT_WIDTH => 5
      )
      port map (
         almost_empty_axis  => open,
         almost_full_axis   => open,
         dbiterr_axis       => open,
         injectdbiterr_axis => '0',
         injectsbiterr_axis => '0',
         m_aclk             => m_clk,
         m_axis_tdata       => m_data,
         m_axis_tdest       => open,
         m_axis_tid         => open,
         m_axis_tkeep       => open,
         m_axis_tlast       => open,
         m_axis_tready      => m_ready,
         m_axis_tstrb       => open,
         m_axis_tuser       => open,
         m_axis_tvalid      => m_valid,
         prog_empty_axis    => open,
         prog_full_axis     => open,
         rd_data_count_axis => m_fill,
         s_aclk             => s_clk,
         s_aresetn          => s_rst_n,
         s_axis_tdata       => s_data,
         s_axis_tdest       => (others => '0'),
         s_axis_tid         => (others => '0'),
         s_axis_tkeep       => (others => '1'),
         s_axis_tlast       => '0',
         s_axis_tready      => s_ready,
         s_axis_tstrb       => (others => '1'),
         s_axis_tuser       => (others => '0'),
         s_axis_tvalid      => s_valid,
         sbiterr_axis       => open,
         wr_data_count_axis => s_fill
      ); -- fifo_inst

   test_proc : process

      -- Wait for edges of a clock, and then until the inputs and outputs have settled
      procedure s_edges(count : natural) is
      begin
         for i in 1 to count loop
            wait until rising_edge(s_clk);
         end loop;
         wait for 200 ps;
      end procedure s_edges;

      procedure m_edges(count : natural) is
      begin
         for i in 1 to count loop
            wait until rising_edge(r_clk);
         end loop;
         wait for 200 ps;
      end procedure m_edges;

      -- Take words out until the FIFO is empty
      procedure drain is
      begin
         m_ready <= '1';
         m_edges(C_DEPTH + 40);
         s_edges(40);
         m_ready <= '0';
         m_edges(2);
         assert m_valid = '0' and s_ready = '1' and unsigned(s_fill) = 0 and unsigned(m_fill) = 0
            report "fifo_test: the FIFO is not empty" severity failure;
      end procedure drain;

      procedure put(count : natural) is
         constant C_BEFORE : natural := taken;
      begin
         offer <= true;
         s_edges(count);
         offer <= false;
         wait for 200 ps;
         assert taken = C_BEFORE + count
            report "fifo_test: the FIFO does not take a word in each clock" severity failure;
      end procedure put;

      procedure check_pause is
      begin
         assert abs(pause - G_PAUSE) <= C_PHASE
            report "fifo_test: after a reset the FIFO takes no words for " & integer'image(pause) & " clocks instead of " &
                   integer'image(G_PAUSE) severity failure;
      end procedure check_pause;

      variable before : natural;
      variable count  : natural;
   begin
      s_edges(10);
      s_rst_n <= '1';
      s_edges(150);
      drain;

      -- How long a word needs
      put(1);
      if not G_COMMON then
         s_edges(1);
      end if;
      m_edges(choose(1, G_STAGES + 3));
      assert m_valid = '0'
         report "fifo_test: a word comes out too early" severity failure;
      m_edges(1);
      assert m_valid = '1' and m_data = std_logic_vector(to_unsigned(taken - 1, 32))
         report "fifo_test: a word comes out too late" severity failure;

      -- The count of the reading side needs as long for the next word
      put(1);
      if not G_COMMON then
         s_edges(1);
         m_edges(G_STAGES + 3);
      end if;
      assert unsigned(m_fill) = 1
         report "fifo_test: the reading side counts a word too early" severity failure;
      m_edges(1);
      assert unsigned(m_fill) = 2
         report "fifo_test: the reading side counts a word too late" severity failure;
      drain;

      -- What fits into the FIFO
      before := taken;
      offer  <= true;
      s_edges(150);
      assert s_ready = '0' and taken - before = C_CAPACITY and unsigned(s_fill) = C_CAPACITY and unsigned(m_fill) = C_CAPACITY
         report "fifo_test: " & integer'image(taken - before) & " words fit into the FIFO instead of " &
                integer'image(C_CAPACITY) severity failure;
      offer <= false;

      -- How long a free place needs
      m_ready <= '1';
      m_edges(1);
      m_ready <= '0';
      if not G_COMMON then
         m_edges(1);
         s_edges(G_STAGES + 1);
         assert s_ready = '0'
            report "fifo_test: the writing side sees a free place too early" severity failure;
         s_edges(1);
      end if;
      assert s_ready = '1'
         report "fifo_test: the writing side sees a free place too late" severity failure;
      drain;

      -- A reset of one clock. Three old words wait on the reading side, and the writing side goes on.
      put(3);
      s_edges(80);
      assert m_valid = '1' and unsigned(m_fill) = 3
         report "fifo_test: the old words are missing" severity failure;
      before  := taken;
      offer   <= true;
      s_rst_n <= '0';
      s_edges(1);
      s_rst_n <= '1';
      count := 1;                                  -- clocks since the first one with the reset
      while s_ready = '1' and count < 50 loop
         s_edges(1);
         count := count + 1;
      end loop;
      assert count = C_TAKEN and taken - before = C_TAKEN
         report "fifo_test: after a reset the FIFO takes words for " & integer'image(count) & " clocks instead of " &
                integer'image(C_TAKEN) severity failure;

      count := 0;
      while m_valid = '1' and count < 50 loop
         assert m_data = std_logic_vector(to_unsigned(before - 3, 32))
            report "fifo_test: an old word has changed" severity failure;
         m_edges(1);
         count := count + 1;
      end loop;
      assert count = C_OLD
         report "fifo_test: after a reset the old words are there for " & integer'image(count) & " clocks instead of " &
                integer'image(C_OLD) severity failure;

      -- The first word after the reset is the first one that comes out
      before := taken;
      m_ready <= '1';
      wait until received'event for 5 us;
      wait for 1 ps;
      assert received'last_event < 1 ns and last = before
         report "fifo_test: the first word after a reset is number " & integer'image(last) & " instead of " &
                integer'image(before) severity failure;
      check_pause;
      offer <= false;
      wait for 200 ps;
      m_edges(2);
      s_edges(80);
      drain;

      -- A word that comes together with the reset is lost. But with a common clock, or if the reading
      -- clock is much faster, the word is already outside when the reset gets there.
      before  := received;
      m_ready <= '1';
      offer   <= true;
      s_rst_n <= '0';
      s_edges(1);
      offer   <= false;
      s_rst_n <= '1';
      s_edges(150);
      check_pause;
      if G_COMMON or G_S_HALF_PS > 4 * G_M_HALF_PS then
         assert received = before + 1 and last = taken - 1
            report "fifo_test: the word that came with the reset is not there" severity failure;
      elsif G_S_HALF_PS < 2 * G_M_HALF_PS then
         assert received = before
            report "fifo_test: a word came through the reset" severity failure;
      end if;
      drain;

      report "fifo_test: done";
      running <= '0';
      wait;
   end process test_proc;

end architecture test;
