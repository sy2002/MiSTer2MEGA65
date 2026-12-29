----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- The HyperRAM side of the benches of qnice2hyperram.vhd: everything behind avm_fifo
--
-- G_REAL = false: a memory with random timing. It is ready G_INIT_CLOCKS after a reset.
-- G_REAL = true:  the arbiter, the errata block, the configurator and the controller
--                 of the design with a model of the chip. A second master reads all
--                 the time, as the scaler does.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity bridge_memory is
   generic (
      G_REAL        : boolean;
      G_INIT_CLOCKS : natural;
      G_STALL       : natural;               -- percent, only for G_REAL = false
      G_SEED        : positive
   );
   port (
      clk_i               : in    std_logic;
      rst_i               : in    std_logic;
      avm_waitrequest_o   : out   std_logic;
      avm_write_i         : in    std_logic;
      avm_read_i          : in    std_logic;
      avm_address_i       : in    std_logic_vector(31 downto 0);
      avm_writedata_i     : in    std_logic_vector(15 downto 0);
      avm_byteenable_i    : in    std_logic_vector(1 downto 0);
      avm_burstcount_i    : in    std_logic_vector(7 downto 0);
      avm_readdata_o      : out   std_logic_vector(15 downto 0);
      avm_readdatavalid_o : out   std_logic
   );
end entity bridge_memory;

architecture simulation of bridge_memory is

begin

   model_gen : if not G_REAL generate

      signal rst       : std_logic := '1';
      signal init_left : natural   := G_INIT_CLOCKS;

   begin

      init_proc : process (clk_i)
      begin
         if rising_edge(clk_i) then
            if rst_i = '1' then
               init_left <= G_INIT_CLOCKS;
            elsif init_left > 0 then
               init_left <= init_left - 1;
            end if;
         end if;
      end process init_proc;

      rst <= '1' when rst_i = '1' or init_left > 0 else '0';

      memory_inst : entity work.avm_test_memory
         generic map (
            G_ADDRESS_SIZE => 32,
            G_DATA_SIZE    => 16,
            G_MEM_BYTES    => 8192,
            G_STALL        => G_STALL,
            G_MIN_LATENCY  => 2,
            G_MAX_LATENCY  => 9,
            G_SEED         => G_SEED
         )
         port map (
            clk_i               => clk_i,
            rst_i               => rst,
            avm_waitrequest_o   => avm_waitrequest_o,
            avm_write_i         => avm_write_i,
            avm_read_i          => avm_read_i,
            avm_address_i       => avm_address_i,
            avm_writedata_i     => avm_writedata_i,
            avm_byteenable_i    => avm_byteenable_i,
            avm_burstcount_i    => avm_burstcount_i,
            avm_readdata_o      => avm_readdata_o,
            avm_readdatavalid_o => avm_readdatavalid_o
         ); -- memory_inst

   end generate model_gen;

   real_gen : if G_REAL generate

      type avm_t is record
         write         : std_logic;
         read          : std_logic;
         address       : std_logic_vector(31 downto 0);
         writedata     : std_logic_vector(15 downto 0);
         byteenable    : std_logic_vector(1 downto 0);
         burstcount    : std_logic_vector(7 downto 0);
         readdata      : std_logic_vector(15 downto 0);
         readdatavalid : std_logic;
         waitrequest   : std_logic;
      end record avm_t;

      signal other, arb, errata, cfg : avm_t;

      signal other_left  : natural   := 0;   -- words that the other master still waits for
      signal other_pause : natural   := 0;

      signal hb_csn      : std_logic;
      signal hb_ck_ddr   : std_logic_vector(1 downto 0);
      signal hb_dq_in    : std_logic_vector(15 downto 0);
      signal hb_dq_out   : std_logic_vector(15 downto 0);
      signal hb_dq_oe    : std_logic;
      signal hb_dq_ie    : std_logic;
      signal hb_rwds_out : std_logic_vector(1 downto 0);
      signal hb_rwds_oe  : std_logic;
      signal hb_rwds_in  : std_logic;
      signal hb_read     : std_logic;

   begin

      -- The other master: bursts of 16 words with a short pause in between
      other_proc : process (clk_i)
      begin
         if rising_edge(clk_i) then
            if other.waitrequest = '0' and other.read = '1' then
               other.read <= '0';
               other_left <= 16;
            end if;
            if other.readdatavalid = '1' then
               other_left  <= other_left - 1;
               other_pause <= 5;
            end if;
            if other_left = 0 and other.read = '0' then
               if other_pause > 0 then
                  other_pause <= other_pause - 1;
               else
                  other.read <= '1';
               end if;
            end if;
            if rst_i = '1' then
               other.read  <= '0';
               other_left  <= 0;
               other_pause <= 5;
            end if;
         end if;
      end process other_proc;

      other.write      <= '0';
      other.address    <= X"00000F00";
      other.writedata  <= (others => '0');
      other.byteenable <= "11";
      other.burstcount <= X"10";

      arbiter_inst : entity work.avm_arbit
         generic map (
            G_PREFER_SWAP  => false,
            G_ADDRESS_SIZE => 32,
            G_DATA_SIZE    => 16
         )
         port map (
            clk_i                  => clk_i,
            rst_i                  => rst_i,
            s0_avm_write_i         => avm_write_i,
            s0_avm_read_i          => avm_read_i,
            s0_avm_address_i       => avm_address_i,
            s0_avm_writedata_i     => avm_writedata_i,
            s0_avm_byteenable_i    => avm_byteenable_i,
            s0_avm_burstcount_i    => avm_burstcount_i,
            s0_avm_readdata_o      => avm_readdata_o,
            s0_avm_readdatavalid_o => avm_readdatavalid_o,
            s0_avm_waitrequest_o   => avm_waitrequest_o,
            s1_avm_write_i         => other.write,
            s1_avm_read_i          => other.read,
            s1_avm_address_i       => other.address,
            s1_avm_writedata_i     => other.writedata,
            s1_avm_byteenable_i    => other.byteenable,
            s1_avm_burstcount_i    => other.burstcount,
            s1_avm_readdata_o      => other.readdata,
            s1_avm_readdatavalid_o => other.readdatavalid,
            s1_avm_waitrequest_o   => other.waitrequest,
            m_avm_write_o          => arb.write,
            m_avm_read_o           => arb.read,
            m_avm_address_o        => arb.address,
            m_avm_writedata_o      => arb.writedata,
            m_avm_byteenable_o     => arb.byteenable,
            m_avm_burstcount_o     => arb.burstcount,
            m_avm_readdata_i       => arb.readdata,
            m_avm_readdatavalid_i  => arb.readdatavalid,
            m_avm_waitrequest_i    => arb.waitrequest
         ); -- arbiter_inst

      errata_inst : entity work.hyperram_errata
         port map (
            clk_i                 => clk_i,
            rst_i                 => rst_i,
            s_avm_waitrequest_o   => arb.waitrequest,
            s_avm_write_i         => arb.write,
            s_avm_read_i          => arb.read,
            s_avm_address_i       => arb.address,
            s_avm_writedata_i     => arb.writedata,
            s_avm_byteenable_i    => arb.byteenable,
            s_avm_burstcount_i    => arb.burstcount,
            s_avm_readdata_o      => arb.readdata,
            s_avm_readdatavalid_o => arb.readdatavalid,
            m_avm_waitrequest_i   => errata.waitrequest,
            m_avm_write_o         => errata.write,
            m_avm_read_o          => errata.read,
            m_avm_address_o       => errata.address,
            m_avm_writedata_o     => errata.writedata,
            m_avm_byteenable_o    => errata.byteenable,
            m_avm_burstcount_o    => errata.burstcount,
            m_avm_readdata_i      => errata.readdata,
            m_avm_readdatavalid_i => errata.readdatavalid
         ); -- errata_inst

      config_inst : entity work.hyperram_config
         generic map (
            G_LATENCY => 4
         )
         port map (
            clk_i                 => clk_i,
            rst_i                 => rst_i,
            s_avm_waitrequest_o   => errata.waitrequest,
            s_avm_write_i         => errata.write,
            s_avm_read_i          => errata.read,
            s_avm_address_i       => errata.address,
            s_avm_writedata_i     => errata.writedata,
            s_avm_byteenable_i    => errata.byteenable,
            s_avm_burstcount_i    => errata.burstcount,
            s_avm_readdata_o      => errata.readdata,
            s_avm_readdatavalid_o => errata.readdatavalid,
            m_avm_waitrequest_i   => cfg.waitrequest,
            m_avm_write_o         => cfg.write,
            m_avm_read_o          => cfg.read,
            m_avm_address_o       => cfg.address,
            m_avm_writedata_o     => cfg.writedata,
            m_avm_byteenable_o    => cfg.byteenable,
            m_avm_burstcount_o    => cfg.burstcount,
            m_avm_readdata_i      => cfg.readdata,
            m_avm_readdatavalid_i => cfg.readdatavalid
         ); -- config_inst

      ctrl_inst : entity work.hyperram_ctrl
         generic map (
            G_LATENCY => 4
         )
         port map (
            clk_i               => clk_i,
            rst_i               => rst_i,
            avm_waitrequest_o   => cfg.waitrequest,
            avm_write_i         => cfg.write,
            avm_read_i          => cfg.read,
            avm_address_i       => cfg.address,
            avm_writedata_i     => cfg.writedata,
            avm_byteenable_i    => cfg.byteenable,
            avm_burstcount_i    => cfg.burstcount,
            avm_readdata_o      => cfg.readdata,
            avm_readdatavalid_o => cfg.readdatavalid,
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
         ); -- ctrl_inst

      device_inst : entity work.hyperram_device
         generic map (
            G_WORDS => 4096,
            G_SEED  => G_SEED
         )
         port map (
            clk_i             => clk_i,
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

   end generate real_gen;

end architecture simulation;
