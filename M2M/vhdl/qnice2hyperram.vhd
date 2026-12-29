library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std_unsigned.all;

-- This module allows the QNICE CPU to access an Avalon Memory Mapped
-- device (normally the HyperRAM device of the MEGA65).
--
-- This module runs in the QNICE clock domain.
--
-- A read stops QNICE until the data is there. As long as QNICE stands still, there is no
-- menu and no keyboard. The reset button resets the HyperRAM and everything in its clock
-- domain, while QNICE keeps running (see hr_rst in clk_m2m.vhd). A read that is under way
-- loses its answer then. So a watchdog sends the read again when there is no answer after
-- G_TIMEOUT_CYCLES. While the HyperRAM is still in reset, the watchdog simply strikes again.
--
-- The watchdog cannot know whether the answer is lost or the command still waits in the
-- queue of avm_fifo. In the second case there will be more than one answer. An answer is
-- only taken while a read is waiting.

entity qnice2hyperram is
   generic (
      -- Watchdog: QNICE clock cycles without an answer before a read is sent again.
      -- 32768 cycles are 655 us at 50 MHz, much longer than any access to the HyperRAM.
      G_TIMEOUT_CYCLES      : natural := 32768
   );
   port (
      -- This is the QNICE clock
      clk_i                 : in  std_logic;
      rst_i                 : in  std_logic;

      -- Connect to QNICE CPU
      -- This is a slave interface
      s_qnice_wait_o        : out std_logic;
      s_qnice_address_i     : in  std_logic_vector(31 downto 0);
      s_qnice_cs_i          : in  std_logic;
      s_qnice_write_i       : in  std_logic;
      s_qnice_writedata_i   : in  std_logic_vector(15 downto 0);
      s_qnice_byteenable_i  : in  std_logic_vector( 1 downto 0);
      s_qnice_readdata_o    : out std_logic_vector(15 downto 0);

      -- Connect to HyperRAM (via avm_fifo)
      -- This is a master interface
      m_avm_write_o         : out std_logic;
      m_avm_read_o          : out std_logic;
      m_avm_address_o       : out std_logic_vector(31 downto 0);
      m_avm_writedata_o     : out std_logic_vector(15 downto 0);
      m_avm_byteenable_o    : out std_logic_vector( 1 downto 0);
      m_avm_burstcount_o    : out std_logic_vector( 7 downto 0);
      m_avm_readdata_i      : in  std_logic_vector(15 downto 0);
      m_avm_readdatavalid_i : in  std_logic;
      m_avm_waitrequest_i   : in  std_logic
   );
end entity qnice2hyperram;

architecture synthesis of qnice2hyperram is

   signal reading               : std_logic;
   signal m_avm_readdatavalid_d : std_logic;
   signal watchdog              : natural range 0 to G_TIMEOUT_CYCLES;

begin

   s_qnice_wait_o <= ((m_avm_write_o or m_avm_read_o) and m_avm_waitrequest_i) or reading;

   convert_proc : process (clk_i)
   begin
      if falling_edge(clk_i) then
         m_avm_readdatavalid_d <= m_avm_readdatavalid_i;

         if m_avm_waitrequest_i = '0' then
            m_avm_write_o <= '0';
            m_avm_read_o  <= '0';
         end if;

         if s_qnice_cs_i = '1' and s_qnice_wait_o = '0' and m_avm_readdatavalid_d = '0' then
            m_avm_write_o      <= s_qnice_write_i;
            m_avm_read_o       <= not s_qnice_write_i;
            m_avm_address_o    <= s_qnice_address_i;
            m_avm_writedata_o  <= s_qnice_writedata_i;
            m_avm_byteenable_o <= s_qnice_byteenable_i;
            m_avm_burstcount_o <= X"01";

            reading <= not s_qnice_write_i;
         end if;

         -- An answer that nobody waits for must not touch the data of the last read
         if m_avm_readdatavalid_i = '1' and reading = '1' then
            s_qnice_readdata_o <= m_avm_readdata_i;
            reading       <= '0';
         end if;

         -- The watchdog, see above. A command that still waits for m_avm_waitrequest_i needs no
         -- help. Address, byte enables and burst count are still in their registers.
         if s_qnice_wait_o = '1' then
            if watchdog = G_TIMEOUT_CYCLES then
               watchdog <= 0;
               if reading = '1' and m_avm_read_o = '0' and m_avm_write_o = '0' then
                  m_avm_read_o <= '1';
               end if;
            else
               watchdog <= watchdog + 1;
            end if;
         else
            watchdog <= 0;
         end if;

         if rst_i = '1' then
            m_avm_write_o <= '0';
            m_avm_read_o  <= '0';
            reading       <= '0';
            watchdog      <= 0;
         end if;
      end if;
   end process convert_proc;

end architecture synthesis;

