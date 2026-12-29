----------------------------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Model of the SDRAM chip of the MEGA65 R4, R5 and R6 (IS42S16320F-6BL: 4 banks, 8192 rows,
-- 1024 columns, 16 bits) for simulation
--
-- The model decodes the pins, so it sees what the real chip sees. It returns the data as late as
-- the slowest chip and takes it away as early as the fastest one: in between the lines are 'X'.
-- It checks the order of the commands and the time between them, the setup and hold times, and
-- whether all rows get their refresh. Each violation is a line "VIOLATION ..." in the output, and
-- violations_o counts them.
--
-- The times are those of the data sheet for the speed grade -6 (ISSI IS42S16320F, Rev. B1 of
-- 07/17/2017, pages 17 and 20). The model does not check the longest time that a row may stay open
-- (t_RAS, 100 us). Only a reset in the middle of a burst exceeds it.
--
-- The chip has 64 MB, and a simulation cannot hold them. The model stores G_SLOTS rows per bank and
-- finds a row by the lower bits of its number. Two rows for the same slot stop the simulation. A
-- cell that was not written yet returns a pattern that depends on its complete address.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package sdram_model_pkg is

   -- What a cell contains before the first write. The address is bank & row & column.
   function untouched(address : unsigned(24 downto 0)) return std_logic_vector;

end package sdram_model_pkg;

package body sdram_model_pkg is

   function untouched(address : unsigned(24 downto 0)) return std_logic_vector is
   begin
      return std_logic_vector(address(15 downto 0) xor resize(address(24 downto 16) & "0000000", 16) xor x"5A5A");
   end function untouched;

end package body sdram_model_pkg;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library work;
use work.sdram_model_pkg.all;

entity sdram_model is
   generic (
      G_SLOTS      : positive := 8;                   -- rows per bank that the model can store
      G_T_DPL      : time := 12 ns                    -- last write data to PRECHARGE
   );
   port (
      clk_i        : in    std_logic;
      cke_i        : in    std_logic;
      cs_n_i       : in    std_logic;
      ras_n_i      : in    std_logic;
      cas_n_i      : in    std_logic;
      we_n_i       : in    std_logic;
      ba_i         : in    std_logic_vector(1 downto 0);
      a_i          : in    std_logic_vector(12 downto 0);
      dqm_i        : in    std_logic_vector(1 downto 0);
      dq_io        : inout std_logic_vector(15 downto 0);

      -- For the bench
      violations_o : out   natural := 0;
      refreshes_o  : out   natural := 0;
      writes_o     : out   natural := 0;              -- words written, at least one byte of them
      reads_o      : out   natural := 0               -- words that reached the pins
   );
end entity sdram_model;

architecture simulation of sdram_model is

   constant C_T_POWER_UP : time := 100 us;            -- no command before
   constant C_T_RCD      : time := 18 ns;             -- ACTIVE to READ or WRITE
   constant C_T_RP       : time := 18 ns;             -- PRECHARGE to ACTIVE or REFRESH
   constant C_T_RAS      : time := 42 ns;             -- ACTIVE to PRECHARGE
   constant C_T_RC       : time := 60 ns;             -- ACTIVE to ACTIVE, REFRESH to anything
   constant C_T_RRD      : time := 12 ns;             -- ACTIVE to ACTIVE of another bank
   constant C_T_MRD      : time := 12 ns;             -- MODE SET to anything
   constant C_T_SETUP    : time := 1.5 ns;
   constant C_T_HOLD     : time := 0.8 ns;
   constant C_T_ACCESS   : time := 5.4 ns;            -- the data is there
   constant C_T_KEEP     : time := 2.5 ns;            -- the data of the clock before is still there

   type vector_t  is array (natural range <>) of std_logic_vector(15 downto 0);
   type natural_t is array (natural range <>) of natural;
   type time_t    is array (0 to 3) of time;
   type bool_t    is array (0 to 3) of boolean;

   -- A word on its way to the pins, and which of its bytes
   type out_word_t is record
      valid : boolean;
      data  : std_logic_vector(15 downto 0);
   end record out_word_t;
   constant C_OUT_NONE : out_word_t := (valid => false, data => (others => '0'));
   type pipe_t is array (natural range <>) of out_word_t;

   signal clk_hold : std_logic := '0';
   signal pins_out : std_logic_vector(15 downto 0) := (others => 'Z');
   signal pins     : std_logic_vector(21 downto 0);

   signal pin_violations     : natural := 0;
   signal command_violations : natural := 0;

begin

   dq_io        <= pins_out;
   violations_o <= pin_violations + command_violations;

   -------------------------------------------------------------------------------------------------
   -- Setup and hold time of the inputs. The data lines count only while somebody else drives them.
   -------------------------------------------------------------------------------------------------

   pins     <= cke_i & cs_n_i & ras_n_i & cas_n_i & we_n_i & ba_i & a_i & dqm_i;
   clk_hold <= transport clk_i after C_T_HOLD;

   pins_proc : process (clk_i, clk_hold)
      procedure check(ok : boolean; what : string) is
      begin
         if not ok then
            pin_violations <= pin_violations + 1;
            if pin_violations < 10 then
               report "VIOLATION " & what severity note;
            end if;
         end if;
      end procedure check;
   begin
      if rising_edge(clk_i) then
         check(pins'last_event >= C_T_SETUP, "setup time of the control lines");
         check(not is_x(pins), "a control line has no level");
         if we_n_i = '0' and cas_n_i = '0' and ras_n_i = '1' and cs_n_i = '0' then
            check(dq_io'last_event >= C_T_SETUP, "setup time of the data lines");
         end if;
      end if;
      if rising_edge(clk_hold) then
         check(pins'last_event >= C_T_HOLD, "hold time of the control lines");
      end if;
   end process pins_proc;

   -------------------------------------------------------------------------------------------------
   -- Commands and data
   -------------------------------------------------------------------------------------------------

   chip_proc : process (clk_i)
      variable mem          : vector_t(0 to 4*G_SLOTS*1024-1);
      variable slot_row     : natural_t(0 to 4*G_SLOTS-1) := (others => natural'high);

      variable is_active    : bool_t := (others => false);
      variable active_row   : natural_t(0 to 3) := (others => 0);
      variable t_active     : time_t := (others => -1 ms);
      variable t_precharge  : time_t := (others => -1 ms);
      variable t_write      : time_t := (others => -1 ms);
      variable t_refresh    : time := -1 ms;
      variable t_mode       : time := -1 ms;
      variable precharged   : boolean := false;       -- all banks once since the power-up
      variable refreshes    : natural := 0;
      variable mode_set     : boolean := false;

      variable reading      : boolean := false;       -- a burst is running
      variable writing      : boolean := false;
      variable burst_bank   : natural range 0 to 3 := 0;
      variable burst_column : natural := 0;           -- over 1023: the burst ran out of its page

      constant C_CAS        : natural := 3;
      variable pipe         : pipe_t(0 to C_CAS-1) := (others => C_OUT_NONE);
      variable last_dqm     : std_logic_vector(1 downto 0) := "11";
      variable last_out     : std_logic_vector(15 downto 0) := (others => 'Z');
      variable next_out     : std_logic_vector(15 downto 0);
      variable index        : natural;
      variable shown        : natural := 0;

      procedure violation(what : string) is
      begin
         command_violations <= command_violations + 1;
         if shown < 10 then
            report "VIOLATION " & what severity note;
            shown := shown + 1;
         end if;
      end procedure violation;

      procedure check(ok : boolean; what : string) is
      begin
         if not ok then
            violation(what);
         end if;
      end procedure check;

      impure function bank_index return natural is
      begin
         return to_integer(unsigned(ba_i));
      end function bank_index;

      -- The place in mem of a word in an open row
      procedure find(bank : natural; column : natural; found : out natural) is
         constant C_ROW  : natural := active_row(bank);
         constant C_SLOT : natural := bank*G_SLOTS + C_ROW mod G_SLOTS;
      begin
         if slot_row(C_SLOT) = natural'high then
            slot_row(C_SLOT) := C_ROW;
            for i in 0 to 1023 loop
               mem(C_SLOT*1024 + i) := untouched(to_unsigned(bank, 2) & to_unsigned(C_ROW, 13) & to_unsigned(i, 10));
            end loop;
         end if;
         assert slot_row(C_SLOT) = C_ROW
            report "The model has no room for row " & integer'image(C_ROW) & ", see G_SLOTS" severity failure;
         found := C_SLOT*1024 + column mod 1024;
      end procedure find;

      -- Every command except NOP needs a chip that is ready
      procedure check_ready(what : string) is
      begin
         check(now >= C_T_POWER_UP, what & " during the power-up time");
         check(now - t_refresh >= C_T_RC, what & " too soon after REFRESH");
         check(now - t_mode >= C_T_MRD, what & " too soon after MODE SET");
      end procedure check_ready;

      procedure check_idle(what : string) is
      begin
         for i in 0 to 3 loop
            check(not is_active(i), what & " while a bank is open");
            check(now - t_precharge(i) >= C_T_RP, what & " too soon after PRECHARGE");
         end loop;
      end procedure check_idle;

      procedure precharge(bank : natural) is
      begin
         if is_active(bank) then
            check(now - t_active(bank) >= C_T_RAS, "PRECHARGE too soon after ACTIVE");
            check(now - t_write(bank) >= G_T_DPL, "PRECHARGE too soon after the last write data");
            t_precharge(bank) := now;
         end if;
         is_active(bank) := false;
         if burst_bank = bank then
            reading := false;
            writing := false;
         end if;
      end procedure precharge;

      variable command : std_logic_vector(2 downto 0);
   begin
      if rising_edge(clk_i) then
         check(cke_i = '1', "the clock is not enabled");
         command := ras_n_i & cas_n_i & we_n_i;

         if cs_n_i = '0' and command /= "111" then
            check_ready("a command");
            case command is

               when "110" =>                          -- BURST STOP
                  reading := false;
                  writing := false;

               when "101" | "100" =>                  -- READ, WRITE
                  check(mode_set, "READ or WRITE before MODE SET");
                  check(is_active(bank_index), "READ or WRITE without an open row");
                  check(now - t_active(bank_index) >= C_T_RCD, "READ or WRITE too soon after ACTIVE");
                  check(a_i(12 downto 10) = "000", "A10 to A12 have to be 0 with READ and WRITE");
                  reading      := we_n_i = '1';
                  writing      := we_n_i = '0';
                  burst_bank   := bank_index;
                  burst_column := to_integer(unsigned(a_i(9 downto 0)));

               when "011" =>                          -- ACTIVE
                  check(mode_set, "ACTIVE before MODE SET");
                  check(not is_active(bank_index), "ACTIVE for a bank that is open");
                  check(now - t_precharge(bank_index) >= C_T_RP, "ACTIVE too soon after PRECHARGE");
                  check(now - t_active(bank_index) >= C_T_RC, "ACTIVE too soon after ACTIVE");
                  for i in 0 to 3 loop
                     check(now - t_active(i) >= C_T_RRD, "ACTIVE too soon after ACTIVE of another bank");
                  end loop;
                  is_active(bank_index)  := true;
                  active_row(bank_index) := to_integer(unsigned(a_i));
                  t_active(bank_index)   := now;

               when "010" =>                          -- PRECHARGE
                  if a_i(10) = '1' then
                     for i in 0 to 3 loop
                        precharge(i);
                     end loop;
                     precharged := true;
                  else
                     precharge(bank_index);
                  end if;

               when "001" =>                          -- AUTO REFRESH
                  check(precharged, "REFRESH before the first PRECHARGE");
                  check_idle("REFRESH");
                  t_refresh := now;
                  refreshes := refreshes + 1;
                  refreshes_o <= refreshes;

               when "000" =>                          -- MODE SET
                  check(refreshes >= 2, "MODE SET before two REFRESH");
                  check_idle("MODE SET");
                  check(ba_i = "00" and a_i = "0000000110111",
                     "the model knows only CAS latency 3 and bursts of a full page");
                  t_mode   := now;
                  mode_set := true;

               when others =>
                  violation("unknown command");

            end case;
         end if;

         -- Data to the chip: the byte mask works at once
         if writing and dqm_i /= "11" then
            check(burst_column < 1024, "a write burst crosses the end of its page");
            check(not is_x(dq_io), "write data without a level");
            find(burst_bank, burst_column, index);
            if dqm_i(1) = '0' then
               mem(index)(15 downto 8) := dq_io(15 downto 8);
            end if;
            if dqm_i(0) = '0' then
               mem(index)(7 downto 0)  := dq_io(7 downto 0);
            end if;
            t_write(burst_bank) := now;
            writes_o <= writes_o + 1;
         end if;

         -- Data from the chip: the word of a READ is stable at the third clock after it, so it leaves
         -- the chip after the second one. The byte mask needs two clocks to get there.
         pipe(1 to C_CAS-1) := pipe(0 to C_CAS-2);
         pipe(0)            := C_OUT_NONE;
         if reading then
            find(burst_bank, burst_column, index);
            pipe(0) := (valid => true, data => mem(index));
         end if;
         if reading or writing then
            burst_column := burst_column + 1;
         end if;

         next_out := (others => 'Z');
         if pipe(C_CAS-1).valid then
            if last_dqm(1) = '0' then
               next_out(15 downto 8) := pipe(C_CAS-1).data(15 downto 8);
            end if;
            if last_dqm(0) = '0' then
               next_out(7 downto 0)  := pipe(C_CAS-1).data(7 downto 0);
            end if;
            if last_dqm /= "11" then
               reads_o <= reads_o + 1;
            end if;
         end if;
         last_dqm := dqm_i;

         for byte in 0 to 1 loop
            if next_out(8*byte) /= 'Z' or last_out(8*byte) /= 'Z' then
               pins_out(8*byte+7 downto 8*byte) <= transport (8*byte+7 downto 8*byte => 'X') after C_T_KEEP,
                                                             next_out(8*byte+7 downto 8*byte) after C_T_ACCESS;
            end if;
         end loop;
         last_out := next_out;
      end if;
   end process chip_proc;

end architecture simulation;
