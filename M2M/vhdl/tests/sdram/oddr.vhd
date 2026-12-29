----------------------------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Model of the Xilinx cell ODDR, the output register for both clock edges, for simulation: D1 comes
-- out at the rising edge and D2 at the falling one. It goes into the library unisim after the stub
-- in M2M/vhdl/tests/stubs, which has the component. Set and reset have no effect.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

entity ODDR is
   generic (
      DDR_CLK_EDGE : string := "OPPOSITE_EDGE";
      INIT         : bit    := '0';
      SRTYPE       : string := "SYNC"
   );
   port (
      Q            : out std_ulogic;
      C            : in  std_ulogic;
      CE           : in  std_ulogic;
      D1           : in  std_ulogic;
      D2           : in  std_ulogic;
      R            : in  std_ulogic := 'L';
      S            : in  std_ulogic := 'L'
   );
end entity ODDR;

architecture simulation of ODDR is

   signal q_reg  : std_ulogic := to_stdulogic(INIT);
   signal d2_reg : std_ulogic := to_stdulogic(INIT);

begin

   process (C)
   begin
      if rising_edge(C) and CE = '1' then
         q_reg  <= D1;
         d2_reg <= D2;
      elsif falling_edge(C) and CE = '1' then
         if DDR_CLK_EDGE = "SAME_EDGE" then
            q_reg <= d2_reg;
         else
            q_reg <= D2;
         end if;
      end if;
   end process;

   Q <= q_reg;

end architecture simulation;
