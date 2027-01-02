library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std_unsigned.all;

-- This module allows the QNICE CPU to access an Avalon Memory Mapped
-- device (normally the HyperRAM device of the MEGA65).
--
-- This module runs in the QNICE clock domain. QNICE works on the falling edge, the
-- Avalon side on the rising edge.
--
-- A write is posted: QNICE goes on at once, and the write waits here and in the avm_fifo
-- behind this module. A read stops QNICE until the data is there. As long as QNICE stands
-- still, there is no menu and no keyboard.
--
-- What happens when the HyperRAM gets a reset
--
--    The reset button resets the HyperRAM and everything in its clock domain, while QNICE
--    and the queue in avm_fifo keep running (see hr_rst in clk_m2m.vhd). A read that QNICE
--    waits for is in one of two places then:
--
--    * The memory was already working on it, or the answer was on its way back. The answer
--      is lost. A watchdog sends the read again after G_TIMEOUT_CYCLES without an answer.
--    * It still waits in the queue. The memory answers it after the reset, and it must not
--      be sent again: the surplus answer could be taken for the data of a later read.
--
--    This module cannot see which of the two it is, but time tells: after the reset, a read
--    in the queue gets its answer long before the watchdog ends. So the watchdog is held at
--    zero as long as the reset lasts, and that is what m_avm_rst_i is for.
--
--    A write that waits in the queue is done after the reset. Only the last command that
--    left the queue before the reset can be lost, because the memory was working on it. If
--    this is a write, this module does not know about it. hyperram_mount_buffer.vhd repeats
--    this write, because a wrong byte in a disk image would go back to the SD card. The bridge
--    in framework.vhd (device M2M$HYPERRAM) does not: a ROM that was being loaded during a
--    reset can have one wrong byte.
--
-- Rules for using it
--
--    1. m_avm_rst_i is the reset of the HyperRAM (hr_rst_i of the core), synchronized to
--       clk_i with xpm_cdc_single. Without it, a reset during a read can give QNICE wrong data.
--    2. The QNICE side of the avm_fifo (s_rst_i) gets the reset of QNICE and not the one of
--       the HyperRAM. Otherwise the queue loses its writes, for example a part of the disk
--       image that is being loaded.
--    3. G_TIMEOUT_CYCLES has to be longer than the time from the end of the reset to the
--       answer of the last command in the queue. The controller of the HyperRAM needs 150 us
--       to start. The default is 655 us at 50 MHz.
--    4. No avm_cache between this module and the avm_fifo. It does not survive a reset of the
--       HyperRAM, and the watchdog cannot help it: see rule 3 in the header of avm_cache.vhd.
--
-- hyperram_mount_buffer.vhd shows how to connect this module.

entity qnice2hyperram is
   generic (
      -- Watchdog: QNICE clock cycles without an answer before a read is sent again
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
      m_avm_rst_i           : in  std_logic := '0'; -- the HyperRAM is in reset, see rule 1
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

   signal accepted : std_logic;                               -- the memory has taken the command
   signal waiting  : std_logic;                               -- the memory has not taken it yet
   signal reading  : std_logic;                               -- QNICE waits for the data of a read
   signal answered : std_logic;                               -- the data came in the last cycle
   signal refused  : std_logic;                               -- QNICE has to ask again
   signal watchdog : natural range 0 to G_TIMEOUT_CYCLES;

begin

   waiting        <= (m_avm_write_o or m_avm_read_o) and not accepted;
   s_qnice_wait_o <= reading or refused;

   -- The memory takes a command at the rising edge. Half a cycle later its waitrequest may
   -- already belong to the next command, so it has to be sampled here.
   accept_proc : process (clk_i)
   begin
      if rising_edge(clk_i) then
         accepted <= (m_avm_write_o or m_avm_read_o) and not m_avm_waitrequest_i;
      end if;
   end process accept_proc;

   convert_proc : process (clk_i)
   begin
      if falling_edge(clk_i) then
         answered <= m_avm_readdatavalid_i and reading;
         refused  <= '0';

         if accepted = '1' then
            m_avm_write_o <= '0';
            m_avm_read_o  <= '0';
         end if;

         -- As long as QNICE waits for the data of a read, it cannot ask for anything else
         if s_qnice_cs_i = '1' and reading = '0' then
            -- In the cycle after a read the address is still on the bus, because QNICE executes
            -- the instruction. This is not a new read, and QNICE does not look at the wait signal.
            -- But an instruction with two operands asks for the second one here: let it wait.
            if waiting = '1' or answered = '1' then
               refused <= '1';
            else
               m_avm_write_o      <= s_qnice_write_i;
               m_avm_read_o       <= not s_qnice_write_i;
               m_avm_address_o    <= s_qnice_address_i;
               m_avm_writedata_o  <= s_qnice_writedata_i;
               m_avm_byteenable_o <= s_qnice_byteenable_i;
               m_avm_burstcount_o <= X"01";

               reading <= not s_qnice_write_i;
            end if;
         end if;

         -- An answer that nobody waits for must not touch the data of the last read
         if m_avm_readdatavalid_i = '1' and reading = '1' then
            s_qnice_readdata_o <= m_avm_readdata_i;
            reading            <= '0';
         end if;

         -- The watchdog, see above. It counts while a read that the memory has taken waits for
         -- its answer. Address, byte enables and burst count are still in their registers.
         watchdog <= 0;
         if reading = '1' and m_avm_read_o = '0' and m_avm_readdatavalid_i = '0' and m_avm_rst_i = '0' then
            if watchdog = G_TIMEOUT_CYCLES then
               m_avm_read_o <= '1';
            else
               watchdog <= watchdog + 1;
            end if;
         end if;

         if rst_i = '1' then
            m_avm_write_o <= '0';
            m_avm_read_o  <= '0';
            reading       <= '0';
            answered      <= '0';
            refused       <= '0';
            watchdog      <= 0;
         end if;
      end if;
   end process convert_proc;

end architecture synthesis;

