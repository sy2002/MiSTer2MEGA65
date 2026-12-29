----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Model of the HyperRAM chip for benches that use the real controller
--
-- It takes the place of the chip and of the I/O blocks hyperram_rx.vhd and
-- hyperram_tx.vhd, so it connects to the hb_* ports of hyperram_ctrl.vhd. It decodes
-- the HyperBus and not the Avalon port: what it stores is what the chip would store.
--
-- The model knows the order of the words on the bus and the write mask. It knows
-- nothing about analog timing, refresh or the registers of the chip.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.avm_test_pkg.all;

entity hyperram_device is
   generic (
      G_WORDS        : positive := 4096;     -- addresses beyond that wrap around
      G_LONG_LATENCY : natural  := 30;       -- percent of the accesses with the double latency
      G_SEED         : positive := 1
   );
   port (
      clk_i             : in    std_logic;
      hb_csn_i          : in    std_logic;
      hb_ck_ddr_i       : in    std_logic_vector(1 downto 0);
      hb_dq_ddr_in_o    : out   std_logic_vector(15 downto 0) := (others => '0');
      hb_dq_ddr_out_i   : in    std_logic_vector(15 downto 0);
      hb_dq_oe_i        : in    std_logic;
      hb_dq_ie_o        : out   std_logic := '0';
      hb_rwds_ddr_out_i : in    std_logic_vector(1 downto 0);
      hb_rwds_oe_i      : in    std_logic;
      hb_rwds_in_o      : out   std_logic := '0';
      hb_read_i         : in    std_logic
   );
end entity hyperram_device;

architecture simulation of hyperram_device is

begin

   -- The controller puts out a word and starts the clock of the bus in the same
   -- cycle, so the clock belongs to the word of the cycle before
   device_proc : process (clk_i)
      type mem_t is array (0 to G_WORDS - 1) of std_logic_vector(15 downto 0);
      variable mem     : mem_t;
      variable started : boolean  := false;
      variable seed1   : positive := G_SEED;
      variable seed2   : positive := G_SEED + 815;
      variable long    : boolean;
      variable ca      : std_logic_vector(47 downto 0) := (others => '0');
      variable ca_left : natural range 0 to 3 := 3;
      variable address : natural range 0 to G_WORDS - 1 := 0;
      variable dq      : std_logic_vector(15 downto 0) := (others => '0');
      variable mask    : std_logic_vector(1 downto 0)  := "00";
      variable dq_oe   : std_logic := '0';
      variable rwds_oe : std_logic := '0';
      variable pipe    : std_logic_vector(2 downto 0) := "000";
   begin
      if not started then
         for i in mem'range loop
            mem(i) := init_byte(2 * i + 1) & init_byte(2 * i);
         end loop;
         started := true;
      end if;

      if rising_edge(clk_i) then
         if hb_dq_ie_o = '1' then
            address := (address + 1) mod G_WORDS;
         end if;

         if hb_csn_i /= '0' then
            ca_left := 3;
            chance(seed1, seed2, G_LONG_LATENCY, long);
            hb_rwds_in_o <= '1' when long else '0';
         elsif hb_ck_ddr_i = "10" and dq_oe = '1' then
            if ca_left > 0 then
               ca      := ca(31 downto 0) & dq;
               ca_left := ca_left - 1;
               address := to_integer(unsigned(std_logic_vector'(ca(44 downto 16) & ca(2 downto 0))) mod G_WORDS);
            elsif rwds_oe = '1' and ca(47) = '0' and ca(46) = '0' then
               for i in 0 to 1 loop
                  if mask(i) = '0' then
                     mem(address)(8 * i + 7 downto 8 * i) := dq(8 * i + 7 downto 8 * i);
                  end if;
               end loop;
               address := (address + 1) mod G_WORDS;
            end if;
         end if;

         dq      := hb_dq_ddr_out_i;
         mask    := hb_rwds_ddr_out_i;
         dq_oe   := hb_dq_oe_i;
         rwds_oe := hb_rwds_oe_i;

         -- The first word arrives some clocks after the controller has started to read
         pipe           := pipe(1 downto 0) & (hb_read_i and not hb_csn_i);
         hb_dq_ie_o     <= pipe(2) and hb_read_i and not hb_csn_i;
         hb_dq_ddr_in_o <= mem(address);
      end if;
   end process device_proc;

end architecture simulation;
