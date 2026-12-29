----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Test of the image events and the block count registers of vdrives.vhd
--
-- This framework is based on the MiSTer project
-- Powered by MiSTer2MEGA65
-- MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library std;
use std.env.all;

use work.vdrives_pkg.all;

entity vdrives_test is
end entity vdrives_test;

architecture test of vdrives_test is
   constant C_VDNUM : natural := 2;
   constant C_MAX_BLKSZ : natural := 7;
   type natural_array is array(natural range <>) of natural;

   signal clk_qnice  : std_logic := '0';
   signal clk_core   : std_logic := '0';
   signal reset_core : std_logic := '1';

   signal img_mounted        : std_logic_vector(C_VDNUM - 1 downto 0);
   signal img_readonly       : std_logic;
   signal img_size           : std_logic_vector(31 downto 0);
   signal img_type           : std_logic_vector(1 downto 0);
   signal drive_mounted      : std_logic_vector(C_VDNUM - 1 downto 0);
   signal img_mounted_toggle : std_logic_vector(C_VDNUM - 1 downto 0);
   signal cache_dirty        : std_logic_vector(C_VDNUM - 1 downto 0);
   signal cache_flushing     : std_logic_vector(C_VDNUM - 1 downto 0);

   signal sd_lba      : vd_vec_array(C_VDNUM - 1 downto 0)(31 downto 0) := (others => (others => '0'));
   signal sd_blk_cnt  : vd_vec_array(C_VDNUM - 1 downto 0)(5 downto 0)  := (others => (others => '0'));
   signal sd_rd       : vd_std_array(C_VDNUM - 1 downto 0)              := (others => '0');
   signal sd_wr       : vd_std_array(C_VDNUM - 1 downto 0)              := (others => '0');
   signal sd_ack      : vd_std_array(C_VDNUM - 1 downto 0);
   signal sd_buff_addr : std_logic_vector(AW downto 0);
   signal sd_buff_dout : std_logic_vector(DW downto 0);
   signal sd_buff_din  : vd_vec_array(C_VDNUM - 1 downto 0)(DW downto 0) := (others => (others => '0'));
   signal sd_buff_wr   : std_logic;

   signal qnice_addr : std_logic_vector(27 downto 0) := (others => '0');
   signal qnice_din  : std_logic_vector(15 downto 0) := (others => '0');
   signal qnice_dout : std_logic_vector(15 downto 0);
   signal qnice_ce   : std_logic := '0';
   signal qnice_we   : std_logic := '0';

   signal img_mounted_toggle_d : std_logic_vector(C_VDNUM - 1 downto 0) := (others => '0');
   signal toggle_transitions   : natural_array(C_VDNUM - 1 downto 0) := (others => 0);

   -- Three kinds of drives that no reset stops: what they believe about their disk
   signal img_mounted_d : std_logic_vector(C_VDNUM - 1 downto 0) := (others => '0');
   signal disk_edge     : std_logic_vector(C_VDNUM - 1 downto 0) := (others => '0');
   signal disk_enable   : std_logic_vector(C_VDNUM - 1 downto 0) := (others => '0');
   signal disk_toggle   : std_logic_vector(C_VDNUM - 1 downto 0) := (others => '0');
   signal enable_cnt    : natural range 0 to 7 := 0;
   signal strobe_cycles : natural_array(C_VDNUM - 1 downto 0) := (others => 0);

   -- Block counts and QNICE data of the instances that differ in their block size
   signal blk_cnt  : vd_vec_array(C_VDNUM - 1 downto 0)(5 downto 0) := (others => (others => '0'));
   signal blk_dout : vd_vec_array(0 to C_MAX_BLKSZ)(15 downto 0);
begin
   clk_qnice <= not clk_qnice after 10 ns;
   clk_core  <= not clk_core after 35 ns;

   i_dut : entity work.vdrives
      generic map (
         VDNUM => C_VDNUM,
         BLKSZ => 2
      )
      port map (
         clk_qnice_i       => clk_qnice,
         clk_core_i        => clk_core,
         reset_core_i      => reset_core,
         img_mounted_o     => img_mounted,
         img_readonly_o    => img_readonly,
         img_size_o        => img_size,
         img_type_o        => img_type,
         drive_mounted_o   => drive_mounted,
         cache_dirty_o     => cache_dirty,
         cache_flushing_o  => cache_flushing,
         sd_lba_i          => sd_lba,
         sd_blk_cnt_i      => sd_blk_cnt,
         sd_rd_i           => sd_rd,
         sd_wr_i           => sd_wr,
         sd_ack_o          => sd_ack,
         sd_buff_addr_o    => sd_buff_addr,
         sd_buff_dout_o    => sd_buff_dout,
         sd_buff_din_i     => sd_buff_din,
         sd_buff_wr_o      => sd_buff_wr,
         qnice_addr_i      => qnice_addr,
         qnice_data_i      => qnice_din,
         qnice_data_o      => qnice_dout,
         qnice_ce_i        => qnice_ce,
         qnice_we_i        => qnice_we,
         img_mounted_toggle_o => img_mounted_toggle
      );

   -- One instance per block size, only to read the block count registers
   g_blksz : for blksz in 0 to C_MAX_BLKSZ generate
      i_dut_blksz : entity work.vdrives
         generic map (
            VDNUM => C_VDNUM,
            BLKSZ => blksz
         )
         port map (
            clk_qnice_i       => clk_qnice,
            clk_core_i        => clk_core,
            reset_core_i      => reset_core,
            img_mounted_o     => open,
            img_readonly_o    => open,
            img_size_o        => open,
            img_type_o        => open,
            drive_mounted_o   => open,
            cache_dirty_o     => open,
            cache_flushing_o  => open,
            sd_lba_i          => sd_lba,
            sd_blk_cnt_i      => blk_cnt,
            sd_rd_i           => sd_rd,
            sd_wr_i           => sd_wr,
            sd_ack_o          => open,
            sd_buff_addr_o    => open,
            sd_buff_dout_o    => open,
            sd_buff_din_i     => sd_buff_din,
            sd_buff_wr_o      => open,
            qnice_addr_i      => qnice_addr,
            qnice_data_i      => qnice_din,
            qnice_data_o      => blk_dout(blksz),
            qnice_ce_i        => qnice_ce,
            qnice_we_i        => qnice_we
         );
   end generate g_blksz;

   count_toggle_transitions : process(clk_core)
   begin
      if rising_edge(clk_core) then
         img_mounted_toggle_d <= img_mounted_toggle;
         for i in 0 to C_VDNUM - 1 loop
            if img_mounted_toggle(i) /= img_mounted_toggle_d(i) then
               toggle_transitions(i) <= toggle_transitions(i) + 1;
            end if;
         end loop;
      end if;
   end process count_toggle_transitions;

   -- disk_edge is a drive that looks for the rising edge of img_mounted_o. disk_enable
   -- is one that looks at the level, but only in every eighth clock cycle. disk_toggle
   -- follows img_mounted_toggle_o and takes the size when its bit changes.
   running_drives : process(clk_core)
   begin
      if rising_edge(clk_core) then
         img_mounted_d <= img_mounted;
         enable_cnt    <= (enable_cnt + 1) mod 8;
         for i in 0 to C_VDNUM - 1 loop
            if img_mounted(i) = '1' then
               strobe_cycles(i) <= strobe_cycles(i) + 1;
               if img_mounted_d(i) = '0' then
                  disk_edge(i) <= or img_size;
               end if;
               if enable_cnt = 0 then
                  disk_enable(i) <= or img_size;
               end if;
            end if;
            if img_mounted_toggle(i) /= img_mounted_toggle_d(i) then
               disk_toggle(i) <= or img_size;
            end if;
         end loop;
      end if;
   end process running_drives;

   stimulus : process
      procedure wait_core_cycles(constant cycles : in positive) is
      begin
         for cycle in 1 to cycles loop
            wait until rising_edge(clk_core);
         end loop;
         wait for 1 ns;
      end procedure wait_core_cycles;

      procedure qnice_write(
         constant address : in std_logic_vector(27 downto 0);
         constant data    : in std_logic_vector(15 downto 0)
      ) is
      begin
         qnice_addr <= address;
         qnice_din  <= data;
         qnice_ce   <= '1';
         qnice_we   <= '1';
         wait until falling_edge(clk_qnice);
         wait for 1 ns;
         qnice_ce <= '0';
         qnice_we <= '0';
      end procedure qnice_write;

      procedure set_image_size(constant size : in std_logic_vector(31 downto 0)) is
      begin
         qnice_write(x"0000002", size(15 downto 0));
         qnice_write(x"0000003", size(31 downto 16));
         wait_core_cycles(4);
      end procedure set_image_size;

      procedure image_event(
         constant drives           : in std_logic_vector(C_VDNUM - 1 downto 0);
         constant size             : in std_logic_vector(31 downto 0);
         constant high_core_cycles : in positive
      ) is
         variable mount_data : std_logic_vector(15 downto 0) := (others => '0');
      begin
         set_image_size(size);
         mount_data(C_VDNUM - 1 downto 0) := drives;
         qnice_write(x"0000000", mount_data);
         wait_core_cycles(high_core_cycles);
         qnice_write(x"0000000", x"0000");
         wait_core_cycles(5);
      end procedure image_event;

      procedure check_state(
         constant expected_mounted : in std_logic_vector(C_VDNUM - 1 downto 0);
         constant expected_toggle  : in std_logic_vector(C_VDNUM - 1 downto 0);
         constant expected_count_0 : in natural;
         constant expected_count_1 : in natural;
         constant test_name        : in string
      ) is
      begin
         assert drive_mounted = expected_mounted
            report test_name & ": mounted state is " & to_hstring(drive_mounted) &
                   ", expected " & to_hstring(expected_mounted)
            severity failure;
         assert img_mounted_toggle = expected_toggle
            report test_name & ": event toggle is " & to_hstring(img_mounted_toggle) &
                   ", expected " & to_hstring(expected_toggle)
            severity failure;
         assert toggle_transitions(0) = expected_count_0
            report test_name & ": drive 0 transition count is " &
                   integer'image(toggle_transitions(0)) & ", expected " &
                   integer'image(expected_count_0)
            severity failure;
         assert toggle_transitions(1) = expected_count_1
            report test_name & ": drive 1 transition count is " &
                   integer'image(toggle_transitions(1)) & ", expected " &
                   integer'image(expected_count_1)
            severity failure;
      end procedure check_state;

      -- The drive asks for "blocks minus one" in 6 bits. QNICE reads the number of
      -- blocks (register 2 of the window of the drive) and of bytes (register 5).
      procedure check_block_counts is
         variable blocks : natural;
      begin
         for drive in 0 to C_VDNUM - 1 loop
            for encoded in 0 to 63 loop
               blk_cnt        <= (others => std_logic_vector(to_unsigned(63 - encoded, 6)));
               blk_cnt(drive) <= std_logic_vector(to_unsigned(encoded, 6));
               blocks         := encoded + 1;

               qnice_addr <= std_logic_vector(to_unsigned((drive + 1) * 4096 + 2, 28));
               wait for 1 ns;
               for blksz in 0 to C_MAX_BLKSZ loop
                  assert unsigned(blk_dout(blksz)) = blocks
                     report "block count: drive " & integer'image(drive) & " asks for " &
                            integer'image(blocks) & " blocks, QNICE reads 0x" & to_hstring(blk_dout(blksz))
                     severity failure;
               end loop;

               qnice_addr <= std_logic_vector(to_unsigned((drive + 1) * 4096 + 5, 28));
               wait for 1 ns;
               for blksz in 0 to C_MAX_BLKSZ loop
                  assert unsigned(blk_dout(blksz)) = (blocks * 2 ** (7 + blksz)) mod 65536
                     report "block count: " & integer'image(blocks) & " blocks of " &
                            integer'image(2 ** (7 + blksz)) & " bytes, QNICE reads 0x" &
                            to_hstring(blk_dout(blksz)) & " bytes"
                     severity failure;
               end loop;
            end loop;
         end loop;
      end procedure check_block_counts;

      variable strobe_before : natural;
      variable other_before  : natural;

      procedure check_disks(
         constant expected  : in std_logic_vector(C_VDNUM - 1 downto 0);
         constant test_name : in string
      ) is
      begin
         assert disk_edge = expected and disk_enable = expected and disk_toggle = expected
            report test_name & ": the drives believe " & to_hstring(disk_edge) & " (edge), " &
                   to_hstring(disk_enable) & " (level) and " & to_hstring(disk_toggle) &
                   " (toggle), expected " & to_hstring(expected)
            severity failure;
      end procedure check_disks;

      procedure reset_pulse(constant cycles : in positive) is
      begin
         reset_core <= '1';
         wait_core_cycles(cycles);
         reset_core <= '0';
      end procedure reset_pulse;

      -- Drive 0 has an image when the reset comes. Some cycles after the reset QNICE
      -- mounts a new image, into drive 0 or into drive 1.
      procedure mount_after_reset(constant drive : in natural; constant cycles : in positive) is
         constant C_NAME  : string := "mount into drive " & integer'image(drive) & ", " &
                                      integer'image(cycles) & " cycles after a reset";
         variable mounted : std_logic_vector(C_VDNUM - 1 downto 0) := (others => '0');
         variable toggles : std_logic_vector(C_VDNUM - 1 downto 0);
         variable counts  : natural_array(C_VDNUM - 1 downto 0);
      begin
         image_event("11", x"00000000", 20);
         image_event("01", x"00004000", 20);
         check_disks("01", C_NAME);
         toggles := img_mounted_toggle;
         counts  := toggle_transitions;
         reset_pulse(6);
         -- QNICE leaves its own reset a bit later, and what it writes before that is lost
         for i in 1 to 4 loop
            wait until falling_edge(clk_qnice);
         end loop;
         wait_core_cycles(cycles);
         mounted(drive) := '1';
         image_event(mounted, x"00006000", 20);
         wait_core_cycles(30);
         check_disks(mounted, C_NAME);

         -- Drive 0 changes twice when it gets its new image after the unmount
         if drive = 0 then
            assert drive_mounted = mounted and toggle_transitions(1) = counts(1) and
                   (toggle_transitions(0) = counts(0) + 1 or toggle_transitions(0) = counts(0) + 2)
               report C_NAME & ": wrong number of events"
               severity failure;
         else
            check_state(mounted, not toggles, counts(0) + 1, counts(1) + 1, C_NAME);
         end if;
      end procedure mount_after_reset;

      -- Drive 0 has an image when the reset comes. A second reset follows. The drive has
      -- to hear about it once and completely: before the second reset or after it.
      procedure second_reset(constant cycles : in positive) is
         constant C_NAME  : string := "second reset " & integer'image(cycles) & " cycles after the first one";
         variable toggles : std_logic_vector(C_VDNUM - 1 downto 0);
         variable count_0 : natural;
         variable count_1 : natural;
         variable strobe  : natural;
      begin
         image_event("11", x"00000000", 20);
         image_event("01", x"00004000", 20);
         toggles := img_mounted_toggle;
         count_0 := toggle_transitions(0);
         count_1 := toggle_transitions(1);
         strobe  := strobe_cycles(0);
         reset_pulse(6);
         wait_core_cycles(cycles);
         reset_core <= '1';
         wait_core_cycles(40);
         if toggle_transitions(0) = count_0 then
            strobe := strobe_cycles(0);
         end if;
         reset_core <= '0';
         wait_core_cycles(40);
         assert strobe_cycles(0) = strobe + 8
            report C_NAME & ": no complete unmount"
            severity failure;
         check_disks("00", C_NAME);
         check_state("00", toggles xor "01", count_0 + 1, count_1, C_NAME);
      end procedure second_reset;

      -- The reset comes while QNICE is mounting an image. Whether the image is mounted in
      -- the end or not: the drives have to believe the same as vdrives.vhd. Only when the
      -- reset is so short that the rest of the strobe comes after it, a drive that looks a
      -- few cycles later may miss the image: the reset has cleared the size in QNICE.
      procedure reset_during_mount(constant cycles, length : in positive) is
         constant C_NAME : string := "reset of " & integer'image(length) & " cycles, " &
                                     integer'image(cycles) & " cycles after the start of a mount";
      begin
         image_event("11", x"00000000", 20);
         set_image_size(x"00004000");
         qnice_write(x"0000000", x"0001");
         wait_core_cycles(cycles);
         reset_pulse(length);
         wait_core_cycles(20);
         qnice_write(x"0000000", x"0000");
         wait_core_cycles(40);
         assert disk_edge = drive_mounted and
                ((disk_enable or disk_toggle) and not drive_mounted) = "00" and
                (length < 10 or (disk_enable = drive_mounted and disk_toggle = drive_mounted))
            report C_NAME & ": the drives believe " & to_hstring(disk_edge) & " (edge), " &
                   to_hstring(disk_enable) & " (level) and " & to_hstring(disk_toggle) &
                   " (toggle), but vdrives.vhd says " & to_hstring(drive_mounted)
            severity failure;
      end procedure reset_during_mount;

      variable mount_data : std_logic_vector(15 downto 0) := (others => '0');
   begin
      check_block_counts;

      -- Allow both clock domains to observe reset.
      wait_core_cycles(6);
      check_state("00", "00", 0, 0, "reset");
      reset_core <= '0';
      wait_core_cycles(5);

      -- A one-cycle strobe must toggle exactly once.
      image_event("01", x"00002000", 1);
      check_state("01", "01", 1, 0, "single-cycle mount");

      -- An even-width strobe catches the naive implementation: toggling on every
      -- high cycle would cancel itself and leave the token unchanged.
      image_event("01", x"00004000", 8);
      check_state("01", "00", 2, 0, "eight-cycle replacement");

      -- Unmounts are image events too and must clear only the selected drive.
      image_event("01", x"00000000", 2);
      check_state("00", "01", 3, 0, "two-cycle unmount");

      -- Exercise both vector bits together with a deliberately long strobe.
      image_event("11", x"00006000", 17);
      check_state("11", "10", 4, 1, "simultaneous long mount");

      -- A single-drive unmount must leave the other drive untouched.
      image_event("10", x"00000000", 16);
      check_state("01", "00", 4, 2, "independent drive unmount");

      -- A reset unmounts drive 0, but the token has to stay as it is. The drive itself
      -- hears about it after the reset, and only this drive.
      strobe_before := strobe_cycles(0);
      other_before  := strobe_cycles(1);
      reset_core <= '1';
      wait_core_cycles(5);
      check_state("00", "00", 4, 2, "during a reset");
      reset_core <= '0';
      wait_core_cycles(30);
      check_state("00", "01", 5, 2, "after a reset");
      assert strobe_cycles(0) = strobe_before + 8 and strobe_cycles(1) = other_before
         report "after a reset: the unmount strobe is wrong"
         severity failure;
      check_disks("00", "after a reset");

      -- A reset without an image: nothing to tell
      reset_pulse(5);
      wait_core_cycles(30);
      check_state("00", "01", 5, 2, "reset without an image");
      assert strobe_cycles(0) = strobe_before + 8 and strobe_cycles(1) = other_before
         report "reset without an image: there is an unmount strobe"
         severity failure;

      -- Rewriting a high mount bit without a low interval is still one edge.
      set_image_size(x"00008000");
      mount_data(0) := '1';
      qnice_write(x"0000000", mount_data);
      wait_core_cycles(3);
      qnice_write(x"0000000", mount_data);
      wait_core_cycles(8);
      qnice_write(x"0000000", x"0000");
      wait_core_cycles(5);
      check_state("01", "00", 6, 2, "repeated high level");

      -- Long idle time must not create another event.
      wait_core_cycles(20);
      check_state("01", "00", 6, 2, "idle stability");

      -- A reset of one cycle, both drives have an image: two events per drive
      image_event("11", x"00004000", 20);
      check_state("11", "11", 7, 3, "both drives");
      check_disks("11", "both drives");
      reset_pulse(1);
      wait_core_cycles(30);
      check_state("00", "00", 8, 4, "short reset");
      check_disks("00", "short reset");

      -- Everything that can come while the unmount strobe waits or runs
      for cycles in 1 to 40 loop
         mount_after_reset(0, cycles);
         mount_after_reset(1, cycles);
         second_reset(cycles);
      end loop;
      for cycles in 1 to 20 loop
         reset_during_mount(cycles, 1);
         reset_during_mount(cycles, 2);
         reset_during_mount(cycles, 30);
      end loop;

      report "vdrives_test: PASS" severity note;
      finish;
   end process stimulus;
end architecture test;

-- Prove that pre-existing named and positional port maps can omit the new trailing output.
library ieee;
use ieee.std_logic_1164.all;

use work.vdrives_pkg.all;

entity vdrives_legacy_port_test is
end entity vdrives_legacy_port_test;

architecture test of vdrives_legacy_port_test is
   signal sd_lba     : vd_vec_array(0 downto 0)(31 downto 0) := (others => (others => '0'));
   signal sd_blk_cnt : vd_vec_array(0 downto 0)(5 downto 0)  := (others => (others => '0'));
   signal sd_rd      : vd_std_array(0 downto 0)              := (others => '0');
   signal sd_wr      : vd_std_array(0 downto 0)              := (others => '0');
   signal sd_buff_din : vd_vec_array(0 downto 0)(DW downto 0) := (others => (others => '0'));
begin
   i_dut : entity work.vdrives
      generic map (
         VDNUM => 1
      )
      port map (
         clk_qnice_i      => '0',
         clk_core_i       => '0',
         reset_core_i     => '1',
         img_mounted_o    => open,
         img_readonly_o   => open,
         img_size_o       => open,
         img_type_o       => open,
         drive_mounted_o  => open,
         cache_dirty_o    => open,
         cache_flushing_o => open,
         sd_lba_i         => sd_lba,
         sd_blk_cnt_i     => sd_blk_cnt,
         sd_rd_i          => sd_rd,
         sd_wr_i          => sd_wr,
         sd_ack_o         => open,
         sd_buff_addr_o   => open,
         sd_buff_dout_o   => open,
         sd_buff_din_i    => sd_buff_din,
         sd_buff_wr_o     => open,
         qnice_addr_i     => (others => '0'),
         qnice_data_i     => (others => '0'),
         qnice_data_o     => open,
         qnice_ce_i       => '0',
         qnice_we_i       => '0'
      );

   i_dut_positional : entity work.vdrives
      generic map (
         1,
         2
      )
      port map (
         '0',
         '0',
         '1',
         open,
         open,
         open,
         open,
         open,
         open,
         open,
         sd_lba,
         sd_blk_cnt,
         sd_rd,
         sd_wr,
         open,
         open,
         open,
         sd_buff_din,
         open,
         (others => '0'),
         (others => '0'),
         open,
         '0',
         '0'
      );
end architecture test;
