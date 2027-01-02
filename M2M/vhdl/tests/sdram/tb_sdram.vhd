----------------------------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: the SDRAM controller (sdram.vhd) with a model of the chip
--
-- One master writes and reads bursts at random places in all banks, with random lengths and byte
-- masks, and compares each word with a memory of its own. sdram_model.vhd checks the commands and
-- their times. Then the bench presses reset G_RESETS times, each time one clock later in a burst,
-- and checks that the memory works again and that nothing else changed.
--
-- The way from the FPGA to the chip and back takes G_OUT_DELAY and G_IN_DELAY: output register,
-- pin, board, pin. sdram.vhd counts on such a delay, see README.md.
--
-- The last line of the output holds all counters. run.py judges them.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

library work;
use work.sdram_model_pkg.all;

entity tb_sdram is
   generic (
      G_BURSTS     : natural := 4000;
      G_RESETS     : natural := 0;
      G_SEED       : positive := 1;
      G_OUT_PS     : natural := 4000;                 -- FPGA to chip in ps, clock and all other lines
      G_IN_PS      : natural := 2000;                 -- chip to FPGA in ps
      G_DPL_NS     : natural := 12                    -- see sdram_model.vhd
   );
end entity tb_sdram;

architecture simulation of tb_sdram is

   constant C_PERIOD    : time     := 10 ns;
   constant C_SLOTS     : positive := 8;
   constant C_OUT_DELAY : time     := G_OUT_PS * 1 ps;
   constant C_IN_DELAY  : time     := G_IN_PS * 1 ps;

   signal running       : boolean   := true;
   signal clk           : std_logic := '0';
   signal rst           : std_logic := '1';

   signal waitrequest   : std_logic;
   signal write         : std_logic := '0';
   signal read          : std_logic := '0';
   signal address       : std_logic_vector(31 downto 0) := (others => '0');
   signal writedata     : std_logic_vector(15 downto 0) := (others => '0');
   signal byteenable    : std_logic_vector(1 downto 0)  := (others => '0');
   signal burstcount    : std_logic_vector(7 downto 0)  := (others => '0');
   signal readdata      : std_logic_vector(15 downto 0);
   signal readdatavalid : std_logic;

   -- At the FPGA, and the same lines at the chip
   signal f_clk, f_cke, f_cs_n, f_ras_n, f_cas_n, f_we_n, f_dqmh, f_dqml : std_logic;
   signal f_a           : std_logic_vector(12 downto 0);
   signal f_ba          : std_logic_vector(1 downto 0);
   signal f_dq_out      : std_logic_vector(15 downto 0);
   signal f_dq_oe_n     : std_logic_vector(15 downto 0);
   signal f_dq          : std_logic_vector(15 downto 0);
   signal f_dq_in       : std_logic_vector(15 downto 0);
   signal c_clk, c_cke, c_cs_n, c_ras_n, c_cas_n, c_we_n : std_logic := '0';
   signal c_a           : std_logic_vector(12 downto 0);
   signal c_ba          : std_logic_vector(1 downto 0);
   signal c_dqm         : std_logic_vector(1 downto 0);
   signal c_dq          : std_logic_vector(15 downto 0);

   signal violations, refreshes, writes, reads : natural;

begin

   clk <= not clk after C_PERIOD/2 when running;

   sdram_inst : entity work.sdram
      generic map (
         G_CLOCK_SPEED_MHZ => 100
      )
      port map (
         clk_i               => clk,
         rst_i               => rst,
         avm_waitrequest_o   => waitrequest,
         avm_write_i         => write,
         avm_read_i          => read,
         avm_address_i       => address,
         avm_writedata_i     => writedata,
         avm_byteenable_i    => byteenable,
         avm_burstcount_i    => burstcount,
         avm_readdata_o      => readdata,
         avm_readdatavalid_o => readdatavalid,
         sdram_a_o           => f_a,
         sdram_ba_o          => f_ba,
         sdram_cas_n_o       => f_cas_n,
         sdram_cke_o         => f_cke,
         sdram_clk_o         => f_clk,
         sdram_cs_n_o        => f_cs_n,
         sdram_dq_in_i       => f_dq_in,
         sdram_dqmh_o        => f_dqmh,
         sdram_dqml_o        => f_dqml,
         sdram_dq_oe_n_o     => f_dq_oe_n,
         sdram_dq_out_o      => f_dq_out,
         sdram_ras_n_o       => f_ras_n,
         sdram_we_n_o        => f_we_n
      ); -- sdram_inst

   c_clk   <= transport f_clk   after C_OUT_DELAY;
   c_cke   <= transport f_cke   after C_OUT_DELAY;
   c_cs_n  <= transport f_cs_n  after C_OUT_DELAY;
   c_ras_n <= transport f_ras_n after C_OUT_DELAY;
   c_cas_n <= transport f_cas_n after C_OUT_DELAY;
   c_we_n  <= transport f_we_n  after C_OUT_DELAY;
   c_a     <= transport f_a     after C_OUT_DELAY;
   c_ba    <= transport f_ba    after C_OUT_DELAY;
   c_dqm   <= transport f_dqmh & f_dqml after C_OUT_DELAY;

   dq_gen : for i in 0 to 15 generate
      f_dq(i) <= f_dq_out(i) when f_dq_oe_n(i) = '0' else 'Z';
   end generate dq_gen;
   c_dq    <= transport f_dq    after C_OUT_DELAY;
   f_dq_in <= transport c_dq    after C_IN_DELAY;

   sdram_model_inst : entity work.sdram_model
      generic map (
         G_SLOTS      => C_SLOTS,
         G_T_DPL      => G_DPL_NS * 1 ns
      )
      port map (
         clk_i        => c_clk,
         cke_i        => c_cke,
         cs_n_i       => c_cs_n,
         ras_n_i      => c_ras_n,
         cas_n_i      => c_cas_n,
         we_n_i       => c_we_n,
         ba_i         => c_ba,
         a_i          => c_a,
         dqm_i        => c_dqm,
         dq_io        => c_dq,
         violations_o => violations,
         refreshes_o  => refreshes,
         writes_o     => writes,
         reads_o      => reads
      ); -- sdram_model_inst

   main_proc : process
      type vector_t is array (natural range <>) of std_logic_vector(15 downto 0);
      type rows_t   is array (0 to 4*C_SLOTS-1) of natural;

      variable rows      : rows_t;                          -- the rows in use, one for each slot
      variable mem       : vector_t(0 to 4*C_SLOTS*1024-1); -- what the memory has to contain
      variable burst     : vector_t(0 to 255);              -- the write burst that a reset cuts

      variable seed1     : positive := G_SEED;
      variable seed2     : positive := 4711;

      -- The read words that are on their way: a range of mem
      variable due_first, due_left : natural := 0;
      variable maybe     : boolean := false;                -- the words may also be those of "burst"
      variable maybe_pos : natural := 0;

      variable abort_in  : integer := -1;                   -- clocks until the reset, -1 is never
      variable aborted   : boolean := false;

      variable errors, lost, extra : natural := 0;
      variable clocks    : natural := 0;

      impure function random(below : positive) return natural is
         variable r : real;
      begin
         uniform(seed1, seed2, r);
         return natural(floor(r * real(below)));
      end function random;

      impure function flat(index : natural) return unsigned is
      begin
         return to_unsigned(index / (C_SLOTS*1024), 2) & to_unsigned(rows(index / 1024), 13)
            & to_unsigned(index mod 1024, 10);
      end function flat;

      procedure tell(what : string) is
      begin
         if errors + lost + extra < 10 then
            report what;
         end if;
      end procedure tell;

      -- One clock. Checks a read word when there is one.
      procedure tick is
      begin
         wait until rising_edge(clk);
         clocks := clocks + 1;
         if abort_in > 0 then
            abort_in := abort_in - 1;
            aborted  := abort_in = 0;
         end if;
         if readdatavalid = '1' and rst = '0' then
            if due_left = 0 then
               tell("a read word that nobody asked for");
               extra := extra + 1;
            else
               if maybe and readdata = burst(maybe_pos) then
                  mem(due_first) := readdata;
               elsif readdata /= mem(due_first) then
                  tell("wrong data");
                  errors := errors + 1;
               end if;
               maybe_pos := maybe_pos + 1;
               due_first := due_first + 1;
               due_left  := due_left - 1;
            end if;
         end if;
      end procedure tick;

      -- Wait for the words of the last read
      procedure drain is
      begin
         for i in 1 to 400 loop
            exit when due_left = 0 or aborted;
            tick;
         end loop;
         if due_left > 0 and not aborted then
            tell("read words are missing");
            lost     := lost + 1;
            due_left := 0;
         end if;
      end procedure drain;

      procedure request(index : natural; length : positive) is
      begin
         address    <= "0000000" & std_logic_vector(flat(index));
         burstcount <= std_logic_vector(to_unsigned(length, 8));
      end procedure request;

      -- Wait until the controller takes the word on the bus
      procedure accept is
      begin
         for i in 1 to 12000 loop
            tick;
            if waitrequest = '0' or aborted then
               return;
            end if;
         end loop;
         report "The controller does not answer" severity failure;
      end procedure accept;

      procedure write_burst(index : natural; length : positive; masks : boolean) is
         variable data : std_logic_vector(15 downto 0);
         variable be   : std_logic_vector(1 downto 0);
      begin
         request(index, length);
         write <= '1';
         for i in 0 to length-1 loop
            data := std_logic_vector(to_unsigned(random(65536), 16));
            be   := "11";
            if masks then
               be := std_logic_vector(to_unsigned(random(4), 2));
            end if;
            writedata  <= data;
            byteenable <= be;
            accept;
            exit when aborted;
            for b in 0 to 1 loop
               if be(b) = '1' then
                  mem(index+i)(8*b+7 downto 8*b) := data(8*b+7 downto 8*b);
               end if;
            end loop;
         end loop;
         write <= '0';
      end procedure write_burst;

      procedure read_burst(index : natural; length : positive) is
      begin
         request(index, length);
         byteenable <= "11";
         read <= '1';
         accept;
         read <= '0';
         if not aborted then
            if due_left > 0 then
               tell("a new command before the end of a read");
               lost := lost + 1;
            end if;
            due_first := index;
            due_left  := length;
            maybe_pos := 0;
         end if;
      end procedure read_burst;

      -- A random place for a burst that stays in its page
      impure function place(length : positive; aligned : boolean) return natural is
         variable column : natural;
      begin
         if aligned then
            column := 64 * random(16);
         else
            column := random(1024 - length + 1);
         end if;
         return 1024 * random(4*C_SLOTS) + column;
      end function place;

      procedure compare_all is
      begin
         for i in 0 to 4*C_SLOTS*16-1 loop
            read_burst(64*i, 64);
            drain;
         end loop;
      end procedure compare_all;

      procedure random_bursts(count : natural) is
         variable length : positive;
         variable index  : natural;
         variable like_scaler : boolean;
      begin
         for i in 1 to count loop
            like_scaler := random(2) = 0;
            length      := 64;
            if not like_scaler then
               length := 1 + random(252);            -- a read may have up to 252 words
            end if;
            index := place(length, like_scaler);
            if random(2) = 0 then
               write_burst(index, length, not like_scaler);
            else
               read_burst(index, length);
            end if;
            if random(4) = 0 then
               for clocks in 1 to random(100) loop
                  tick;
               end loop;
            end if;
         end loop;
         drain;
      end procedure random_bursts;

      variable index        : natural;
      variable saved        : vector_t(0 to 255);
      variable start, write_clocks, read_clocks : natural;  -- 1000 bursts of 64 words
      variable start_refreshes, refresh_clocks  : natural;  -- between two refreshes, on average
   begin
      for i in rows'range loop
         rows(i) := C_SLOTS * random(8192/C_SLOTS) + i mod C_SLOTS;
      end loop;
      rows(0) := 0;
      rows(rows'high) := 8191;
      for i in mem'range loop
         mem(i) := untouched(flat(i));
      end loop;

      for i in 1 to 20 loop
         tick;
      end loop;
      rst <= '0';

      -- Every cell that is in use, before anybody wrote to it: the address arrives as it is
      compare_all;

      random_bursts(G_BURSTS);
      compare_all;

      -- The speed of the bursts of the scaler, and the refresh when the memory never rests
      start           := clocks;
      start_refreshes := refreshes;
      for i in 1 to 1000 loop
         write_burst(place(64, true), 64, false);
      end loop;
      write_clocks := clocks - start;
      for i in 1 to 1000 loop
         read_burst(place(64, true), 64);
      end loop;
      drain;
      read_clocks    := clocks - start - write_clocks;
      refresh_clocks := (clocks - start) / (refreshes - start_refreshes);

      -- The shortest commands, and the longest write
      for i in 1 to 4 loop
         write_burst(place(1, false), 1, false);
         read_burst(place(1, false), 1);
      end loop;
      write_burst(place(255, false), 255, false);
      drain;

      for offset in 1 to G_RESETS loop
         -- The controller takes the last words of a write before it has written them, and a reset drops
         -- them. So the burst before this one gets the time to end.
         for i in 1 to 12 loop
            tick;
         end loop;
         index    := place(64, true);
         abort_in := offset;
         for i in 0 to 63 loop
            saved(i) := mem(index+i);
         end loop;
         if offset mod 2 = 0 then
            write_burst(index, 64, false);
         else
            read_burst(index, 64);
         end if;
         while not aborted loop
            tick;
         end loop;
         -- After this burst nobody knows which of its words are old and which are new
         for i in 0 to 63 loop
            burst(i)     := mem(index+i);
            mem(index+i) := saved(i);
         end loop;
         write    <= '0';
         read     <= '0';
         rst      <= '1';
         due_left := 0;
         abort_in := -1;
         aborted  := false;
         -- The reset button gives at least 50 ms. The controller needs 256 clocks to forget a burst.
         for i in 1 to 256 loop
            tick;
         end loop;
         rst      <= '0';
         maybe    := true;
         read_burst(index, 64);
         drain;
         maybe    := false;
         random_bursts(6);
         if offset mod 16 = 0 then
            compare_all;
         end if;
      end loop;
      compare_all;

      report "COUNTERS violations=" & integer'image(violations) &
         " errors="       & integer'image(errors)       &
         " lost="         & integer'image(lost)         &
         " extra="        & integer'image(extra)        &
         " writes="       & integer'image(writes)       &
         " reads="        & integer'image(reads)        &
         " refresh_clocks=" & integer'image(refresh_clocks) &
         " write_clocks="   & integer'image(write_clocks/1000) &
         " read_clocks="    & integer'image(read_clocks/1000);
      running <= false;
      wait;
   end process main_proc;

end architecture simulation;
