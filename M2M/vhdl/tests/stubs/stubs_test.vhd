----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Self-test of the behavioral models in xpm_vcomponents.vhd: random traffic and random resets for
-- the FIFO, and the delays of the synchronizers. fifo_test.vhd checks the clock cycles of the FIFO.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

library xpm;
use xpm.vcomponents.all;

entity stubs_test is
   generic (
      G_COMMON    : boolean := false;              -- one clock for both sides of the FIFO
      G_S_HALF_PS : natural := 5000;               -- half period of the writing clock
      G_M_HALF_PS : natural := 7300                -- half period of the reading clock
   );
end entity stubs_test;

architecture test of stubs_test is

   constant C_WORDS  : natural := 2000;
   constant C_RESETS : natural := 2000;
   constant C_DEPTH  : natural := 16;
   constant C_STAGES : natural := 2;

   -- After a reset of one clock the FIFO still takes words for this many clocks, and loses them.
   function window return natural is
   begin
      if G_COMMON then
         return 3;
      end if;
      return C_STAGES;
   end function window;
   constant C_WINDOW : natural := window;

   -- What fits into the FIFO: the memory, without one place between two clocks, and two registers behind it
   function capacity return natural is
   begin
      if G_COMMON then
         return C_DEPTH + 2;
      end if;
      return C_DEPTH + 1;
   end function capacity;

   function clocking_mode return string is
   begin
      if G_COMMON then
         return "common_clock";
      end if;
      return "independent_clock";
   end function clocking_mode;

   signal running      : std_logic := '1';
   signal s_clk        : std_logic := '0';
   signal m_clk        : std_logic := '0';

   -- The upper half of a word is the number of resets, the lower half counts the words since then.
   signal s_rst_n      : std_logic := '0';
   signal s_ready      : std_logic;
   signal s_valid      : std_logic := '0';
   signal s_data       : std_logic_vector(31 downto 0) := (others => '0');
   signal s_keep       : std_logic_vector(3 downto 0);
   signal s_last       : std_logic;
   signal s_user       : std_logic_vector(2 downto 0);
   signal s_fill       : std_logic_vector(4 downto 0);
   signal m_ready      : std_logic := '0';
   signal m_valid      : std_logic;
   signal m_data       : std_logic_vector(31 downto 0);
   signal m_keep       : std_logic_vector(3 downto 0);
   signal m_last       : std_logic;
   signal m_user       : std_logic_vector(2 downto 0);
   signal m_fill       : std_logic_vector(4 downto 0);

   signal resets       : natural := 0;
   signal pause        : boolean := false;         -- the writing side sends nothing
   signal stall        : boolean := false;         -- the reading side takes nothing
   signal rd_resets    : natural := 0;
   signal rd_words     : natural := 0;             -- number of the next word
   signal gaps         : natural := 0;             -- how often words were lost after a reset

   -- For each reset: the first word that the FIFO took after the window. It has to arrive.
   type t_words is array (natural range <>) of integer;
   signal first_safe   : t_words(0 to C_RESETS+2) := (others => -1);

   signal cdc_in       : std_logic_vector(7 downto 0) := x"00";
   signal cdc_array    : std_logic_vector(7 downto 0);
   signal cdc_single   : std_logic;
   signal cdc_arst     : std_logic;
   signal cdc_arst_n   : std_logic;

begin

   s_clk <= not s_clk after G_S_HALF_PS * 1 ps when running = '1';
   m_clk <= not m_clk after G_M_HALF_PS * 1 ps when running = '1';

   ------------------------------------------------------------------------------
   -- FIFO: random gaps on both sides, resets at random times
   ------------------------------------------------------------------------------

   s_keep <= not s_data(3 downto 0);
   s_last <= s_data(4);
   s_user <= s_data(7 downto 5);

   fifo_inst : xpm_fifo_axis
      generic map (
         CDC_SYNC_STAGES     => C_STAGES,
         CLOCKING_MODE       => clocking_mode,
         FIFO_DEPTH          => C_DEPTH,
         RD_DATA_COUNT_WIDTH => 5,
         TDATA_WIDTH         => 32,
         TUSER_WIDTH         => 3,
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
         m_axis_tkeep       => m_keep,
         m_axis_tlast       => m_last,
         m_axis_tready      => m_ready,
         m_axis_tstrb       => open,
         m_axis_tuser       => m_user,
         m_axis_tvalid      => m_valid,
         prog_empty_axis    => open,
         prog_full_axis     => open,
         rd_data_count_axis => m_fill,
         s_aclk             => s_clk,
         s_aresetn          => s_rst_n,
         s_axis_tdata       => s_data,
         s_axis_tdest       => (others => '0'),
         s_axis_tid         => (others => '0'),
         s_axis_tkeep       => s_keep,
         s_axis_tlast       => s_last,
         s_axis_tready      => s_ready,
         s_axis_tstrb       => (others => '0'),
         s_axis_tuser       => s_user,
         s_axis_tvalid      => s_valid,
         sbiterr_axis       => open,
         wr_data_count_axis => s_fill
      ); -- fifo_inst

   write_proc : process (s_clk)
      variable seed1 : positive := 11;
      variable seed2 : positive := 13;
      variable rnd   : real;
      variable count : natural := 0;
      variable since : natural := 0;               -- clocks since the last clock with a reset
      variable index : natural;
   begin
      if rising_edge(s_clk) then
         since := since + 1;
         if s_valid = '1' and s_ready = '1' and since > C_WINDOW then
            index := to_integer(unsigned(s_data(31 downto 16)));
            if first_safe(index) < 0 then
               first_safe(index) <= to_integer(unsigned(s_data(15 downto 0)));
            end if;
         end if;
         if s_rst_n = '0' then
            since := 0;
         end if;

         uniform(seed1, seed2, rnd);
         if s_rst_n = '0' then
            s_valid <= '0';
            count   := 0;
         elsif s_valid = '0' or s_ready = '1' then
            s_valid <= '0';
            if rnd < 0.7 and not pause then
               s_valid <= '1';
               s_data  <= std_logic_vector(to_unsigned(resets, 16)) & std_logic_vector(to_unsigned(count, 16));
               count   := count + 1;
            end if;
         end if;
      end if;
   end process write_proc;

   read_proc : process (s_clk, m_clk)
      variable seed1    : positive := 17;
      variable seed2    : positive := 19;
      variable rnd      : real;
      variable reset_no : natural;
      variable word_no  : natural;
      variable expected : natural;
   begin
      if (G_COMMON and rising_edge(s_clk)) or (not G_COMMON and rising_edge(m_clk)) then
         uniform(seed1, seed2, rnd);
         m_ready <= '1' when rnd < 0.7 and not stall else '0';
         if m_valid = '1' and m_ready = '1' then
            assert not is_x(m_data)
               report "FIFO: undefined data" severity failure;
            reset_no := to_integer(unsigned(m_data(31 downto 16)));
            word_no  := to_integer(unsigned(m_data(15 downto 0)));
            assert reset_no >= rd_resets
               report "FIFO: old word after a reset" severity failure;
            expected := rd_words when reset_no = rd_resets else 0;
            if word_no /= expected then
               assert word_no > expected and word_no = first_safe(reset_no)
                  report "FIFO: reset " & integer'image(reset_no) & ": word " & integer'image(word_no) & " instead of " &
                         integer'image(expected) & ", first safe word " & integer'image(first_safe(reset_no))
                  severity failure;
               gaps <= gaps + 1;
            end if;
            rd_resets <= reset_no;
            rd_words  <= word_no + 1;
            assert m_keep = not m_data(3 downto 0) and m_last = m_data(4) and m_user = m_data(7 downto 5)
               report "FIFO: wrong side band" severity failure;
         end if;
      end if;
   end process read_proc;

   ------------------------------------------------------------------------------
   -- Synchronizers
   ------------------------------------------------------------------------------

   array_inst : xpm_cdc_array_single
      generic map (WIDTH => 8)
      port map (src_clk => m_clk, src_in => cdc_in, dest_clk => s_clk, dest_out => cdc_array);

   single_inst : xpm_cdc_single
      generic map (DEST_SYNC_FF => 2)
      port map (src_clk => m_clk, src_in => cdc_in(0), dest_clk => s_clk, dest_out => cdc_single);

   arst_inst : xpm_cdc_async_rst
      generic map (RST_ACTIVE_HIGH => 1)
      port map (src_arst => cdc_in(0), dest_clk => s_clk, dest_arst => cdc_arst);

   arst_n_inst : xpm_cdc_async_rst
      generic map (RST_ACTIVE_HIGH => 0)
      port map (src_arst => not cdc_in(0), dest_clk => s_clk, dest_arst => cdc_arst_n);

   ------------------------------------------------------------------------------

   test_proc : process
      variable seed1 : positive := 23;
      variable seed2 : positive := 29;

      impure function random(max : positive) return positive is
         variable rnd : real;
      begin
         uniform(seed1, seed2, rnd);
         return 1 + integer(floor(rnd * real(max)));
      end function random;

      procedure clocks(count : natural) is
      begin
         for i in 1 to count loop
            wait until rising_edge(s_clk);
         end loop;
      end procedure clocks;
   begin
      -- synchronizers
      clocks(10);
      assert cdc_array = x"00" and cdc_single = '0' and cdc_arst = '0' and cdc_arst_n = '1'
         report "CDC: wrong idle state" severity failure;
      cdc_in <= x"A5";
      wait for 1 ps;
      assert cdc_arst = '1' and cdc_arst_n = '0'
         report "CDC: a reset has to assert at once" severity failure;
      clocks(2);
      wait for 1 ps;
      assert cdc_single = '1' and cdc_array = x"00"
         report "CDC: wrong delay of xpm_cdc_single" severity failure;
      clocks(2);
      wait for 1 ps;
      assert cdc_array = x"A5"
         report "CDC: wrong delay of xpm_cdc_array_single" severity failure;
      cdc_in <= x"00";
      clocks(3);
      wait for 1 ps;
      assert cdc_arst = '1' and cdc_arst_n = '0'
         report "CDC: a reset ends too early" severity failure;
      clocks(1);
      wait for 1 ps;
      assert cdc_arst = '0' and cdc_arst_n = '1'
         report "CDC: a reset has to end after four clocks" severity failure;

      -- FIFO: a reset has no effect before it has passed the synchronizer
      s_rst_n <= '1';
      clocks(100);
      pause   <= true;
      clocks(200);
      assert s_ready = '1' and unsigned(s_fill) = 0 and m_valid = '0'
         report "FIFO: not empty" severity failure;
      s_rst_n <= '0';
      resets  <= resets + 1;
      clocks(1);
      s_rst_n <= '1';
      for i in 1 to C_WINDOW loop
         wait for 1 ps;
         assert s_ready = '1'
            report "FIFO: a reset must not have an effect at once" severity failure;
         clocks(1);
      end loop;
      wait for 1 ps;
      assert s_ready = '0'
         report "FIFO: a reset of one clock has no effect" severity failure;
      wait until s_ready = '1' for 1 us;
      assert s_ready = '1'
         report "FIFO: a reset does not end" severity failure;
      pause   <= false;

      for i in 1 to C_RESETS loop
         clocks(1);
         s_rst_n <= '0';
         resets  <= resets + 1;
         clocks(random(4));
         s_rst_n <= '1';
         -- sometimes into the last reset, which takes up to 60 clocks, and sometimes long after it
         clocks(random(200));
      end loop;
      wait until rd_resets = resets and rd_words > C_WORDS;
      assert gaps > 0
         report "FIFO: no reset has cost a word" severity failure;

      -- a reader that stops: the FIFO is full
      stall <= true;
      clocks(200);
      assert s_valid = '1' and s_ready = '0'
         report "FIFO: not full" severity failure;
      assert to_integer(unsigned(s_fill)) = capacity and to_integer(unsigned(m_fill)) = capacity
         report "FIFO: wrong fill level" severity failure;
      report "stubs_test: done, " & integer'image(resets) & " resets, " & integer'image(gaps) & " times words lost";
      running <= '0';
      wait;
   end process test_proc;

end architecture test;
