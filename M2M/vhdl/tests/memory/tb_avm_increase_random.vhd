----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench for avm_increase.vhd, part 1: random traffic on a small region
--
-- The memory sends the words of a read with gaps. The converter must not send a
-- word twice when the next one is late.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_avm_increase_random is
   generic (
      G_SHIFT      : positive := 3; -- 2**G_SHIFT narrow words in a wide word
      G_BURST_SIZE : positive := 8;
      G_MAX_BURST  : positive := 16;
      G_STALL      : natural  := 30;
      G_GAP        : natural  := 20;
      G_LATENCY    : natural  := 6;
      G_REQUESTS   : positive := 5000;
      G_SEED       : positive := 1
   );
end entity tb_avm_increase_random;

architecture simulation of tb_avm_increase_random is

   constant C_NARROW_ADDRESS : positive := 32;
   constant C_NARROW_DATA    : positive := 16;
   constant C_WIDE_ADDRESS   : positive := C_NARROW_ADDRESS - G_SHIFT;
   constant C_WIDE_DATA      : positive := C_NARROW_DATA * 2 ** G_SHIFT;

   signal clk : std_logic := '0';
   signal rst : std_logic := '1';

   signal s_waitrequest   : std_logic;
   signal s_write         : std_logic;
   signal s_read          : std_logic;
   signal s_address       : std_logic_vector(C_NARROW_ADDRESS - 1 downto 0);
   signal s_writedata     : std_logic_vector(C_NARROW_DATA - 1 downto 0);
   signal s_byteenable    : std_logic_vector(C_NARROW_DATA / 8 - 1 downto 0);
   signal s_burstcount    : std_logic_vector(G_BURST_SIZE - 1 downto 0);
   signal s_readdata      : std_logic_vector(C_NARROW_DATA - 1 downto 0);
   signal s_readdatavalid : std_logic;

   signal m_waitrequest   : std_logic;
   signal m_write         : std_logic;
   signal m_read          : std_logic;
   signal m_address       : std_logic_vector(C_WIDE_ADDRESS - 1 downto 0);
   signal m_writedata     : std_logic_vector(C_WIDE_DATA - 1 downto 0);
   signal m_byteenable    : std_logic_vector(C_WIDE_DATA / 8 - 1 downto 0);
   signal m_burstcount    : std_logic_vector(G_BURST_SIZE - 1 downto 0);
   signal m_readdata      : std_logic_vector(C_WIDE_DATA - 1 downto 0);
   signal m_readdatavalid : std_logic;

   signal done          : boolean;
   signal master_errors : natural;
   signal memory_errors : natural;

begin

   clk <= not clk after 5 ns when not done else '0';
   rst <= '1', '0' after 33 ns;

   i_master : entity work.avm_test_master
      generic map (
         G_ADDRESS_SIZE => C_NARROW_ADDRESS,
         G_DATA_SIZE    => C_NARROW_DATA,
         G_BURST_SIZE   => G_BURST_SIZE,
         G_BASE         => 64,
         G_WORDS        => 2 * G_MAX_BURST,
         G_MAX_BURST    => G_MAX_BURST,
         G_REQUESTS     => G_REQUESTS,
         G_SEED         => G_SEED
      )
      port map (
         clk_i               => clk,
         rst_i               => rst,
         avm_waitrequest_i   => s_waitrequest,
         avm_write_o         => s_write,
         avm_read_o          => s_read,
         avm_address_o       => s_address,
         avm_writedata_o     => s_writedata,
         avm_byteenable_o    => s_byteenable,
         avm_burstcount_o    => s_burstcount,
         avm_readdata_i      => s_readdata,
         avm_readdatavalid_i => s_readdatavalid,
         done_o              => done,
         errors_o            => master_errors
      ); -- i_master

   i_dut : entity work.avm_increase
      generic map (
         G_SLAVE_ADDRESS_SIZE  => C_NARROW_ADDRESS,
         G_SLAVE_DATA_SIZE     => C_NARROW_DATA,
         G_MASTER_ADDRESS_SIZE => C_WIDE_ADDRESS,
         G_MASTER_DATA_SIZE    => C_WIDE_DATA,
         G_BURST_SIZE          => G_BURST_SIZE
      )
      port map (
         clk_i                 => clk,
         rst_i                 => rst,
         s_avm_write_i         => s_write,
         s_avm_read_i          => s_read,
         s_avm_address_i       => s_address,
         s_avm_writedata_i     => s_writedata,
         s_avm_byteenable_i    => s_byteenable,
         s_avm_burstcount_i    => s_burstcount,
         s_avm_readdata_o      => s_readdata,
         s_avm_readdatavalid_o => s_readdatavalid,
         s_avm_waitrequest_o   => s_waitrequest,
         m_avm_write_o         => m_write,
         m_avm_read_o          => m_read,
         m_avm_address_o       => m_address,
         m_avm_writedata_o     => m_writedata,
         m_avm_byteenable_o    => m_byteenable,
         m_avm_burstcount_o    => m_burstcount,
         m_avm_readdata_i      => m_readdata,
         m_avm_readdatavalid_i => m_readdatavalid,
         m_avm_waitrequest_i   => m_waitrequest
      ); -- i_dut

   i_memory : entity work.avm_test_memory
      generic map (
         G_ADDRESS_SIZE => C_WIDE_ADDRESS,
         G_DATA_SIZE    => C_WIDE_DATA,
         G_BURST_SIZE   => G_BURST_SIZE,
         G_STALL        => G_STALL,
         G_GAP          => G_GAP,
         G_MIN_LATENCY  => 0,
         G_MAX_LATENCY  => G_LATENCY,
         G_PENDING      => 2,
         G_SEED         => G_SEED + 1
      )
      port map (
         clk_i               => clk,
         rst_i               => rst,
         avm_waitrequest_o   => m_waitrequest,
         avm_write_i         => m_write,
         avm_read_i          => m_read,
         avm_address_i       => m_address,
         avm_writedata_i     => m_writedata,
         avm_byteenable_i    => m_byteenable,
         avm_burstcount_i    => m_burstcount,
         avm_readdata_o      => m_readdata,
         avm_readdatavalid_o => m_readdatavalid,
         errors_o            => memory_errors
      ); -- i_memory

   result_proc : process
   begin
      wait until done;
      wait for 1 ns;
      assert master_errors = 0 and memory_errors = 0
         report "tb_avm_increase_random: " & integer'image(master_errors) & " wrong results, " &
                integer'image(memory_errors) & " bus errors"
         severity failure;
      report "tb_avm_increase_random: PASS";
      wait;
   end process result_proc;

end architecture simulation;
