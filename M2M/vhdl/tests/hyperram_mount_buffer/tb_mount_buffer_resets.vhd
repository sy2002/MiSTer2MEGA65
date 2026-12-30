----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench of hyperram_mount_buffer.vhd: a reset of the HyperRAM while QNICE copies
--
-- The Shell copies a disk image into the buffer, byte by byte, and the user presses the reset
-- button. The button resets the HyperRAM but not QNICE. The bench copies a small image again
-- and again, and the reset comes one clock cycle of the HyperRAM later each time, until it has
-- come at every phase of the copy. Afterwards the image has to be complete.
--
-- The controller of the HyperRAM is the real one (hyperram_ctrl.vhd behind hyperram_errata.vhd)
-- with the model of the chip from ../hyperram. hyperram_config.vhd is left out: it only waits
-- 150 us after each reset before it lets the first command pass.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_mount_buffer_resets is
   generic (
      G_BYTES  : positive := 12;    -- size of the image
      G_PAUSE  : positive := 17;    -- clock cycles of QNICE from one write to the next one
      G_LENGTH : positive := 60     -- of the reset, clock cycles of the HyperRAM
   );
end entity tb_mount_buffer_resets;

architecture simulation of tb_mount_buffer_resets is

   signal qnice_clk     : std_logic := '0';
   signal qnice_rst     : std_logic := '1';
   signal hr_clk        : std_logic := '0';
   signal hr_rst        : std_logic := '1';

   signal qnice_addr    : std_logic_vector(27 downto 0) := (others => '0');
   signal qnice_wdata   : std_logic_vector(15 downto 0) := (others => '0');
   signal qnice_rdata   : std_logic_vector(15 downto 0);
   signal qnice_ce      : std_logic := '0';
   signal qnice_we      : std_logic := '0';
   signal qnice_wait    : std_logic;

   type avm_t is record
      write, read, waitrequest, readdatavalid : std_logic;
      address                                 : std_logic_vector(31 downto 0);
      writedata, readdata                     : std_logic_vector(15 downto 0);
      byteenable                              : std_logic_vector(1 downto 0);
      burstcount                              : std_logic_vector(7 downto 0);
   end record avm_t;
   signal hr, ctrl      : avm_t;

   signal hb_csn        : std_logic;
   signal hb_ck_ddr     : std_logic_vector(1 downto 0);
   signal hb_dq_in      : std_logic_vector(15 downto 0);
   signal hb_dq_out     : std_logic_vector(15 downto 0);
   signal hb_dq_oe      : std_logic;
   signal hb_dq_ie      : std_logic;
   signal hb_rwds_out   : std_logic_vector(1 downto 0);
   signal hb_rwds_oe    : std_logic;
   signal hb_rwds_in    : std_logic;
   signal hb_read       : std_logic;

   signal button        : boolean := false;     -- each change starts a reset..
   signal phase         : natural := 0;         -- ..this many clock cycles later
   signal released      : boolean := false;     -- has the value of button after the reset

begin

   qnice_clk <= not qnice_clk after 10 ns;
   hr_clk    <= not hr_clk after 5 ns;
   qnice_rst <= '0' after 200 ns;

   dut_inst : entity work.hyperram_mount_buffer
      generic map (
         G_BASE_ADDRESS => 22X"000100"
      )
      port map (
         qnice_clk_i        => qnice_clk,
         qnice_rst_i        => qnice_rst,
         qnice_addr_i       => qnice_addr,
         qnice_data_i       => qnice_wdata,
         qnice_ce_i         => qnice_ce,
         qnice_we_i         => qnice_we,
         qnice_data_o       => qnice_rdata,
         qnice_wait_o       => qnice_wait,
         hr_clk_i           => hr_clk,
         hr_rst_i           => hr_rst,
         hr_write_o         => hr.write,
         hr_read_o          => hr.read,
         hr_address_o       => hr.address,
         hr_writedata_o     => hr.writedata,
         hr_byteenable_o    => hr.byteenable,
         hr_burstcount_o    => hr.burstcount,
         hr_readdata_i      => hr.readdata,
         hr_readdatavalid_i => hr.readdatavalid,
         hr_waitrequest_i   => hr.waitrequest
      ); -- dut_inst

   errata_inst : entity work.hyperram_errata
      port map (
         clk_i                 => hr_clk,
         rst_i                 => hr_rst,
         s_avm_waitrequest_o   => hr.waitrequest,
         s_avm_write_i         => hr.write,
         s_avm_read_i          => hr.read,
         s_avm_address_i       => hr.address,
         s_avm_writedata_i     => hr.writedata,
         s_avm_byteenable_i    => hr.byteenable,
         s_avm_burstcount_i    => hr.burstcount,
         s_avm_readdata_o      => hr.readdata,
         s_avm_readdatavalid_o => hr.readdatavalid,
         m_avm_waitrequest_i   => ctrl.waitrequest,
         m_avm_write_o         => ctrl.write,
         m_avm_read_o          => ctrl.read,
         m_avm_address_o       => ctrl.address,
         m_avm_writedata_o     => ctrl.writedata,
         m_avm_byteenable_o    => ctrl.byteenable,
         m_avm_burstcount_o    => ctrl.burstcount,
         m_avm_readdata_i      => ctrl.readdata,
         m_avm_readdatavalid_i => ctrl.readdatavalid
      ); -- errata_inst

   ctrl_inst : entity work.hyperram_ctrl
      generic map (
         G_LATENCY => 4
      )
      port map (
         clk_i               => hr_clk,
         rst_i               => hr_rst,
         avm_waitrequest_o   => ctrl.waitrequest,
         avm_write_i         => ctrl.write,
         avm_read_i          => ctrl.read,
         avm_address_i       => ctrl.address,
         avm_writedata_i     => ctrl.writedata,
         avm_byteenable_i    => ctrl.byteenable,
         avm_burstcount_i    => ctrl.burstcount,
         avm_readdata_o      => ctrl.readdata,
         avm_readdatavalid_o => ctrl.readdatavalid,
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
      port map (
         clk_i             => hr_clk,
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

   reset_proc : process
      variable pressed : boolean := false;
   begin
      hr_rst <= '1';
      wait for 200 ns;
      wait until rising_edge(hr_clk);
      hr_rst <= '0';
      loop
         wait until button /= pressed;
         pressed := button;
         for i in 1 to phase loop
            wait until rising_edge(hr_clk);
         end loop;
         wait until rising_edge(hr_clk);
         hr_rst <= '1';
         for i in 1 to G_LENGTH loop
            wait until rising_edge(hr_clk);
         end loop;
         hr_rst   <= '0';
         released <= pressed;
      end loop;
   end process reset_proc;

   main_proc : process
      -- The copy ends G_BYTES * G_PAUSE cycles of QNICE after its start
      constant C_PHASES : positive := 2 * G_BYTES * G_PAUSE + 60;
      variable wrong    : natural  := 0;
      variable failed   : natural  := 0;

      -- The images of two copies differ in every byte
      pure function content(copy, index : natural) return std_logic_vector is
      begin
         return std_logic_vector(to_unsigned((copy * 37 + index * 11 + 5) mod 256, 8));
      end function content;

      procedure access_byte(index : natural; write : std_logic; data : std_logic_vector(7 downto 0)) is
         variable cycles : natural := 0;
      begin
         qnice_addr  <= std_logic_vector(to_unsigned(index, 28));
         qnice_wdata <= X"00" & data;
         qnice_ce    <= '1';
         qnice_we    <= write;
         loop
            wait until rising_edge(qnice_clk);
            exit when qnice_wait = '0';
            cycles := cycles + 1;
            assert cycles < 200000 report "QNICE hangs" severity failure;
         end loop;
      end procedure access_byte;

      procedure idle(cycles : positive) is
      begin
         qnice_ce <= '0';
         qnice_we <= '0';
         for i in 1 to cycles loop
            wait until rising_edge(qnice_clk);
         end loop;
      end procedure idle;
   begin
      wait until qnice_rst = '0';
      wait for 1 us;
      wait until rising_edge(qnice_clk);

      for copy in 0 to C_PHASES - 1 loop
         phase  <= copy;
         button <= not button;
         for i in 0 to G_BYTES - 1 loop
            access_byte(i, '1', content(copy, i));
            idle(G_PAUSE - 1);
         end loop;
         if released /= button then
            wait until released = button;
         end if;
         wait for 1 us;
         wait until rising_edge(qnice_clk);
         wrong := 0;
         for i in 0 to G_BYTES - 1 loop
            access_byte(i, '0', X"00");
            if qnice_rdata /= X"00" & content(copy, i) then
               wrong := wrong + 1;
            end if;
            idle(3);
         end loop;
         if wrong /= 0 then
            failed := failed + 1;
            if failed < 5 then
               report "Reset " & to_string(copy) & " cycles after the start of the copy: " & to_string(wrong) &
                      " wrong bytes" severity warning;
            end if;
         end if;
      end loop;

      report "COUNTERS copies=" & to_string(C_PHASES) & " with wrong bytes=" & to_string(failed);
      assert failed = 0 report "tb_mount_buffer_resets: failed" severity failure;
      report "tb_mount_buffer_resets: ok";
      std.env.finish;
   end process main_proc;

end architecture simulation;
