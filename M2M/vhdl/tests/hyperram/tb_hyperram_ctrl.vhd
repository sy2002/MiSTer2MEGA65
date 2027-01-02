----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench of hyperram_ctrl.vhd with a model of the HyperRAM chip
--
-- 1. Write bursts of four words, each word with its own byte enables, in all
--    combinations. The chip gets a write mask with every word: it has to belong to
--    this word and not to the one before it.
-- 2. Random reads and writes: single words and bursts, random byte enables, pauses
--    inside of the bursts, both latencies of the chip.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.avm_test_pkg.all;

entity tb_hyperram_ctrl is
   generic (
      G_REQUESTS : positive := 20000;
      G_SEED     : positive := 1
   );
end entity tb_hyperram_ctrl;

architecture simulation of tb_hyperram_ctrl is

   type avm_t is record
      write      : std_logic;
      read       : std_logic;
      address    : std_logic_vector(31 downto 0);
      writedata  : std_logic_vector(15 downto 0);
      byteenable : std_logic_vector(1 downto 0);
      burstcount : std_logic_vector(7 downto 0);
   end record avm_t;

   constant C_IDLE : avm_t := ('0', '0', (others => '0'), (others => '0'), "00", X"00");

   signal clk            : std_logic := '0';
   signal rst            : std_logic := '1';
   signal random_rst     : std_logic := '1';       -- holds the master of part 2
   signal random_part    : boolean   := false;

   signal burst          : avm_t := C_IDLE;        -- part 1
   signal rnd            : avm_t;                  -- part 2
   signal avm            : avm_t;
   signal readdata       : std_logic_vector(15 downto 0);
   signal readdatavalid  : std_logic;
   signal waitrequest    : std_logic;

   signal hb_csn         : std_logic;
   signal hb_ck_ddr      : std_logic_vector(1 downto 0);
   signal hb_dq_in       : std_logic_vector(15 downto 0);
   signal hb_dq_out      : std_logic_vector(15 downto 0);
   signal hb_dq_oe       : std_logic;
   signal hb_dq_ie       : std_logic;
   signal hb_rwds_out    : std_logic_vector(1 downto 0);
   signal hb_rwds_oe     : std_logic;
   signal hb_rwds_in     : std_logic;
   signal hb_read        : std_logic;

   signal random_done    : boolean;
   signal random_errors  : natural;

begin

   clk <= not clk after 5 ns;
   rst <= '0' after 100 ns;

   avm <= rnd when random_part else burst;

   dut_inst : entity work.hyperram_ctrl
      generic map (
         G_LATENCY => 4
      )
      port map (
         clk_i               => clk,
         rst_i               => rst,
         avm_waitrequest_o   => waitrequest,
         avm_write_i         => avm.write,
         avm_read_i          => avm.read,
         avm_address_i       => avm.address,
         avm_writedata_i     => avm.writedata,
         avm_byteenable_i    => avm.byteenable,
         avm_burstcount_i    => avm.burstcount,
         avm_readdata_o      => readdata,
         avm_readdatavalid_o => readdatavalid,
         count_long_o        => open,
         count_short_o       => open,
         hb_rstn_o           => open,
         hb_csn_o            => hb_csn,
         hb_ck_ddr_o         => hb_ck_ddr,
         hb_dq_ddr_in_i      => hb_dq_in,
         hb_dq_ddr_out_o     => hb_dq_out,
         hb_dq_oe_o          => hb_dq_oe,
         hb_dq_ie_i          => hb_dq_ie,
         hb_rwds_ddr_out_o   => hb_rwds_out,
         hb_rwds_oe_o        => hb_rwds_oe,
         hb_rwds_in_i        => hb_rwds_in,
         hb_read_o           => hb_read
      ); -- dut_inst

   device_inst : entity work.hyperram_device
      generic map (
         G_WORDS => 4096,
         G_SEED  => G_SEED
      )
      port map (
         clk_i             => clk,
         hb_csn_i          => hb_csn,
         hb_ck_ddr_i       => hb_ck_ddr,
         hb_dq_ddr_in_o    => hb_dq_in,
         hb_dq_ddr_out_i   => hb_dq_out,
         hb_dq_oe_i        => hb_dq_oe,
         hb_dq_ie_o        => hb_dq_ie,
         hb_rwds_ddr_out_i => hb_rwds_out,
         hb_rwds_oe_i      => hb_rwds_oe,
         hb_rwds_in_o      => hb_rwds_in,
         hb_read_i         => hb_read
      ); -- device_inst

   -- Works above the addresses of part 1
   random_inst : entity work.avm_test_master
      generic map (
         G_ADDRESS_SIZE => 32,
         G_DATA_SIZE    => 16,
         G_BASE         => 2048,
         G_WORDS        => 200,
         G_MAX_BURST    => 16,
         G_REQUESTS     => G_REQUESTS,
         G_WRITE        => 50,
         G_BURST        => 60,
         G_PENDING      => 1,
         G_SEED         => G_SEED
      )
      port map (
         clk_i               => clk,
         rst_i               => random_rst,
         avm_waitrequest_i   => waitrequest,
         avm_write_o         => rnd.write,
         avm_read_o          => rnd.read,
         avm_address_o       => rnd.address,
         avm_writedata_o     => rnd.writedata,
         avm_byteenable_o    => rnd.byteenable,
         avm_burstcount_o    => rnd.burstcount,
         avm_readdata_i      => readdata,
         avm_readdatavalid_i => readdatavalid,
         done_o              => random_done,
         errors_o            => random_errors
      ); -- random_inst

   main_proc : process
      variable errors  : natural := 0;
      variable first   : natural;
      variable masks   : std_logic_vector(7 downto 0);
      variable data    : std_logic_vector(15 downto 0);

      -- The value of a word before the first write, and the one that the burst writes
      impure function before(address : natural) return std_logic_vector is
      begin
         return init_byte(2 * address + 1) & init_byte(2 * address);
      end function before;

      procedure accepted is
      begin
         for i in 1 to 200 loop
            wait until rising_edge(clk);
            if waitrequest = '0' then
               return;
            end if;
         end loop;
         report "The controller takes no command" severity failure;
      end procedure accepted;
   begin
      wait until rst = '0';
      wait until rising_edge(clk);

      -- The first command after a reset has to be the write of the configuration register,
      -- as in hyperram_config.vhd: the controller only becomes ready with it
      burst.write      <= '1';
      burst.address    <= X"80000800";
      burst.burstcount <= X"01";
      accepted;
      burst.write      <= '0';

      for combination in 0 to 255 loop
         masks   := std_logic_vector(to_unsigned(combination, 8));
         first   := 4 * combination;

         burst.write      <= '1';
         burst.address    <= std_logic_vector(to_unsigned(first, 32));
         burst.burstcount <= X"04";
         for i in 0 to 3 loop
            burst.writedata  <= not before(first + i);
            burst.byteenable <= masks(2 * i + 1 downto 2 * i);
            accepted;
         end loop;
         burst.write <= '0';

         burst.read <= '1';
         accepted;
         burst.read <= '0';
         for i in 0 to 3 loop
            wait until rising_edge(clk) and readdatavalid = '1' for 10 us;
            data := before(first + i);
            for b in 0 to 1 loop
               if masks(2 * i + b) = '1' then
                  data(8 * b + 7 downto 8 * b) := not data(8 * b + 7 downto 8 * b);
               end if;
            end loop;
            if readdata /= data then
               errors := errors + 1;
            end if;
         end loop;
      end loop;
      wait until rising_edge(clk);

      random_part <= true;
      random_rst  <= '0';
      wait until random_done;

      report "COUNTERS masks=" & to_string(errors) & " random=" & to_string(random_errors);
      if errors + random_errors = 0 then
         report "tb_hyperram_ctrl: ok";
      else
         report "tb_hyperram_ctrl: failed";
      end if;
      std.env.finish;
   end process main_proc;

end architecture simulation;
