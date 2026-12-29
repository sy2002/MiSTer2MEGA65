----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Buffer for a disk image in the HyperRAM
--
-- The Shell copies the whole disk image into a buffer when the user mounts it, and serves
-- the requests of the drive from there (through vdrives.vhd). Larger images do not fit into
-- the block RAM of the FPGA: a D81 of the C64 has 819,200 bytes, that is 200 of the 365
-- block RAMs, and an ADF of the Amiga is even larger. This entity shows QNICE a region of
-- the HyperRAM instead.
--
-- QNICE sees one byte per address, as the Shell expects it of every buffer. An even address is
-- the low byte of a HyperRAM word, an odd address the high byte. QNICE waits while a read
-- is under way. It can fill the buffer and read it, nobody else has to know about it.
--
-- How a core uses it, one instance per virtual drive:
--
-- 1. CORE/vhdl/globals.vhd: choose the region in the HyperRAM and a device number for QNICE
--    (0x0100 or higher). C_HMAP_* are in units of 4k words, so an image of 819,200 bytes
--    needs 100 units. The next region begins behind the largest image that the drive takes:
--    this entity does not check the size, a longer file runs into the next region.
--
--       constant C_HMAP_DISK    : std_logic_vector(15 downto 0) := x"0200";
--       constant C_DEV_DISK_BUF : std_logic_vector(15 downto 0) := x"0102";
--       constant C_VD_BUFFER    : vd_buf_array := (C_DEV_DISK_BUF, x"EEEE");
--
-- 2. CORE/vhdl/mega65.vhd: the instance.
--
--       i_disk_buffer : entity work.hyperram_mount_buffer
--          generic map (
--             G_BASE_ADDRESS => C_HMAP_DISK(9 downto 0) & x"000"
--          )
--          port map (
--             qnice_clk_i  => qnice_clk_i,
--             qnice_rst_i  => qnice_rst_i,
--             qnice_addr_i => qnice_dev_addr_i,
--             qnice_data_i => qnice_dev_data_i,
--             qnice_ce_i   => qnice_disk_ce,
--             qnice_we_i   => qnice_disk_we,
--             ...
--
-- 3. The process core_specific_devices in mega65.vhd: qnice_disk_ce and qnice_disk_we have
--    the default value '0' there.
--
--       when C_DEV_DISK_BUF =>
--          qnice_disk_ce    <= qnice_dev_ce_i;
--          qnice_disk_we    <= qnice_dev_we_i;
--          qnice_dev_data_o <= qnice_disk_data;
--          qnice_dev_wait_o <= qnice_disk_wait;
--
-- 4. Connect the hr_* ports to the hr_core_* ports of the core. If there is more than one
--    user of the HyperRAM in the core, all of them go to an avm_arbit_general (three or
--    four users) or an avm_arbit (two users) first.
--
-- 5. Add this file to all four Vivado projects CORE/CORE-R*.xpr (VHDL 2008).
--
-- The reset button resets the HyperRAM but not QNICE. qnice2hyperram.vhd says what happens to
-- reads and writes of QNICE then.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library xpm;
use xpm.vcomponents.all;

entity hyperram_mount_buffer is
   generic (
      G_BASE_ADDRESS     : std_logic_vector(21 downto 0)   -- of the region: a word address
   );
   port (
      -- QNICE clock domain: a device with one byte per address
      qnice_clk_i        : in  std_logic;
      qnice_rst_i        : in  std_logic;
      qnice_addr_i       : in  std_logic_vector(27 downto 0);
      qnice_data_i       : in  std_logic_vector(15 downto 0);
      qnice_ce_i         : in  std_logic;
      qnice_we_i         : in  std_logic;
      qnice_data_o       : out std_logic_vector(15 downto 0);
      qnice_wait_o       : out std_logic;

      -- HyperRAM clock domain: Avalon master
      hr_clk_i           : in  std_logic;
      hr_rst_i           : in  std_logic;
      hr_write_o         : out std_logic;
      hr_read_o          : out std_logic;
      hr_address_o       : out std_logic_vector(31 downto 0);
      hr_writedata_o     : out std_logic_vector(15 downto 0);
      hr_byteenable_o    : out std_logic_vector( 1 downto 0);
      hr_burstcount_o    : out std_logic_vector( 7 downto 0);
      hr_readdata_i      : in  std_logic_vector(15 downto 0);
      hr_readdatavalid_i : in  std_logic;
      hr_waitrequest_i   : in  std_logic
   );
end entity hyperram_mount_buffer;

architecture synthesis of hyperram_mount_buffer is

   signal qnice_hr_rst            : std_logic;
   signal qnice_word_address      : std_logic_vector(31 downto 0);
   signal qnice_word              : std_logic_vector(15 downto 0);
   signal qnice_byteenable        : std_logic_vector( 1 downto 0);
   signal qnice_wait              : std_logic;

   -- Avalon master in the QNICE clock domain, into avm_fifo
   signal qnice_avm_write         : std_logic;
   signal qnice_avm_read          : std_logic;
   signal qnice_avm_address       : std_logic_vector(31 downto 0);
   signal qnice_avm_writedata     : std_logic_vector(15 downto 0);
   signal qnice_avm_byteenable    : std_logic_vector( 1 downto 0);
   signal qnice_avm_burstcount    : std_logic_vector( 7 downto 0);
   signal qnice_avm_readdata      : std_logic_vector(15 downto 0);
   signal qnice_avm_readdatavalid : std_logic;
   signal qnice_avm_waitrequest   : std_logic;

begin

   -- Bit 0 of the byte address selects the half of the word, the rest is the word address
   qnice_word_address <= std_logic_vector(("00000" & unsigned(qnice_addr_i(27 downto 1))) +
                                          ("0000000000" & unsigned(G_BASE_ADDRESS)));
   qnice_byteenable   <= "10" when qnice_addr_i(0) = '1' else
                         "01";

   p_read : process (all)
   begin
      qnice_data_o <= x"0000";
      qnice_wait_o <= '0';
      if qnice_ce_i = '1' then
         qnice_wait_o <= qnice_wait;
         if qnice_addr_i(0) = '1' then
            qnice_data_o <= x"00" & qnice_word(15 downto 8);
         else
            qnice_data_o <= x"00" & qnice_word(7 downto 0);
         end if;
      end if;
   end process p_read;

   -- See the rules in qnice2hyperram.vhd
   i_hr_rst2qnice : xpm_cdc_single
      port map (
         src_clk  => hr_clk_i,
         src_in   => hr_rst_i,
         dest_clk => qnice_clk_i,
         dest_out => qnice_hr_rst
      ); -- i_hr_rst2qnice

   i_qnice2hyperram : entity work.qnice2hyperram
      port map (
         clk_i                 => qnice_clk_i,
         rst_i                 => qnice_rst_i,
         s_qnice_wait_o        => qnice_wait,
         s_qnice_address_i     => qnice_word_address,
         s_qnice_cs_i          => qnice_ce_i,
         s_qnice_write_i       => qnice_we_i,
         -- The byte goes to both halves of the word, the byte enables select one
         s_qnice_writedata_i   => qnice_data_i(7 downto 0) & qnice_data_i(7 downto 0),
         s_qnice_byteenable_i  => qnice_byteenable,
         s_qnice_readdata_o    => qnice_word,
         m_avm_rst_i           => qnice_hr_rst,
         m_avm_write_o         => qnice_avm_write,
         m_avm_read_o          => qnice_avm_read,
         m_avm_address_o       => qnice_avm_address,
         m_avm_writedata_o     => qnice_avm_writedata,
         m_avm_byteenable_o    => qnice_avm_byteenable,
         m_avm_burstcount_o    => qnice_avm_burstcount,
         m_avm_readdata_i      => qnice_avm_readdata,
         m_avm_readdatavalid_i => qnice_avm_readdatavalid,
         m_avm_waitrequest_i   => qnice_avm_waitrequest
      ); -- i_qnice2hyperram

   -- Clock domain crossing: QNICE to HyperRAM
   i_avm_fifo : entity work.avm_fifo
      generic map (
         G_WR_DEPTH     => 16,
         G_RD_DEPTH     => 16,
         G_FILL_SIZE    => 1,
         G_ADDRESS_SIZE => 32,
         G_DATA_SIZE    => 16
      )
      port map (
         s_clk_i               => qnice_clk_i,
         s_rst_i               => qnice_rst_i,
         s_avm_waitrequest_o   => qnice_avm_waitrequest,
         s_avm_write_i         => qnice_avm_write,
         s_avm_read_i          => qnice_avm_read,
         s_avm_address_i       => qnice_avm_address,
         s_avm_writedata_i     => qnice_avm_writedata,
         s_avm_byteenable_i    => qnice_avm_byteenable,
         s_avm_burstcount_i    => qnice_avm_burstcount,
         s_avm_readdata_o      => qnice_avm_readdata,
         s_avm_readdatavalid_o => qnice_avm_readdatavalid,
         m_clk_i               => hr_clk_i,
         m_rst_i               => hr_rst_i,
         m_avm_waitrequest_i   => hr_waitrequest_i,
         m_avm_write_o         => hr_write_o,
         m_avm_read_o          => hr_read_o,
         m_avm_address_o       => hr_address_o,
         m_avm_writedata_o     => hr_writedata_o,
         m_avm_byteenable_o    => hr_byteenable_o,
         m_avm_burstcount_o    => hr_burstcount_o,
         m_avm_readdata_i      => hr_readdata_i,
         m_avm_readdatavalid_i => hr_readdatavalid_i
      ); -- i_avm_fifo

end architecture synthesis;
