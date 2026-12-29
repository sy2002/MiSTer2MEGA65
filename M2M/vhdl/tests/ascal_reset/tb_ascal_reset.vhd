----------------------------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: a reset in the middle of a write burst or a read request of the scaler
--
-- The scaler (ascal.vhd) shares the HyperRAM with the core and with QNICE. This bench builds the
-- whole way from the scaler to the memory with the real files, in the order of the framework:
--
--    ascal -> avm_decrease -> avm_arbit_general -> hyperram_errata -> hyperram_config
--          -> hyperram_ctrl -> a model of the HyperRAM device
--
-- Two readers share the arbiter with the scaler: QNICE (single words) and the core (bursts).
--
-- The bench waits until the scaler requests a write, lets a number of clocks pass, and presses the
-- reset button. It repeats this for G_OFFSETS different numbers of clocks, and then G_READS times
-- at a read request, which is much shorter. After every reset:
--
--    * each write burst that starts on the way to the memory gets all its words ("cut" counts the
--      bursts that do not)
--    * each reader gets the answer to each read ("lost" counts the reads without an answer) and the
--      data belongs to the address ("wrong")
--    * the scaler requests nothing and writes nothing into its line buffer while it is in reset
--      ("phantom", "linebuf")
--    * the HDMI picture comes back ("dark" counts the resets after which it does not; checked for
--      one reset in G_PICTURE_EVERY)
--
-- The last line of the output holds all counters. run.sh judges them.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_ascal_reset is
   generic (
      G_OFFSETS       : natural  := 128;   -- resets at clock 0 to G_OFFSETS-1 of a write request
      G_READS         : natural  := 32;    -- resets at clock 0 to 3 of a read request
      G_PICTURE_EVERY : positive := 32     -- check the picture after one reset in this many
   );
end entity tb_ascal_reset;

architecture simulation of tb_ascal_reset is

   constant C_HR_PERIOD    : time := 10 ns;           -- HyperRAM clock
   constant C_VIDEO_PERIOD : time := 40 ns;           -- pixel clock of the core
   constant C_HDMI_PERIOD  : time := 37 ns;           -- pixel clock of the output

   -- A small picture: three bursts per line
   constant C_DX           : natural := 128;
   constant C_DY           : natural := 24;
   constant C_HTOTAL       : natural := 160;
   constant C_VTOTAL       : natural := 32;

   -- The output shows it in its original size with a black border
   constant C_OUT_HMIN     : natural := 16;
   constant C_OUT_VMIN     : natural := 3;
   constant C_OUT_HDISP    : natural := 160;
   constant C_OUT_VDISP    : natural := 30;

   -- A read without an answer after this many clocks is lost. A burst whose next word does not
   -- come for C_CUT_CLOCKS clocks, although the memory is ready for it, is cut.
   constant C_LOST_CLOCKS  : natural := 2000;
   constant C_CUT_CLOCKS   : natural := 100;
   constant C_PICTURE_TIME : time := 1500 us;         -- the picture has to be back by then

   -- Addresses of the two readers (16-bit words), outside of the frame buffer
   type addr_vector_t  is array (natural range <>) of unsigned(31 downto 0);
   type burst_vector_t is array (natural range <>) of natural;
   constant C_READER_BASE  : addr_vector_t(0 to 1)  := (x"00300000", x"00200000");
   constant C_READER_BURST : burst_vector_t(0 to 1) := (1, 16);

   signal running     : boolean   := true;
   signal hr_clk      : std_logic := '1';
   signal video_clk   : std_logic := '1';
   signal hdmi_clk    : std_logic := '1';
   signal hr_rst      : std_logic := '1';               -- reset of the memory chain and the readers
   signal scaler_rst  : std_logic := '1';               -- reset of the scaler, the same except in recover
   signal reset_na    : std_logic;

   signal video_r, video_g, video_b    : unsigned(7 downto 0) := (others => '0');
   signal video_hs, video_vs, video_de : std_logic := '0';
   signal hdmi_r, hdmi_g, hdmi_b       : unsigned(7 downto 0);
   signal hdmi_vs, hdmi_de             : std_logic;

   -- Scaler to avm_decrease
   signal wide_write, wide_read, wide_readdatavalid, wide_waitrequest : std_logic;
   signal wide_address                    : std_logic_vector(18 downto 0);
   signal wide_writedata, wide_readdata   : std_logic_vector(127 downto 0);
   signal wide_byteenable                 : std_logic_vector(15 downto 0);
   signal wide_burstcount                 : std_logic_vector(7 downto 0);

   -- The request at which the bench presses reset
   signal at_read : boolean := false;
   signal request : std_logic;

   -- The three users of the arbiter: 2 = scaler, 1 = core, 0 = QNICE
   signal s_write         : std_logic_vector(2 downto 0) := "000";
   signal s_read          : std_logic_vector(2 downto 0) := "000";
   signal s_address       : std_logic_vector(3*32-1 downto 0) := (others => '0');
   signal s_writedata     : std_logic_vector(3*16-1 downto 0) := (others => '0');
   signal s_byteenable    : std_logic_vector(3*2-1 downto 0)  := (others => '1');
   signal s_burstcount    : std_logic_vector(3*8-1 downto 0)  := (others => '0');
   signal s_readdata      : std_logic_vector(3*16-1 downto 0);
   signal s_readdatavalid : std_logic_vector(2 downto 0);
   signal s_waitrequest   : std_logic_vector(2 downto 0);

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
   signal hr, errata, cfg : avm_t;

   signal hb_csn, hb_dq_oe, hb_dq_ie, hb_rwds_oe, hb_read : std_logic;
   signal hb_ck_ddr, hb_rwds_out                          : std_logic_vector(1 downto 0);
   signal hb_dq_in, hb_dq_out                             : std_logic_vector(15 downto 0);

   -- What the checkers found since the last reset
   signal cut         : boolean := false;
   signal phantom     : boolean := false;
   signal linebuf     : boolean := false;
   type boolean_vector_t is array (natural range <>) of boolean;
   signal lost        : boolean_vector_t(0 to 1) := (others => false);
   signal wrong       : boolean_vector_t(0 to 1) := (others => false);
   signal reads_done  : burst_vector_t(0 to 1)   := (others => 0);
   signal bursts_done : natural := 0;                 -- complete write bursts since the start
   signal pictures    : natural := 0;                 -- correct pictures since the start

   function pattern(address : unsigned) return std_logic_vector is
   begin
      return std_logic_vector(address(15 downto 0) xor resize(address(21 downto 16), 16) xor x"5A5A");
   end function pattern;

   function to_sl(b : boolean) return std_logic is
   begin
      if b then
         return '1';
      end if;
      return '0';
   end function to_sl;

begin

   hr_clk    <= not hr_clk    after C_HR_PERIOD/2    when running;
   video_clk <= not video_clk after C_VIDEO_PERIOD/2 when running;
   hdmi_clk  <= not hdmi_clk  after C_HDMI_PERIOD/2  when running;

   reset_na  <= not scaler_rst;
   request   <= wide_read when at_read else wide_write;

   -------------------------------------------------------------------------------------------------
   -- Picture of the core: red = column, green = line, blue = both
   -------------------------------------------------------------------------------------------------

   video_proc : process (video_clk)
      variable x : natural range 0 to C_HTOTAL-1 := 0;
      variable y : natural range 0 to C_VTOTAL-1 := C_DY;
   begin
      if rising_edge(video_clk) then
         if x < C_HTOTAL-1 then
            x := x + 1;
         else
            x := 0;
            y := (y + 1) mod C_VTOTAL;
         end if;
         video_r  <= to_unsigned(x + 1, 8);
         video_g  <= to_unsigned(y + 1, 8);
         video_b  <= to_unsigned(x + 1, 8) xor to_unsigned(8*y, 8);
         video_de <= to_sl(x < C_DX and y < C_DY);
         video_hs <= to_sl(x >= C_DX+8 and x < C_DX+20);
         video_vs <= to_sl(y >= C_DY+3 and y < C_DY+5);
      end if;
   end process video_proc;

   -------------------------------------------------------------------------------------------------
   -- The scaler, configured as in digital_pipeline.vhd
   -------------------------------------------------------------------------------------------------

   ascal_inst : entity work.ascal
      generic map (
         MASK         => x"ff",
         RAMBASE      => (others => '0'),
         RAMSIZE      => to_unsigned(2**14, 32),
         INTER        => false,
         HEADER       => false,
         DOWNSCALE    => false,
         DOWNSCALE_NN => true,
         BYTESWAP     => true,
         ADAPTIVE     => true,
         PALETTE      => false,
         PALETTE2     => false,
         FRAC         => 6,
         OHRES        => 2048,
         IHRES        => 1024,
         N_DW         => 128,
         N_AW         => 19,
         N_BURST      => 128
      )
      port map (
         i_r               => video_r,
         i_g               => video_g,
         i_b               => video_b,
         i_hs              => video_hs,
         i_vs              => video_vs,
         i_fl              => '0',
         i_de              => video_de,
         i_ce              => '1',
         i_clk             => video_clk,
         o_r               => hdmi_r,
         o_g               => hdmi_g,
         o_b               => hdmi_b,
         o_hs              => open,
         o_vs              => hdmi_vs,
         o_de              => hdmi_de,
         o_vbl             => open,
         o_brd             => open,
         o_ce              => '1',
         o_clk             => hdmi_clk,
         o_lltune          => open,
         i_hdmax           => open,
         i_vdmax           => open,
         mode              => "00000",
         htotal            => 200,
         hsstart           => 168,
         hsend             => 184,
         hdisp             => C_OUT_HDISP,
         hmin              => C_OUT_HMIN,
         hmax              => C_OUT_HMIN + C_DX - 1,
         vtotal            => 40,
         vsstart           => 32,
         vsend             => 35,
         vdisp             => C_OUT_VDISP,
         vmin              => C_OUT_VMIN,
         vmax              => C_OUT_VMIN + C_DY - 1,
         format            => "01",
         poly_clk          => '0',
         poly_dw           => (others => '0'),
         poly_a            => (others => '0'),
         poly_wr           => '0',
         avl_clk           => hr_clk,
         avl_waitrequest   => wide_waitrequest,
         avl_readdata      => wide_readdata,
         avl_readdatavalid => wide_readdatavalid,
         avl_burstcount    => wide_burstcount,
         avl_writedata     => wide_writedata,
         avl_address       => wide_address,
         avl_write         => wide_write,
         avl_read          => wide_read,
         avl_byteenable    => wide_byteenable,
         reset_na          => reset_na
      ); -- ascal_inst

   avm_decrease_inst : entity work.avm_decrease
      generic map (
         G_SLAVE_ADDRESS_SIZE  => 19,
         G_SLAVE_DATA_SIZE     => 128,
         G_MASTER_ADDRESS_SIZE => 22,
         G_MASTER_DATA_SIZE    => 16
      )
      port map (
         clk_i                 => hr_clk,
         rst_i                 => hr_rst,
         s_avm_write_i         => wide_write,
         s_avm_read_i          => wide_read,
         s_avm_address_i       => wide_address,
         s_avm_writedata_i     => wide_writedata,
         s_avm_byteenable_i    => wide_byteenable,
         s_avm_burstcount_i    => wide_burstcount,
         s_avm_readdata_o      => wide_readdata,
         s_avm_readdatavalid_o => wide_readdatavalid,
         s_avm_waitrequest_o   => wide_waitrequest,
         m_avm_write_o         => s_write(2),
         m_avm_read_o          => s_read(2),
         m_avm_address_o       => s_address(2*32+21 downto 2*32),
         m_avm_writedata_o     => s_writedata(3*16-1 downto 2*16),
         m_avm_byteenable_o    => s_byteenable(3*2-1 downto 2*2),
         m_avm_burstcount_o    => s_burstcount(3*8-1 downto 2*8),
         m_avm_readdata_i      => s_readdata(3*16-1 downto 2*16),
         m_avm_readdatavalid_i => s_readdatavalid(2),
         m_avm_waitrequest_i   => s_waitrequest(2)
      ); -- avm_decrease_inst

   avm_arbit_general_inst : entity work.avm_arbit_general
      generic map (
         G_NUM_SLAVES   => 3,
         G_ADDRESS_SIZE => 32,
         G_DATA_SIZE    => 16
      )
      port map (
         clk_i                 => hr_clk,
         rst_i                 => hr_rst,
         s_avm_write_i         => s_write,
         s_avm_read_i          => s_read,
         s_avm_address_i       => s_address,
         s_avm_writedata_i     => s_writedata,
         s_avm_byteenable_i    => s_byteenable,
         s_avm_burstcount_i    => s_burstcount,
         s_avm_readdata_o      => s_readdata,
         s_avm_readdatavalid_o => s_readdatavalid,
         s_avm_waitrequest_o   => s_waitrequest,
         m_avm_write_o         => hr.write,
         m_avm_read_o          => hr.read,
         m_avm_address_o       => hr.address,
         m_avm_writedata_o     => hr.writedata,
         m_avm_byteenable_o    => hr.byteenable,
         m_avm_burstcount_o    => hr.burstcount,
         m_avm_readdata_i      => hr.readdata,
         m_avm_readdatavalid_i => hr.readdatavalid,
         m_avm_waitrequest_i   => hr.waitrequest
      ); -- avm_arbit_general_inst

   -------------------------------------------------------------------------------------------------
   -- The HyperRAM controller without its input and output registers, as in hyperram.vhd
   -------------------------------------------------------------------------------------------------

   hyperram_errata_inst : entity work.hyperram_errata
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
         m_avm_waitrequest_i   => errata.waitrequest,
         m_avm_write_o         => errata.write,
         m_avm_read_o          => errata.read,
         m_avm_address_o       => errata.address,
         m_avm_writedata_o     => errata.writedata,
         m_avm_byteenable_o    => errata.byteenable,
         m_avm_burstcount_o    => errata.burstcount,
         m_avm_readdata_i      => errata.readdata,
         m_avm_readdatavalid_i => errata.readdatavalid
      ); -- hyperram_errata_inst

   hyperram_config_inst : entity work.hyperram_config
      generic map (
         G_LATENCY => 4
      )
      port map (
         clk_i                 => hr_clk,
         rst_i                 => hr_rst,
         s_avm_write_i         => errata.write,
         s_avm_read_i          => errata.read,
         s_avm_address_i       => errata.address,
         s_avm_writedata_i     => errata.writedata,
         s_avm_byteenable_i    => errata.byteenable,
         s_avm_burstcount_i    => errata.burstcount,
         s_avm_readdata_o      => errata.readdata,
         s_avm_readdatavalid_o => errata.readdatavalid,
         s_avm_waitrequest_o   => errata.waitrequest,
         m_avm_write_o         => cfg.write,
         m_avm_read_o          => cfg.read,
         m_avm_address_o       => cfg.address,
         m_avm_writedata_o     => cfg.writedata,
         m_avm_byteenable_o    => cfg.byteenable,
         m_avm_burstcount_o    => cfg.burstcount,
         m_avm_readdata_i      => cfg.readdata,
         m_avm_readdatavalid_i => cfg.readdatavalid,
         m_avm_waitrequest_i   => cfg.waitrequest
      ); -- hyperram_config_inst

   hyperram_ctrl_inst : entity work.hyperram_ctrl
      generic map (
         G_LATENCY => 4
      )
      port map (
         clk_i               => hr_clk,
         rst_i               => hr_rst,
         avm_write_i         => cfg.write,
         avm_read_i          => cfg.read,
         avm_address_i       => cfg.address,
         avm_writedata_i     => cfg.writedata,
         avm_byteenable_i    => cfg.byteenable,
         avm_burstcount_i    => cfg.burstcount,
         avm_readdata_o      => cfg.readdata,
         avm_readdatavalid_o => cfg.readdatavalid,
         avm_waitrequest_o   => cfg.waitrequest,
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
         hb_rwds_in_i        => '0',             -- the device never asks for the double latency
         hb_read_o           => hb_read
      ); -- hyperram_ctrl_inst

   -------------------------------------------------------------------------------------------------
   -- Model of the HyperRAM device
   --
   -- It decodes the bus and not the Avalon port, so it sees what the real device sees. The clock
   -- of the bus belongs to the word that the controller put out one clock earlier. The frame
   -- buffer is real memory; everything above it returns a pattern that depends on the address.
   -------------------------------------------------------------------------------------------------

   device_proc : process (hr_clk)
      type mem_t is array (0 to 2**13-1) of std_logic_vector(15 downto 0);
      variable mem     : mem_t := (others => (others => '0'));
      variable ca      : std_logic_vector(47 downto 0) := (others => '0');
      variable ca_left : natural range 0 to 3 := 3;
      variable address : unsigned(31 downto 0) := (others => '0');
      variable dq      : std_logic_vector(15 downto 0) := (others => '0');
      variable mask    : std_logic_vector(1 downto 0)  := "00";
      variable dq_oe   : std_logic := '0';
      variable rwds_oe : std_logic := '0';
      variable pipe    : std_logic_vector(2 downto 0) := "000";
   begin
      if rising_edge(hr_clk) then
         if hb_dq_ie = '1' then
            address := address + 1;
         end if;

         if hb_csn /= '0' then
            ca_left := 3;
         elsif hb_ck_ddr = "10" and dq_oe = '1' then
            if ca_left > 0 then
               ca      := ca(31 downto 0) & dq;
               ca_left := ca_left - 1;
               address := unsigned(ca(44 downto 16)) & unsigned(ca(2 downto 0));
            elsif rwds_oe = '1' and ca(47) = '0' and ca(46) = '0' then
               -- The first write comes before the first picture. The address counter of the scaler
               -- is still unknown then, where the hardware starts at 0.
               if is_x(std_logic_vector(address)) then
                  assert pictures = 0 report "The scaler writes to an unknown address" severity failure;
               else
                  assert address < mem'length
                     report "The scaler writes outside of its frame buffer" severity failure;
                  if mask(1) = '0' then
                     mem(to_integer(address))(15 downto 8) := dq(15 downto 8);
                  end if;
                  if mask(0) = '0' then
                     mem(to_integer(address))(7 downto 0)  := dq(7 downto 0);
                  end if;
               end if;
               address := address + 1;
            end if;
         end if;

         dq      := hb_dq_out;
         mask    := hb_rwds_out;
         dq_oe   := hb_dq_oe;
         rwds_oe := hb_rwds_oe;

         -- The first word arrives some clocks after the controller started to read
         pipe     := pipe(1 downto 0) & (hb_read and not hb_csn);
         hb_dq_ie <= pipe(2) and hb_read and not hb_csn;
         if address < mem'length then
            hb_dq_in <= mem(to_integer(address));
         else
            hb_dq_in <= pattern(address);
         end if;
      end if;
   end process device_proc;

   -------------------------------------------------------------------------------------------------
   -- The other two users of the memory
   -------------------------------------------------------------------------------------------------

   reader_gen : for i in 0 to 1 generate

      reader_proc : process
         variable address : unsigned(31 downto 0) := C_READER_BASE(i);

         -- One read. Gives up when the reset comes.
         procedure read_burst is
            variable clocks : natural := 0;
            variable words  : natural := 0;
         begin
            s_read(i)                              <= '1';
            s_address(32*i+31 downto 32*i)         <= std_logic_vector(address);
            s_burstcount(8*i+7 downto 8*i)         <= std_logic_vector(to_unsigned(C_READER_BURST(i), 8));
            while words < C_READER_BURST(i) loop
               wait until rising_edge(hr_clk);
               if hr_rst = '1' then
                  s_read(i) <= '0';
                  return;
               end if;
               if s_waitrequest(i) = '0' then
                  s_read(i) <= '0';
               end if;
               if s_readdatavalid(i) = '1' then
                  if s_readdata(16*i+15 downto 16*i) /= pattern(address + words) then
                     wrong(i) <= true;
                  end if;
                  words := words + 1;
               end if;
               clocks := clocks + 1;
               if clocks = C_LOST_CLOCKS then
                  lost(i) <= true;
                  -- Real hardware waits here forever. The next reset ends it.
                  s_read(i) <= '0';
                  wait until hr_rst = '1';
                  return;
               end if;
            end loop;
            reads_done(i) <= reads_done(i) + 1;
            address := C_READER_BASE(i) + (to_integer(address(9 downto 0)) + C_READER_BURST(i)) mod 1024;
         end procedure read_burst;

      begin
         if hr_rst = '1' then
            wait until rising_edge(hr_clk) and hr_rst = '0';
            lost(i)  <= false;
            wrong(i) <= false;
         end if;
         read_burst;
         for clocks in 1 to 100 + 100*i loop
            exit when hr_rst = '1';
            wait until rising_edge(hr_clk);
         end loop;
      end process reader_proc;

   end generate reader_gen;

   -------------------------------------------------------------------------------------------------
   -- Checker: write bursts of the scaler on the 16-bit side
   -------------------------------------------------------------------------------------------------

   burst_proc : process (hr_clk)
      variable left    : natural := 0;                -- words that are still to come
      variable waiting : natural := 0;
      variable address : std_logic_vector(31 downto 0) := (others => '0');
      variable was_rst : std_logic := '1';
   begin
      if rising_edge(hr_clk) then
         if hr_rst = '1' then
            left    := 0;
            waiting := 0;
         else
            if was_rst = '1' then
               cut <= false;
            end if;
            if s_write(2) = '1' and s_waitrequest(2) = '0' then
               waiting := 0;
               if left = 0 then
                  left    := to_integer(unsigned(s_burstcount(3*8-1 downto 2*8))) - 1;
                  address := s_address(3*32-1 downto 2*32);
               else
                  left := left - 1;
                  if s_address(3*32-1 downto 2*32) /= address then
                     cut <= true;                     -- words of another burst
                  end if;
               end if;
               if left = 0 then
                  bursts_done <= bursts_done + 1;
               end if;
            elsif left > 0 and s_write(2) = '0' then
               waiting := waiting + 1;
               if waiting = C_CUT_CLOCKS then
                  cut <= true;
               end if;
            end if;
         end if;
         was_rst := hr_rst;
      end if;
   end process burst_proc;

   -------------------------------------------------------------------------------------------------
   -- Checker: the scaler is silent while it is in reset
   -------------------------------------------------------------------------------------------------

   silent_proc : process (hr_clk)
      alias i_wr is << signal .tb_ascal_reset.ascal_inst.i_wr : std_logic >>;
      variable clocks : natural := 0;
      variable quiet  : boolean := false;             -- the scaler has been in reset once
   begin
      if rising_edge(hr_clk) then
         if hr_rst = '0' then
            if clocks > 0 then
               quiet := true;
            end if;
            clocks := 0;
         else
            if clocks = 0 then
               phantom <= false;
               linebuf <= false;
            end if;
            clocks := clocks + 1;
            if clocks > 2 and quiet then
               if wide_write /= '0' or wide_read /= '0' then
                  phantom <= true;
               end if;
               if i_wr /= '0' then
                  linebuf <= true;
               end if;
            end if;
         end if;
      end if;
   end process silent_proc;

   -------------------------------------------------------------------------------------------------
   -- Checker: the HDMI picture, pixel by pixel
   -------------------------------------------------------------------------------------------------

   picture_proc : process (hdmi_clk)
      variable x, y   : natural := 0;
      variable errors : natural := 1;                 -- the first picture is not complete
      variable last_vs, last_de : std_logic := '0';
      variable r, g, b : unsigned(7 downto 0);
   begin
      if rising_edge(hdmi_clk) then
         if hdmi_de = '1' then
            r := x"00";
            g := x"00";
            b := x"00";
            if x >= C_OUT_HMIN and x < C_OUT_HMIN + C_DX and y >= C_OUT_VMIN and y < C_OUT_VMIN + C_DY then
               r := to_unsigned(x - C_OUT_HMIN + 1, 8);
               g := to_unsigned(y - C_OUT_VMIN + 1, 8);
               b := r xor to_unsigned(8*(y - C_OUT_VMIN), 8);
            end if;
            if hdmi_r /= r or hdmi_g /= g or hdmi_b /= b then
               errors := errors + 1;
            end if;
            x := x + 1;
         elsif last_de = '1' then
            if x /= C_OUT_HDISP then
               errors := errors + 1;
            end if;
            x := 0;
            y := y + 1;
         end if;
         if hdmi_vs = '1' and last_vs = '0' then
            if errors = 0 and y = C_OUT_VDISP then
               pictures <= pictures + 1;
            end if;
            y      := 0;
            errors := 0;
         end if;
         last_vs := hdmi_vs;
         last_de := hdmi_de;
      end if;
   end process picture_proc;

   -------------------------------------------------------------------------------------------------
   -- The reset button
   -------------------------------------------------------------------------------------------------

   main_proc : process
      variable hits, inread, n_cut, n_lost, n_wrong, n_phantom, n_linebuf, n_dark, n_idle : natural := 0;
      variable bursts, seen    : natural;
      variable reads           : burst_vector_t(0 to 1);
      variable shown           : natural := 0;
      variable offset          : natural;

      procedure tell(offset : natural; what : string) is
      begin
         if shown < 12 then
            if at_read then
               report "reset at clock " & integer'image(offset) & " of a read: " & what;
            else
               report "reset at clock " & integer'image(offset) & " of a write: " & what;
            end if;
            shown := shown + 1;
         end if;
      end procedure tell;

      procedure count(found : boolean; counter : inout natural; offset : natural; what : string) is
      begin
         if found then
            counter := counter + 1;
            tell(offset, what);
         end if;
      end procedure count;

      -- Press the button as the framework does it: scaler and memory are reset together. The reset
      -- begins at any time and ends with a clock edge (xpm_cdc_async_rst).
      procedure press is
      begin
         wait for 3 ns;
         hr_rst     <= '1';
         scaler_rst <= '1';
         for clocks in 1 to 40 loop
            wait until rising_edge(hr_clk);
         end loop;
         hr_rst     <= '0';
         scaler_rst <= '0';
      end procedure press;

      -- With the defect the memory chain can hang for good. The scaler takes its request back only
      -- when it leaves its reset, so here it leaves it first.
      procedure recover is
      begin
         wait until rising_edge(hr_clk);
         hr_rst     <= '1';
         scaler_rst <= '1';
         for clocks in 1 to 40 loop
            wait until rising_edge(hr_clk);
         end loop;
         scaler_rst <= '0';
         for clocks in 1 to 10 loop
            wait until rising_edge(hr_clk);
         end loop;
         hr_rst     <= '0';
         wait for 5 us;
      end procedure recover;

   begin
      wait for 20*C_VIDEO_PERIOD;
      wait until rising_edge(hr_clk);
      hr_rst     <= '0';
      scaler_rst <= '0';
      wait until pictures > 0 for 5 ms;
      assert pictures > 0 and bursts_done > 0 and reads_done(0) > 0 and reads_done(1) > 0
         report "The bench does not work: no picture, no writes or no reads after the start"
         severity failure;

      for n in 0 to G_OFFSETS+G_READS-1 loop
         at_read <= n >= G_OFFSETS;
         offset  := n;
         if n >= G_OFFSETS then
            offset := (n - G_OFFSETS) mod 4;
         end if;
         wait until rising_edge(hr_clk);
         if request = '1' then
            wait until request = '0' for 100 us;
         end if;
         wait until request = '1' for 400 us;
         assert request = '1' report "The scaler does not access the memory any more" severity failure;
         for clocks in 1 to offset loop
            wait until rising_edge(hr_clk);
         end loop;
         if request = '1' then
            if at_read then
               inread := inread + 1;
            else
               hits := hits + 1;
            end if;
         end if;
         press;
         -- Now, because a simulator can stop at what the scaler makes of the answer to such a request
         count(phantom,            n_phantom, offset, "request during the reset");
         count(linebuf,            n_linebuf, offset, "line buffer written during the reset");
         bursts := bursts_done;
         reads  := reads_done;
         seen   := pictures;

         wait for (C_LOST_CLOCKS + 500) * C_HR_PERIOD;
         if at_read and bursts_done = bursts then
            wait until bursts_done /= bursts for 60 us;   -- between two pictures nothing is written
         end if;
         if n mod G_PICTURE_EVERY = G_PICTURE_EVERY/2 then
            -- Two pictures: the first one may have begun before the reset
            if pictures < seen + 2 then
               wait until pictures = seen + 2 for C_PICTURE_TIME;
            end if;
            count(pictures < seen + 2, n_dark, offset, "the picture does not come back");
         end if;

         count(cut,                n_cut,     offset, "write burst without all its words");
         count(lost(0),            n_lost,    offset, "QNICE waits forever for a word");
         count(lost(1),            n_lost,    offset, "the core waits forever for a burst");
         count(wrong(0) or wrong(1), n_wrong, offset, "wrong data");
         count(bursts_done = bursts or reads_done(0) = reads(0) or reads_done(1) = reads(1),
            n_idle, offset, "one of the three users got no access at all");
         if cut or lost(0) or lost(1) then
            recover;
         end if;
      end loop;

      report "COUNTERS resets=" & integer'image(G_OFFSETS + G_READS) &
         " hits="     & integer'image(hits)      &
         " inread="   & integer'image(inread)    &
         " phantom="  & integer'image(n_phantom) &
         " linebuf="  & integer'image(n_linebuf) &
         " cut="      & integer'image(n_cut)     &
         " lost="     & integer'image(n_lost)    &
         " wrong="    & integer'image(n_wrong)   &
         " idle="     & integer'image(n_idle)    &
         " dark="     & integer'image(n_dark);
      running <= false;
      wait;
   end process main_proc;

end architecture simulation;
