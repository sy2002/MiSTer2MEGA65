----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: models of the Xilinx parts in CORE/vhdl/clk.vhd
--
-- MMCME2_ADV     CLKOUT0 has the frequency that the generics say, for an input clock of
--                CLKIN1_PERIOD. The other outputs stay low. LOCKED rises after 1.5 us for
--                each step of CLKFBOUT_MULT_F, 10 us in the demo core, and until then the
--                clock stands still. So two different clocks do not start at the same moment,
--                and a bench waits for the end of the reset and not for a time. The model
--                stops the simulation if a generic is outside of the limits of the FPGA on
--                the MEGA65 (xc7a200t, speed grade -2: Xilinx DS181 and UG472).
-- BUFG           a wire
-- BUFGMUX_CTRL   switches without a glitch: it leaves the old input at its falling edge
--                and takes the new one at its next falling edge. If one of them stands still,
--                the output stands still, too.
--
-- A bench that looks at seconds of machine time makes C_SLOWDOWN larger: then one clock
-- of the model stands for so many real ones.
--
-- A bench compiles this file into the library unisim, behind the stub of this library.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

entity MMCME2_ADV is
   generic (
      BANDWIDTH             : string  := "OPTIMIZED";
      CLKFBOUT_MULT_F       : real    := 5.000;
      CLKFBOUT_PHASE        : real    := 0.000;
      CLKFBOUT_USE_FINE_PS  : boolean := FALSE;
      CLKIN1_PERIOD         : real    := 0.000;
      CLKIN2_PERIOD         : real    := 0.000;
      CLKOUT0_DIVIDE_F      : real    := 1.000;
      CLKOUT0_DUTY_CYCLE    : real    := 0.500;
      CLKOUT0_PHASE         : real    := 0.000;
      CLKOUT0_USE_FINE_PS   : boolean := FALSE;
      CLKOUT1_DIVIDE        : integer := 1;
      CLKOUT1_DUTY_CYCLE    : real    := 0.500;
      CLKOUT1_PHASE         : real    := 0.000;
      CLKOUT1_USE_FINE_PS   : boolean := FALSE;
      CLKOUT2_DIVIDE        : integer := 1;
      CLKOUT2_DUTY_CYCLE    : real    := 0.500;
      CLKOUT2_PHASE         : real    := 0.000;
      CLKOUT2_USE_FINE_PS   : boolean := FALSE;
      CLKOUT3_DIVIDE        : integer := 1;
      CLKOUT3_DUTY_CYCLE    : real    := 0.500;
      CLKOUT3_PHASE         : real    := 0.000;
      CLKOUT3_USE_FINE_PS   : boolean := FALSE;
      CLKOUT4_DIVIDE        : integer := 1;
      CLKOUT4_DUTY_CYCLE    : real    := 0.500;
      CLKOUT4_PHASE         : real    := 0.000;
      CLKOUT4_USE_FINE_PS   : boolean := FALSE;
      CLKOUT5_DIVIDE        : integer := 1;
      CLKOUT5_DUTY_CYCLE    : real    := 0.500;
      CLKOUT5_PHASE         : real    := 0.000;
      CLKOUT5_USE_FINE_PS   : boolean := FALSE;
      CLKOUT6_DIVIDE        : integer := 1;
      CLKOUT6_DUTY_CYCLE    : real    := 0.500;
      CLKOUT6_PHASE         : real    := 0.000;
      CLKOUT6_USE_FINE_PS   : boolean := FALSE;
      CLKOUT4_CASCADE       : boolean := FALSE;
      COMPENSATION          : string  := "ZHOLD";
      DIVCLK_DIVIDE         : integer := 1;
      IS_CLKINSEL_INVERTED  : bit     := '0';
      IS_PSEN_INVERTED      : bit     := '0';
      IS_PSINCDEC_INVERTED  : bit     := '0';
      IS_PWRDWN_INVERTED    : bit     := '0';
      IS_RST_INVERTED       : bit     := '0';
      REF_JITTER1           : real    := 0.010;
      REF_JITTER2           : real    := 0.010;
      SS_EN                 : string  := "FALSE";
      SS_MODE               : string  := "CENTER_HIGH";
      SS_MOD_PERIOD         : integer := 10000;
      STARTUP_WAIT          : boolean := FALSE
   );
   port (
      CLKFBOUT              : out std_ulogic;
      CLKFBOUTB             : out std_ulogic;
      CLKFBSTOPPED          : out std_ulogic;
      CLKINSTOPPED          : out std_ulogic;
      CLKOUT0               : out std_ulogic;
      CLKOUT1               : out std_ulogic;
      CLKOUT2               : out std_ulogic;
      CLKOUT3               : out std_ulogic;
      CLKOUT4               : out std_ulogic;
      CLKOUT5               : out std_ulogic;
      CLKOUT6               : out std_ulogic;
      CLKOUT0B              : out std_ulogic;
      CLKOUT1B              : out std_ulogic;
      CLKOUT2B              : out std_ulogic;
      CLKOUT3B              : out std_ulogic;
      DRDY                  : out std_ulogic;
      LOCKED                : out std_ulogic;
      PSDONE                : out std_ulogic;
      DO                    : out std_logic_vector(15 downto 0);
      CLKFBIN               : in  std_ulogic;
      CLKIN1                : in  std_ulogic;
      CLKIN2                : in  std_ulogic;
      CLKINSEL              : in  std_ulogic;
      DCLK                  : in  std_ulogic;
      DEN                   : in  std_ulogic;
      DWE                   : in  std_ulogic;
      PSCLK                 : in  std_ulogic;
      PSEN                  : in  std_ulogic;
      PSINCDEC              : in  std_ulogic;
      PWRDWN                : in  std_ulogic;
      RST                   : in  std_ulogic;
      DADDR                 : in  std_logic_vector(6 downto 0);
      DI                    : in  std_logic_vector(15 downto 0)
   );
end entity MMCME2_ADV;

architecture model of MMCME2_ADV is
   constant C_SLOWDOWN : positive := 1;
   constant C_PFD_MHZ  : real     := 1000.0 / CLKIN1_PERIOD / real(DIVCLK_DIVIDE);
   constant C_VCO_MHZ  : real     := C_PFD_MHZ * CLKFBOUT_MULT_F;
   constant C_PERIOD   : time     := (1 sec / (C_VCO_MHZ / CLKOUT0_DIVIDE_F * 1.0e6)) * C_SLOWDOWN;

   pure function eighths(value : real) return boolean is
   begin
      return value * 8.0 = real(integer(value * 8.0));
   end function eighths;
begin

   assert C_PFD_MHZ >= 10.0 and C_PFD_MHZ <= 500.0
      report MMCME2_ADV'instance_name & ": the phase detector runs at " & to_string(C_PFD_MHZ, 3) & " MHz" severity failure;
   assert C_VCO_MHZ >= 600.0 and C_VCO_MHZ <= 1440.0
      report MMCME2_ADV'instance_name & ": the VCO runs at " & to_string(C_VCO_MHZ, 3) & " MHz" severity failure;
   assert CLKFBOUT_MULT_F >= 2.0 and CLKFBOUT_MULT_F <= 64.0 and eighths(CLKFBOUT_MULT_F)
      report MMCME2_ADV'instance_name & ": CLKFBOUT_MULT_F" severity failure;
   assert CLKOUT0_DIVIDE_F >= 1.0 and CLKOUT0_DIVIDE_F <= 128.0 and eighths(CLKOUT0_DIVIDE_F)
      report MMCME2_ADV'instance_name & ": CLKOUT0_DIVIDE_F" severity failure;

   p_clock : process
   begin
      CLKOUT0 <= '0';
      LOCKED  <= '0';
      wait for 1.5 us * CLKFBOUT_MULT_F * C_SLOWDOWN;
      LOCKED <= '1';
      loop
         CLKOUT0 <= '1';
         wait for C_PERIOD / 2;
         CLKOUT0 <= '0';
         wait for C_PERIOD - C_PERIOD / 2;
      end loop;
   end process p_clock;

   CLKFBOUT     <= '0';
   CLKFBOUTB    <= '0';
   CLKFBSTOPPED <= '0';
   CLKINSTOPPED <= '0';
   CLKOUT1      <= '0';
   CLKOUT2      <= '0';
   CLKOUT3      <= '0';
   CLKOUT4      <= '0';
   CLKOUT5      <= '0';
   CLKOUT6      <= '0';
   CLKOUT0B     <= '0';
   CLKOUT1B     <= '0';
   CLKOUT2B     <= '0';
   CLKOUT3B     <= '0';
   DRDY         <= '0';
   PSDONE       <= '0';
   DO           <= (others => '0');

end architecture model;

library ieee;
use ieee.std_logic_1164.all;

entity BUFG is
   port (
      O                     : out std_ulogic;
      I                     : in  std_ulogic
   );
end entity BUFG;

architecture model of BUFG is
begin
   O <= I;
end architecture model;

library ieee;
use ieee.std_logic_1164.all;

entity BUFGMUX_CTRL is
   port (
      O                     : out std_ulogic;
      I0                    : in  std_ulogic;
      I1                    : in  std_ulogic;
      S                     : in  std_ulogic
   );
end entity BUFGMUX_CTRL;

architecture model of BUFGMUX_CTRL is
   signal selected : std_ulogic := '0';
   signal enabled  : boolean    := true;
begin

   p_switch : process
   begin
      if S = selected or (S /= '0' and S /= '1') then
         wait on S;
      else
         if selected = '0' then
            wait until falling_edge(I0);
         else
            wait until falling_edge(I1);
         end if;
         enabled  <= false;
         selected <= not selected;
         wait for 0 fs;
         if selected = '0' then
            wait until falling_edge(I0);
         else
            wait until falling_edge(I1);
         end if;
         enabled <= true;
         wait for 0 fs;
      end if;
   end process p_switch;

   O <= '0' when not enabled else I0 when selected = '0' else I1;

end architecture model;
