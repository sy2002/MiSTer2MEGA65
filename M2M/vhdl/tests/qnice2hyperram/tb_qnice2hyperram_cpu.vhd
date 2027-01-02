----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: the real QNICE CPU works with the HyperRAM through qnice2hyperram.vhd
--
-- Two computers run the same program of random instructions. In one of them the
-- window at 0x7000 is a plain RAM, in the other one it is the HyperRAM behind the
-- bridge and avm_fifo. The instructions use the window as their source, as their
-- destination or as both, in all addressing modes. At the end the program copies the
-- window and the registers to the RAM at 0x8000. Both computers must have the same
-- values there.
--
-- G_RESETS: the HyperRAM gets a reset again and again while the program runs. The
-- instructions only read the window then, because a reset may cost a write.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

package cpu_system_pkg is

   constant C_ROM_WORDS    : positive := 16384;
   constant C_RAM_WORDS    : positive := 128;
   constant C_WINDOW_WORDS : positive := 64;

   type word_array is array (natural range <>) of std_logic_vector(15 downto 0);

end package cpu_system_pkg;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library xpm;
use xpm.vcomponents.all;

use work.avm_test_pkg.all;
use work.cpu_system_pkg.all;

-- One of the two computers
entity cpu_system is
   generic (
      G_HYPERRAM       : boolean;
      G_WAIT_GATE      : boolean;     -- true: the CPU sees the wait signal only while it uses the window
      G_CACHE          : boolean;     -- true: avm_cache sits between the bridge and avm_fifo
      G_TIMEOUT_CYCLES : natural;     -- watchdog of the bridge
      G_INIT_CLOCKS    : natural;     -- see bridge_memory.vhd
      G_SEED           : positive
   );
   port (
      clk_i    : in    std_logic;
      rst_i    : in    std_logic;
      hr_clk_i : in    std_logic;
      hr_rst_i : in    std_logic;
      rom_i    : in    word_array(0 to C_ROM_WORDS - 1);
      ram_o    : out   word_array(0 to C_RAM_WORDS - 1);
      halt_o   : out   std_logic
   );
end entity cpu_system;

architecture simulation of cpu_system is

   signal cpu_wait     : std_logic;
   signal cpu_addr     : std_logic_vector(15 downto 0);
   signal cpu_data_in  : std_logic_vector(15 downto 0);
   signal cpu_data_out : std_logic_vector(15 downto 0);
   signal cpu_dir      : std_logic;
   signal cpu_valid    : std_logic;

   signal memory_data  : std_logic_vector(15 downto 0);
   signal window_ce    : std_logic;
   signal window_we    : std_logic;
   signal window_data  : std_logic_vector(15 downto 0);
   signal window_wait  : std_logic;

begin

   -- As in qnice.vhd
   window_ce   <= '1' when cpu_addr(15 downto 12) = X"7" else '0';
   window_we   <= window_ce and cpu_dir and cpu_valid;
   cpu_data_in <= window_data when window_ce = '1' else memory_data;
   cpu_wait    <= window_wait and window_ce when G_WAIT_GATE else window_wait;

   cpu_inst : entity work.qnice_cpu
      port map (
         clk            => clk_i,
         reset          => rst_i,
         wait_for_data  => cpu_wait,
         addr           => cpu_addr,
         data_in        => cpu_data_in,
         data_out       => cpu_data_out,
         data_dir       => cpu_dir,
         data_valid     => cpu_valid,
         halt           => halt_o,
         ins_cnt_strobe => open,
         int_n          => '1',
         igrant_n       => open
      ); -- cpu_inst

   -- ROM at 0x0000 and RAM at 0x8000. The memories of QNICE work on the falling edge.
   memory_proc : process (clk_i)
      variable ram : word_array(0 to C_RAM_WORDS - 1) := (others => (others => '0'));
   begin
      if falling_edge(clk_i) then
         if cpu_addr(15) = '0' then
            memory_data <= rom_i(to_integer(unsigned(cpu_addr) mod C_ROM_WORDS));
         else
            if cpu_dir = '1' and cpu_valid = '1' then
               ram(to_integer(unsigned(cpu_addr) mod C_RAM_WORDS)) := cpu_data_out;
            end if;
            memory_data <= ram(to_integer(unsigned(cpu_addr) mod C_RAM_WORDS));
            ram_o       <= ram;
         end if;
      end if;
   end process memory_proc;

   ram_gen : if not G_HYPERRAM generate

      window_proc : process (clk_i)
         variable window  : word_array(0 to C_WINDOW_WORDS - 1);
         variable started : boolean := false;
         variable index   : natural;
      begin
         if not started then
            for i in window'range loop
               window(i) := init_byte(2 * i + 1) & init_byte(2 * i);
            end loop;
            started := true;
         end if;
         if falling_edge(clk_i) and window_ce = '1' then
            index := to_integer(unsigned(cpu_addr) mod C_WINDOW_WORDS);
            if window_we = '1' then
               window(index) := cpu_data_out;
            end if;
            window_data <= window(index);
         end if;
      end process window_proc;

      window_wait <= '0';

   end generate ram_gen;

   hyperram_gen : if G_HYPERRAM generate

      signal hr_rst          : std_logic;     -- the reset of the HyperRAM in the clock domain of QNICE

      signal q_write         : std_logic;
      signal q_read          : std_logic;
      signal q_address       : std_logic_vector(31 downto 0);
      signal q_writedata     : std_logic_vector(15 downto 0);
      signal q_byteenable    : std_logic_vector(1 downto 0);
      signal q_burstcount    : std_logic_vector(7 downto 0);
      signal q_readdata      : std_logic_vector(15 downto 0);
      signal q_readdatavalid : std_logic;
      signal q_waitrequest   : std_logic;

      signal c_write         : std_logic;
      signal c_read          : std_logic;
      signal c_address       : std_logic_vector(31 downto 0);
      signal c_writedata     : std_logic_vector(15 downto 0);
      signal c_byteenable    : std_logic_vector(1 downto 0);
      signal c_burstcount    : std_logic_vector(7 downto 0);
      signal c_readdata      : std_logic_vector(15 downto 0);
      signal c_readdatavalid : std_logic;
      signal c_waitrequest   : std_logic;

      signal m_write         : std_logic;
      signal m_read          : std_logic;
      signal m_address       : std_logic_vector(31 downto 0);
      signal m_writedata     : std_logic_vector(15 downto 0);
      signal m_byteenable    : std_logic_vector(1 downto 0);
      signal m_burstcount    : std_logic_vector(7 downto 0);
      signal m_readdata      : std_logic_vector(15 downto 0);
      signal m_readdatavalid : std_logic;
      signal m_waitrequest   : std_logic;

   begin

      -- As in framework.vhd
      hr_rst_inst : xpm_cdc_single
         port map (
            src_clk  => hr_clk_i,
            src_in   => hr_rst_i,
            dest_clk => clk_i,
            dest_out => hr_rst
         ); -- hr_rst_inst

      dut_inst : entity work.qnice2hyperram
         generic map (
            G_TIMEOUT_CYCLES => G_TIMEOUT_CYCLES
         )
         port map (
            clk_i                           => clk_i,
            rst_i                           => rst_i,
            s_qnice_wait_o                  => window_wait,
            s_qnice_address_i(31 downto 6)  => (others => '0'),
            s_qnice_address_i(5 downto 0)   => cpu_addr(5 downto 0),
            s_qnice_cs_i                    => window_ce,
            s_qnice_write_i                 => window_we,
            s_qnice_writedata_i             => cpu_data_out,
            s_qnice_byteenable_i            => "11",
            s_qnice_readdata_o              => window_data,
            m_avm_rst_i                     => hr_rst,
            m_avm_write_o                   => q_write,
            m_avm_read_o                    => q_read,
            m_avm_address_o                 => q_address,
            m_avm_writedata_o               => q_writedata,
            m_avm_byteenable_o              => q_byteenable,
            m_avm_burstcount_o              => q_burstcount,
            m_avm_readdata_i                => q_readdata,
            m_avm_readdatavalid_i           => q_readdatavalid,
            m_avm_waitrequest_i             => q_waitrequest
         ); -- dut_inst

      no_cache_gen : if not G_CACHE generate
         c_write         <= q_write;
         c_read          <= q_read;
         c_address       <= q_address;
         c_writedata     <= q_writedata;
         c_byteenable    <= q_byteenable;
         c_burstcount    <= q_burstcount;
         q_readdata      <= c_readdata;
         q_readdatavalid <= c_readdatavalid;
         q_waitrequest   <= c_waitrequest;
      end generate no_cache_gen;

      cache_gen : if G_CACHE generate

         cache_inst : entity work.avm_cache
            generic map (
               G_CACHE_SIZE   => 8,
               G_ADDRESS_SIZE => 32,
               G_DATA_SIZE    => 16
            )
            port map (
               clk_i                 => clk_i,
               rst_i                 => rst_i,
               s_avm_waitrequest_o   => q_waitrequest,
               s_avm_write_i         => q_write,
               s_avm_read_i          => q_read,
               s_avm_address_i       => q_address,
               s_avm_writedata_i     => q_writedata,
               s_avm_byteenable_i    => q_byteenable,
               s_avm_burstcount_i    => q_burstcount,
               s_avm_readdata_o      => q_readdata,
               s_avm_readdatavalid_o => q_readdatavalid,
               m_avm_waitrequest_i   => c_waitrequest,
               m_avm_write_o         => c_write,
               m_avm_read_o          => c_read,
               m_avm_address_o       => c_address,
               m_avm_writedata_o     => c_writedata,
               m_avm_byteenable_o    => c_byteenable,
               m_avm_burstcount_o    => c_burstcount,
               m_avm_readdata_i      => c_readdata,
               m_avm_readdatavalid_i => c_readdatavalid
            ); -- cache_inst

      end generate cache_gen;

      fifo_inst : entity work.avm_fifo
         generic map (
            G_WR_DEPTH     => 16,
            G_RD_DEPTH     => 16,
            G_FILL_SIZE    => 1,
            G_ADDRESS_SIZE => 32,
            G_DATA_SIZE    => 16
         )
         port map (
            s_clk_i               => clk_i,
            s_rst_i               => rst_i,
            s_avm_waitrequest_o   => c_waitrequest,
            s_avm_write_i         => c_write,
            s_avm_read_i          => c_read,
            s_avm_address_i       => c_address,
            s_avm_writedata_i     => c_writedata,
            s_avm_byteenable_i    => c_byteenable,
            s_avm_burstcount_i    => c_burstcount,
            s_avm_readdata_o      => c_readdata,
            s_avm_readdatavalid_o => c_readdatavalid,
            m_clk_i               => hr_clk_i,
            m_rst_i               => hr_rst_i,
            m_avm_waitrequest_i   => m_waitrequest,
            m_avm_write_o         => m_write,
            m_avm_read_o          => m_read,
            m_avm_address_o       => m_address,
            m_avm_writedata_o     => m_writedata,
            m_avm_byteenable_o    => m_byteenable,
            m_avm_burstcount_o    => m_burstcount,
            m_avm_readdata_i      => m_readdata,
            m_avm_readdatavalid_i => m_readdatavalid
         ); -- fifo_inst

      memory_inst : entity work.bridge_memory
         generic map (
            G_REAL        => false,
            G_INIT_CLOCKS => G_INIT_CLOCKS,
            G_STALL       => 60,
            G_SEED        => G_SEED
         )
         port map (
            clk_i               => hr_clk_i,
            rst_i               => hr_rst_i,
            avm_waitrequest_o   => m_waitrequest,
            avm_write_i         => m_write,
            avm_read_i          => m_read,
            avm_address_i       => m_address,
            avm_writedata_i     => m_writedata,
            avm_byteenable_i    => m_byteenable,
            avm_burstcount_i    => m_burstcount,
            avm_readdata_o      => m_readdata,
            avm_readdatavalid_o => m_readdatavalid
         ); -- memory_inst

   end generate hyperram_gen;

end architecture simulation;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.avm_test_pkg.all;
use work.cpu_system_pkg.all;

entity tb_qnice2hyperram_cpu is
   generic (
      G_INSTRUCTIONS   : positive := 2000;
      G_BOTH           : natural  := 40;       -- percent of the instructions with two operands in the window
      G_WAIT_GATE      : boolean  := false;
      G_CACHE          : boolean  := false;
      G_RESETS         : boolean  := false;
      G_TIMEOUT_CYCLES : natural  := 32768;
      G_INIT_CLOCKS    : natural  := 0;
      G_SEED           : positive := 1
   );
end entity tb_qnice2hyperram_cpu;

architecture simulation of tb_qnice2hyperram_cpu is

   signal clk      : std_logic := '0';
   signal hr_clk   : std_logic := '0';
   signal rst      : std_logic := '1';
   signal hr_rst   : std_logic := '1';
   signal rom      : word_array(0 to C_ROM_WORDS - 1) := (others => X"E000");
   signal ram_ref  : word_array(0 to C_RAM_WORDS - 1);
   signal ram_dut  : word_array(0 to C_RAM_WORDS - 1);
   signal halt_ref : std_logic;
   signal halt_dut : std_logic;
   signal resets   : natural := 0;

begin

   clk    <= not clk after 10 ns;
   hr_clk <= not hr_clk after 5 ns;

   reset_proc : process
      variable seed1, seed2 : positive := G_SEED + 21;
      variable clocks       : natural;
   begin
      wait for 200 ns;
      hr_rst <= '0';
      wait until rst = '0';
      while G_RESETS loop
         random(seed1, seed2, 1, 3000, clocks);
         wait for clocks * 10 ns;
         wait until rising_edge(hr_clk);
         hr_rst <= '1';
         random(seed1, seed2, 20, 1500, clocks);
         wait for clocks * 10 ns;
         wait until rising_edge(hr_clk);
         hr_rst <= '0';
         resets <= resets + 1;
      end loop;
      wait;
   end process reset_proc;

   ref_inst : entity work.cpu_system
      generic map (
         G_HYPERRAM       => false,
         G_WAIT_GATE      => G_WAIT_GATE,
         G_CACHE          => G_CACHE,
         G_TIMEOUT_CYCLES => G_TIMEOUT_CYCLES,
         G_INIT_CLOCKS    => G_INIT_CLOCKS,
         G_SEED           => G_SEED
      )
      port map (
         clk_i    => clk,
         rst_i    => rst,
         hr_clk_i => hr_clk,
         hr_rst_i => hr_rst,
         rom_i    => rom,
         ram_o    => ram_ref,
         halt_o   => halt_ref
      ); -- ref_inst

   dut_inst : entity work.cpu_system
      generic map (
         G_HYPERRAM       => true,
         G_WAIT_GATE      => G_WAIT_GATE,
         G_CACHE          => G_CACHE,
         G_TIMEOUT_CYCLES => G_TIMEOUT_CYCLES,
         G_INIT_CLOCKS    => G_INIT_CLOCKS,
         G_SEED           => G_SEED
      )
      port map (
         clk_i    => clk,
         rst_i    => rst,
         hr_clk_i => hr_clk,
         hr_rst_i => hr_rst,
         rom_i    => rom,
         ram_o    => ram_dut,
         halt_o   => halt_dut
      ); -- dut_inst

   main_proc : process
      variable seed1   : positive := G_SEED;
      variable seed2   : positive := G_SEED + 1234;
      variable program : word_array(0 to C_ROM_WORDS - 1) := (others => X"E000");   -- HALT
      variable length  : natural := 0;
      variable opcode  : integer;
      variable source  : integer;
      variable target  : integer;
      variable value   : integer;
      variable both    : boolean;
      variable errors  : natural := 0;
      variable hang    : natural := 0;

      procedure emit(word : natural) is
      begin
         program(length) := std_logic_vector(to_unsigned(word, 16));
         length          := length + 1;
      end procedure emit;

      -- Addressing modes: 0 = Rx, 1 = @Rx, 2 = @Rx++, 3 = @--Rx
      procedure instruction(code, from_reg, from_mode, to_reg, to_mode : natural) is
      begin
         emit(code * 4096 + from_reg * 256 + from_mode * 64 + to_reg * 4 + to_mode);
      end procedure instruction;

      procedure load(to_reg, constant_value : natural) is
      begin
         instruction(0, 15, 2, to_reg, 0);    -- MOVE <constant>, Rx
         emit(constant_value);
      end procedure load;

   begin
      for i in 0 to 7 loop
         load(i, 1000 + 77 * i);
      end loop;

      for i in 1 to G_INSTRUCTIONS loop
         -- R8 and R9 point into the window
         random(seed1, seed2, 1, C_WINDOW_WORDS - 2, value);
         load(8, 16#7000# + value);
         random(seed1, seed2, 1, C_WINDOW_WORDS - 2, value);
         load(9, 16#7000# + value);

         random(seed1, seed2, 0, 12, opcode);       -- MOVE to CMP
         chance(seed1, seed2, G_BOTH, both);
         random(seed1, seed2, 1, 3, source);
         random(seed1, seed2, 1, 3, target);
         random(seed1, seed2, 0, 7, value);
         if G_RESETS then
            instruction(opcode, 8, source, value, 0);
         elsif both then
            instruction(opcode, 8, source, 9, target);
         elsif value < 4 then
            instruction(opcode, 8, source, value, 0);
         else
            instruction(opcode, value, 0, 9, target);
         end if;
      end loop;

      -- The window and the registers go to the RAM, the values of the pointers are too
      load(8, 16#7000#);
      load(9, 16#8000#);
      for i in 1 to C_WINDOW_WORDS loop
         instruction(0, 8, 2, 9, 2);                -- MOVE @R8++, @R9++
      end loop;
      for i in 0 to 9 loop
         instruction(0, i, 0, 9, 2);                -- MOVE Ri, @R9++
      end loop;

      assert length < C_ROM_WORDS - 1 report "The program is too long" severity failure;
      rom <= program;

      wait for 1 us;
      wait until rising_edge(clk);
      rst <= '0';
      wait until halt_ref = '1' for 100 ms;
      assert halt_ref = '1' report "The CPU with the RAM does not reach the end" severity failure;
      wait until halt_dut = '1' for 20 ms;
      if halt_dut /= '1' then
         hang := 1;
      end if;
      wait for 1 us;

      for i in ram_ref'range loop
         if ram_dut(i) /= ram_ref(i) or is_x(ram_ref(i)) then
            errors := errors + 1;
         end if;
      end loop;
      report "COUNTERS hang=" & to_string(hang) & " instructions=" & to_string(G_INSTRUCTIONS) &
             " different=" & to_string(errors) & " resets=" & to_string(resets);
      if hang + errors = 0 then
         report "tb_qnice2hyperram_cpu: ok";
      else
         report "tb_qnice2hyperram_cpu: failed";
      end if;
      std.env.finish;
   end process main_proc;

end architecture simulation;
