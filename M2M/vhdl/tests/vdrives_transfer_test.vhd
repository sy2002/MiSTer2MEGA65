----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Test of the block transfers and the write-back cache of vdrives.vhd
--
-- Two drives ask for blocks and write blocks, as the drives of MiSTer do. The process "stimulus"
-- plays the firmware: it uses the registers in the same order as HANDLE_DRV_RD and HANDLE_DRV_WR
-- in M2M/rom/shell.asm. Each transfer is checked byte by byte, and so is the drive that did not
-- ask. The second part checks when the cache is dirty and when it is time to flush it. The delay
-- until then is written before, during and after a reset, and each drive has another one. At the end
-- come blocks that belong to a disk image that is not there any more.
--
-- This framework is based on the MiSTer project
-- Powered by MiSTer2MEGA65
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

package vdrives_transfer_pkg is
   -- The buffers of both drives, for the process that is the RAM and for the stimulus
   type t_buffers is protected
      procedure put(drive, address, value : in natural);
      impure function get(drive, address : natural) return natural;
   end protected t_buffers;
end package vdrives_transfer_pkg;

package body vdrives_transfer_pkg is
   type t_buffers is protected body
      type t_bytes is array (natural range <>) of natural range 0 to 255;
      variable bytes : t_bytes(0 to 2 * 16384 - 1) := (others => 0);

      procedure put(drive, address, value : in natural) is
      begin
         bytes(drive * 16384 + address) := value;
      end procedure put;

      impure function get(drive, address : natural) return natural is
      begin
         return bytes(drive * 16384 + address);
      end function get;
   end protected body t_buffers;
end package body vdrives_transfer_pkg;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library std;
use std.env.all;

use work.vdrives_pkg.all;
use work.vdrives_transfer_pkg.all;

entity vdrives_transfer_test is
   generic (
      G_BLKSZ : natural := 2                 -- 1 = 256 bytes, 2 = 512 bytes
   );
end entity vdrives_transfer_test;

architecture test of vdrives_transfer_test is
   constant C_VDNUM      : natural := 2;
   constant C_BLOCK      : natural := 2 ** (7 + G_BLKSZ);
   constant C_BUFFER     : natural := 16384;
   constant C_IMAGE      : natural := 65536;
   constant C_CLK_PERIOD : time := 20 ns;
   constant C_MS         : time := 1 ms;     -- 50000 cycles, see QNICE_CLK_SPEED in globals_stub.vhd

   -- Registers of a drive
   constant C_LBA_L      : natural := 0;
   constant C_LBA_H      : natural := 1;
   constant C_BLOCKS     : natural := 2;
   constant C_BYTES_L    : natural := 3;
   constant C_BYTES_H    : natural := 4;
   constant C_SIZEB      : natural := 5;
   constant C_4K_WIN     : natural := 6;
   constant C_4K_OFFS    : natural := 7;
   constant C_RD         : natural := 8;
   constant C_WR         : natural := 9;
   constant C_ACK        : natural := 10;
   constant C_B_DIN      : natural := 11;
   constant C_DIRTY      : natural := 12;
   constant C_FLUSHING   : natural := 13;
   constant C_FL_START   : natural := 14;
   constant C_FL_DELAY   : natural := 15;

   signal clk_qnice      : std_logic := '0';
   signal clk_core       : std_logic := '0';
   signal reset_core     : std_logic := '1';

   signal cache_dirty    : std_logic_vector(C_VDNUM - 1 downto 0);
   signal cache_flushing : std_logic_vector(C_VDNUM - 1 downto 0);

   signal sd_lba         : vd_vec_array(C_VDNUM - 1 downto 0)(31 downto 0) := (others => (others => '0'));
   signal sd_blk_cnt     : vd_vec_array(C_VDNUM - 1 downto 0)(5 downto 0)  := (others => (others => '0'));
   signal sd_rd          : vd_std_array(C_VDNUM - 1 downto 0)              := (others => '0');
   signal sd_wr          : vd_std_array(C_VDNUM - 1 downto 0)              := (others => '0');
   signal sd_ack         : vd_std_array(C_VDNUM - 1 downto 0);
   signal sd_buff_addr   : std_logic_vector(AW downto 0);
   signal sd_buff_dout   : std_logic_vector(DW downto 0);
   signal sd_buff_din    : vd_vec_array(C_VDNUM - 1 downto 0)(DW downto 0) := (others => (others => '0'));
   signal sd_buff_wr     : std_logic;

   signal qnice_addr     : std_logic_vector(27 downto 0) := (others => '0');
   signal qnice_din      : std_logic_vector(15 downto 0) := (others => '0');
   signal qnice_dout     : std_logic_vector(15 downto 0);
   signal qnice_we       : std_logic := '0';

   -- The stimulus starts a request, and the drive takes it back when it sees the acknowledge
   signal start_rd       : std_logic_vector(C_VDNUM - 1 downto 0) := (others => '0');
   signal start_wr       : std_logic_vector(C_VDNUM - 1 downto 0) := (others => '0');

   type t_counts is array (0 to C_VDNUM - 1) of natural;
   signal bytes_received : t_counts := (others => 0);
   signal acks           : t_counts := (others => 0);

   shared variable buffers : t_buffers;
begin
   clk_qnice <= not clk_qnice after C_CLK_PERIOD / 2;
   clk_core  <= not clk_core after 15.873 ns;

   i_dut : entity work.vdrives
      generic map (
         VDNUM => C_VDNUM,
         BLKSZ => G_BLKSZ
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
         qnice_ce_i        => qnice_we,
         qnice_we_i        => qnice_we,
         img_mounted_toggle_o => open
      );

   -- What a drive of MiSTer does on its side: a buffer that takes a byte when its own acknowledge
   -- and the common write enable are high, and requests that end with the acknowledge
   g_drives : for i in 0 to C_VDNUM - 1 generate
      drive : process (clk_qnice)
         variable ack_d : std_logic := '0';
      begin
         if rising_edge(clk_qnice) then
            if sd_ack(i) = '1' and sd_buff_wr = '1' then
               buffers.put(i, to_integer(unsigned(sd_buff_addr)), to_integer(unsigned(sd_buff_dout)));
               bytes_received(i) <= bytes_received(i) + 1;
            end if;
            if not is_x(sd_buff_addr) then
               sd_buff_din(i) <= std_logic_vector(to_unsigned(buffers.get(i, to_integer(unsigned(sd_buff_addr))), 8));
            end if;

            if sd_ack(i) = '1' then
               sd_rd(i) <= '0';
               sd_wr(i) <= '0';
               if ack_d = '0' then
                  acks(i) <= acks(i) + 1;
               end if;
            end if;
            if start_rd(i) = '1' then
               sd_rd(i) <= '1';
            end if;
            if start_wr(i) = '1' then
               sd_wr(i) <= '1';
            end if;
            ack_d := sd_ack(i);
         end if;
      end process drive;
   end generate g_drives;

   stimulus : process
      type t_bytes is array (natural range <>) of natural range 0 to 255;
      variable disk     : t_bytes(0 to C_VDNUM * C_IMAGE - 1);    -- the disk images in the RAM of the firmware
      variable expected : t_bytes(0 to C_VDNUM * C_IMAGE - 1);    -- what has to be in them

      procedure check(constant condition : in boolean; constant text : in string) is
      begin
         assert condition report "vdrives_transfer_test: " & text severity failure;
      end procedure check;

      procedure wait_cycles(constant cycles : in positive) is
      begin
         for i in 1 to cycles loop
            wait until falling_edge(clk_qnice);
         end loop;
         wait for 1 ns;
      end procedure wait_cycles;

      procedure qnice_write(constant window, register_no, data : in natural) is
      begin
         qnice_addr <= std_logic_vector(to_unsigned(window * 4096 + register_no, 28));
         qnice_din  <= std_logic_vector(to_unsigned(data, 16));
         qnice_we   <= '1';
         wait_cycles(1);
         qnice_we   <= '0';
      end procedure qnice_write;

      procedure qnice_read(constant window, register_no : in natural; variable data : out natural) is
      begin
         qnice_addr <= std_logic_vector(to_unsigned(window * 4096 + register_no, 28));
         wait_cycles(1);
         check(not is_x(qnice_dout), "register " & integer'image(register_no) & " is undefined");
         data := to_integer(unsigned(qnice_dout));
      end procedure qnice_read;

      procedure check_register(constant drive, register_no, value : in natural; constant text : in string) is
         variable data : natural;
      begin
         qnice_read(drive + 1, register_no, data);
         check(data = value, text & ": register " & integer'image(register_no) & " of drive " & integer'image(drive) &
               " is " & integer'image(data) & ", expected " & integer'image(value));
      end procedure check_register;

      -- The firmware looks after both drives once
      procedure firmware is
         variable request, bytes, window, offset, value : natural;
      begin
         for drive in 0 to C_VDNUM - 1 loop
            qnice_read(drive + 1, C_RD, request);
            if request = 1 then
               qnice_read(drive + 1, C_SIZEB, bytes);
               qnice_read(drive + 1, C_4K_WIN, window);
               qnice_read(drive + 1, C_4K_OFFS, offset);
               qnice_write(drive + 1, C_ACK, 1);
               for i in 0 to bytes - 1 loop
                  qnice_write(0, 5, i);
                  qnice_write(0, 6, disk(drive * C_IMAGE + window * 4096 + offset + i));
                  qnice_write(0, 7, 1);
                  qnice_write(0, 7, 0);
               end loop;
               qnice_write(drive + 1, C_ACK, 0);
            end if;

            qnice_read(drive + 1, C_WR, request);
            if request = 1 then
               qnice_read(drive + 1, C_SIZEB, bytes);
               qnice_read(drive + 1, C_4K_WIN, window);
               qnice_read(drive + 1, C_4K_OFFS, offset);
               for i in 0 to bytes - 1 loop
                  qnice_write(0, 5, i);
                  qnice_read(drive + 1, C_B_DIN, value);
                  disk(drive * C_IMAGE + window * 4096 + offset + i) := value;
               end loop;
               qnice_write(drive + 1, C_ACK, 1);
               wait_cycles(20);                 -- the time that the firmware needs in between
               qnice_write(drive + 1, C_ACK, 0);
            end if;
         end loop;
      end procedure firmware;

      -- Something else in each byte of the buffers, so that a missing or a wrong write is noticed
      procedure fill_buffers(constant seed : in natural) is
      begin
         for drive in 0 to C_VDNUM - 1 loop
            for i in 0 to C_BUFFER - 1 loop
               buffers.put(drive, i, (i * 3 + i / 256 * 5 + drive * 77 + seed) mod 256);
            end loop;
         end loop;
      end procedure fill_buffers;

      impure function is_filled(drive, first, seed : natural) return boolean is
      begin
         for i in first to C_BUFFER - 1 loop
            if buffers.get(drive, i) /= (i * 3 + i / 256 * 5 + drive * 77 + seed) mod 256 then
               return false;
            end if;
         end loop;
         return true;
      end function is_filled;

      procedure request(constant drive, lba, blocks : in natural; constant write : in boolean) is
         variable mask : std_logic_vector(C_VDNUM - 1 downto 0) := (others => '0');
      begin
         -- The other drive has other values at its inputs
         sd_lba            <= (others => x"00000055");
         sd_blk_cnt        <= (others => "101010");
         sd_lba(drive)     <= std_logic_vector(to_unsigned(lba, 32));
         sd_blk_cnt(drive) <= std_logic_vector(to_unsigned(blocks - 1, 6));
         mask(drive)       := '1';
         if write then
            start_wr <= mask;
         else
            start_rd <= mask;
         end if;
         wait_cycles(1);
         start_wr <= (others => '0');
         start_rd <= (others => '0');
         wait_cycles(1);
      end procedure request;

      procedure read_blocks(constant drive, lba, blocks, seed : in natural) is
         constant C_NAME     : string := "read of " & integer'image(blocks) & " blocks from LBA " & integer'image(lba) &
                                         " by drive " & integer'image(drive);
         constant C_BYTES    : natural := blocks * C_BLOCK;
         variable received   : natural;
         variable ack_before : t_counts;
      begin
         fill_buffers(seed);
         received   := bytes_received(drive);
         ack_before := acks;
         request(drive, lba, blocks, false);
         firmware;
         wait_cycles(2);
         check(sd_ack = "00" and sd_rd = "00", C_NAME & ": the request does not end");
         check(acks(drive) = ack_before(drive) + 1, C_NAME & ": no acknowledge");
         check(acks(1 - drive) = ack_before(1 - drive), C_NAME & ": an acknowledge for the other drive");
         check(bytes_received(drive) = received + C_BYTES, C_NAME & ": wrong number of bytes");
         for i in 0 to C_BYTES - 1 loop
            check(buffers.get(drive, i) = expected(drive * C_IMAGE + lba * C_BLOCK + i),
                  C_NAME & ": byte " & integer'image(i) & " is wrong");
         end loop;
         check(is_filled(drive, C_BYTES, seed), C_NAME & ": bytes behind the blocks have changed");
         check(is_filled(1 - drive, 0, seed), C_NAME & ": the other drive has changed");
      end procedure read_blocks;

      -- "late" is the number of clock cycles that the firmware lets the drive wait
      procedure write_blocks(constant drive, lba, blocks, seed : in natural; constant late : in natural := 0) is
         constant C_NAME     : string := "write of " & integer'image(blocks) & " blocks to LBA " & integer'image(lba) &
                                         " by drive " & integer'image(drive);
         variable received   : t_counts;
         variable ack_before : t_counts;
      begin
         fill_buffers(seed);
         received   := bytes_received;
         ack_before := acks;
         request(drive, lba, blocks, true);
         if late > 0 then
            wait_cycles(late);
         end if;
         firmware;
         wait_cycles(2);
         check(sd_ack = "00" and sd_wr = "00", C_NAME & ": the request does not end");
         check(acks(drive) = ack_before(drive) + 1, C_NAME & ": no acknowledge");
         check(acks(1 - drive) = ack_before(1 - drive), C_NAME & ": an acknowledge for the other drive");
         check(bytes_received = received and is_filled(0, 0, seed) and is_filled(1, 0, seed),
               C_NAME & ": a buffer has changed");
         for i in 0 to blocks * C_BLOCK - 1 loop
            expected(drive * C_IMAGE + lba * C_BLOCK + i) := buffers.get(drive, i);
         end loop;
         check(disk = expected, C_NAME & ": the disk image is wrong");
      end procedure write_blocks;

      -- For the core a drive is also dirty while a block of it waits. The register shows only the cache.
      procedure check_cache(constant dirty, flushing : in std_logic_vector(1 downto 0); constant text : in string) is
      begin
         wait for 200 ns;                       -- into the clock domain of the core
         check(cache_dirty = (dirty or (sd_wr(1) & sd_wr(0))), text & ": cache_dirty_o is " & to_string(cache_dirty));
         check(cache_flushing = flushing, text & ": cache_flushing_o is " & to_string(cache_flushing));
         wait_cycles(1);
         for drive in 0 to C_VDNUM - 1 loop
            check_register(drive, C_DIRTY, to_integer(unsigned'(0 => dirty(drive))), text);
            check_register(drive, C_FLUSHING, to_integer(unsigned'(0 => flushing(drive))), text);
         end loop;
      end procedure check_cache;

      -- Wait for the sign that it is time to flush, and check that it comes "delay" after "start".
      -- A microsecond more or less does not matter: "start" is some clock cycles after the acknowledge.
      procedure wait_for_flush(constant drive : in natural; constant start, delay : in time; constant text : in string) is
      begin
         check_register(1 - drive, C_FL_START, 0, text & ", the other drive");
         qnice_addr <= std_logic_vector(to_unsigned((drive + 1) * 4096 + C_FL_START, 28));
         wait_cycles(1);
         if qnice_dout(0) = '0' then
            wait until qnice_dout(0) = '1' for 2 * delay;
         end if;
         check(qnice_dout = x"0001", text & ": the time to flush never comes");
         check(now - start >= delay - 1 us and now - start <= delay + 1 us,
               text & ": the time to flush comes after " & time'image(now - start) & ", expected " & time'image(delay));
         wait_cycles(1);
      end procedure wait_for_flush;

      variable start : time;
      variable data  : natural;
   begin
      for i in disk'range loop
         disk(i) := (i * 7 + i / 256 * 13 + i / C_IMAGE * 101) mod 256;
      end loop;
      expected := disk;
      wait for 1 us;
      wait_cycles(1);

      -- Two seconds are the default. The firmware writes its own delay while the core is still in its
      -- first reset. The test uses short times.
      check_register(0, C_FL_DELAY, 2000, "default delay");
      check_register(1, C_FL_DELAY, 2000, "default delay");
      qnice_write(1, C_FL_DELAY, 2);
      qnice_write(2, C_FL_DELAY, 1);
      check_register(0, C_FL_DELAY, 2, "delay, written during the first reset");
      check_register(1, C_FL_DELAY, 1, "delay, written during the first reset");
      reset_core <= '0';
      wait for 1 us;
      wait_cycles(1);

      -------------------------------------------------------------------------------------
      -- Requests and blocks
      -------------------------------------------------------------------------------------

      qnice_read(0, 8, data);
      check(data = C_VDNUM, "wrong number of drives");
      qnice_read(0, 9, data);
      check(data = C_BLOCK, "wrong block size");

      -- The block address in all its forms. This one is too high for the images of the bench.
      sd_lba(0) <= x"00012345";
      sd_lba(1) <= x"0007EDCB";
      check_register(0, C_LBA_L, 16#2345#, "block address");
      check_register(0, C_LBA_H, 1, "block address");
      check_register(1, C_LBA_L, 16#EDCB#, "block address");
      check_register(1, C_LBA_H, 7, "block address");
      check_register(0, C_BYTES_L, 16#12345# * C_BLOCK mod 65536, "block address");
      check_register(0, C_BYTES_H, 16#12345# * C_BLOCK / 65536, "block address");
      check_register(1, C_BYTES_L, 16#7EDCB# * C_BLOCK mod 65536, "block address");
      check_register(1, C_BYTES_H, 16#7EDCB# * C_BLOCK / 65536, "block address");
      check_register(0, C_4K_WIN, 16#12345# * C_BLOCK / 4096, "block address");
      check_register(0, C_4K_OFFS, 16#12345# * C_BLOCK mod 4096, "block address");
      check_register(1, C_4K_WIN, 16#7EDCB# * C_BLOCK / 4096, "block address");
      check_register(1, C_4K_OFFS, 16#7EDCB# * C_BLOCK mod 4096, "block address");

      -- Nobody asks
      for drive in 0 to C_VDNUM - 1 loop
         check_register(drive, C_RD, 0, "no request");
         check_register(drive, C_WR, 0, "no request");
         check_register(drive, C_ACK, 0, "no request");
      end loop;

      read_blocks(0, 0, 1, 11);
      read_blocks(1, 0, 1, 12);
      read_blocks(0, 5, 3, 13);
      read_blocks(1, 7, 4096 / C_BLOCK, 14);                      -- across the border of a 4k window
      read_blocks(0, C_IMAGE / C_BLOCK - 1, 1, 15);               -- the last block of the image
      read_blocks(1, 3, C_BUFFER / C_BLOCK, 16);                  -- the complete buffer
      check_cache("00", "00", "after reading");

      write_blocks(0, 2, 1, 21);
      check_cache("01", "00", "after the first write of drive 0");
      write_blocks(1, 9, 5, 22);
      check_cache("11", "00", "after the first write of drive 1");
      write_blocks(0, 1, C_BUFFER / C_BLOCK, 23);
      read_blocks(0, 0, 6, 24);
      read_blocks(1, 8, 7, 25);
      read_blocks(0, C_IMAGE / C_BLOCK / 4, 2, 26);
      check_cache("11", "00", "after reading what was written");

      -- Both drives ask at the same time
      fill_buffers(27);
      sd_lba     <= (0 => x"00000006", 1 => x"0000000A");
      sd_blk_cnt <= (others => "000000");
      start_rd   <= "11";
      wait_cycles(1);
      start_rd   <= "00";
      wait_cycles(1);
      firmware;
      wait_cycles(2);
      for i in 0 to C_BLOCK - 1 loop
         check(buffers.get(0, i) = expected(6 * C_BLOCK + i) and
               buffers.get(1, i) = expected(C_IMAGE + 10 * C_BLOCK + i), "both drives read: wrong data");
      end loop;

      -------------------------------------------------------------------------------------
      -- The write-back cache
      -------------------------------------------------------------------------------------

      -- The firmware has written both caches to the SD card
      qnice_write(1, C_DIRTY, 0);
      qnice_write(2, C_DIRTY, 0);
      check_cache("00", "00", "clean");

      check_register(0, C_FL_DELAY, 2, "delay from the first reset");
      check_register(1, C_FL_DELAY, 1, "delay from the first reset");

      -- A clean cache never asks for a flush
      wait for 3 * C_MS;
      wait_cycles(1);
      check_register(0, C_FL_START, 0, "clean cache");
      check_register(1, C_FL_START, 0, "clean cache");

      -- One write, then the delay of this drive
      write_blocks(1, 0, 1, 31);
      start := now;
      wait_for_flush(1, start, C_MS, "drive 1");
      check_cache("10", "00", "before the flush");

      -- The firmware marks the start and the end of the flush
      qnice_write(2, C_FLUSHING, 1);
      check_cache("10", "10", "during the flush");
      qnice_write(2, C_DIRTY, 0);
      check_cache("00", "00", "after the flush");
      wait for 2 * C_MS;
      wait_cycles(1);
      check_register(1, C_FL_START, 0, "after the flush");

      -- A second write starts the delay again. While the drive waits, vdrives.vhd takes note of the
      -- request in every second clock cycle, so the acknowledge comes once in each of the two.
      for late in 0 to 1 loop
         qnice_write(1, C_DIRTY, 0);
         write_blocks(0, 0, 1, 32);
         wait for 1.5 * C_MS;
         wait_cycles(1);
         write_blocks(0, 1, 1, 33, late);
         start := now;
         wait_for_flush(0, start, 2 * C_MS, "drive 0 after two writes");
      end loop;

      -- A write during the flush stops it, and the cache stays dirty
      qnice_write(1, C_FLUSHING, 1);
      check_cache("01", "01", "during the flush of drive 0");
      write_blocks(0, 2, 1, 34);
      start := now;
      check_cache("01", "00", "after a write during the flush");
      wait_for_flush(0, start, 2 * C_MS, "drive 0 after a write during the flush");

      -- So does a write that the firmware has not acknowledged yet, and a write of the other drive does not
      qnice_write(1, C_FLUSHING, 1);
      write_blocks(1, 2, 1, 35);
      check_cache("11", "01", "the other drive has written");
      request(0, 0, 1, true);
      check_cache("11", "00", "drive 0 waits with a write");
      firmware;
      check_cache("11", "00", "drive 0 has written");

      -- The same with clean caches: the block waits, and there is nothing to flush
      qnice_write(1, C_DIRTY, 0);
      qnice_write(2, C_DIRTY, 0);
      request(1, 0, 1, true);
      check(sd_wr = "10", "drive 1 does not wait");
      check_cache("00", "00", "drive 1 waits with the first block");
      firmware;
      expected := disk;
      check_cache("10", "00", "drive 1 has written its first block");
      write_blocks(0, 0, 1, 36);

      -- "Clean" also ends a flush
      qnice_write(1, C_FLUSHING, 1);
      qnice_write(1, C_DIRTY, 0);
      check_cache("10", "00", "drive 0 is clean");

      -- While the firmware writes the last bytes of a flush, a drive hands in a block: the other one
      -- or the same one. Afterwards no cache is dirty, and only C_WR shows that a reset would lose
      -- something, until the firmware takes the block. VD_ANY_DIRTY in M2M/rom/vdrives.asm relies on it.
      expected := disk;
      for drive in 0 to 1 loop
         write_blocks(1, 4, 1, 36 + drive);
         qnice_write(2, C_FLUSHING, 1);
         request(drive, 5, 1, true);
         qnice_write(2, C_DIRTY, 0);
         check_cache("00", "00", "a block that came with the end of the flush");
         check_register(drive, C_WR, 1, "a block that came with the end of the flush");
         check_register(1 - drive, C_WR, 0, "a block that came with the end of the flush");
         firmware;
         expected := disk;
         check_register(drive, C_WR, 0, "the firmware has taken the block");
         check_register(drive, C_DIRTY, 1, "the firmware has taken the block");
         check_register(1 - drive, C_DIRTY, 0, "the firmware has taken the block");
         qnice_write(drive + 1, C_DIRTY, 0);
      end loop;
      write_blocks(1, 4, 1, 38);

      -- A reset forgets everything but the delay
      reset_core <= '1';
      wait for 1 us;
      reset_core <= '0';
      wait for 1 us;
      wait_cycles(1);
      check_cache("00", "00", "after a reset");
      check_register(0, C_FL_DELAY, 2, "delay after a reset");
      check_register(1, C_FL_DELAY, 1, "delay after a reset");
      read_blocks(0, 2, 2, 41);
      read_blocks(1, 2, 2, 42);
      expected := disk;                         -- drive 0 has written a block on its own above
      write_blocks(0, 3, 1, 43);
      start := now;
      wait_for_flush(0, start, 2 * C_MS, "drive 0 after a reset");
      qnice_write(1, C_DIRTY, 0);
      write_blocks(1, 3, 1, 44);
      start := now;
      wait_for_flush(1, start, C_MS, "drive 1 after a reset");
      qnice_write(2, C_DIRTY, 0);

      -- Another delay for one drive, written during a reset, and for the other one after it
      reset_core <= '1';
      wait for 1 us;
      wait_cycles(1);
      qnice_write(2, C_FL_DELAY, 3);
      wait for 1 us;
      reset_core <= '0';
      wait for 1 us;
      wait_cycles(1);
      check_register(0, C_FL_DELAY, 2, "delay of the other drive");
      check_register(1, C_FL_DELAY, 3, "delay, written during a reset");
      qnice_write(1, C_FL_DELAY, 1);
      write_blocks(1, 4, 1, 45);
      start := now;
      wait_for_flush(1, start, 3 * C_MS, "drive 1, delay written during a reset");
      qnice_write(2, C_DIRTY, 0);
      write_blocks(0, 4, 1, 46);
      start := now;
      wait_for_flush(0, start, C_MS, "drive 0, delay written after a reset");
      qnice_write(1, C_DIRTY, 0);

      -- Blocks of an old disk image (SAVE_OLD_DISK in shell.asm): the firmware puts them somewhere else, acknowledges
      -- them and says that the cache is clean. It stays clean, although the next block follows at once, and the next
      -- normal write makes it dirty as always.
      expected := disk;
      for block_no in 5 to 7 loop
         request(0, block_no, 1, true);
         check_register(0, C_WR, 1, "a block of the old disk");
         qnice_write(1, C_ACK, 3);
         wait_cycles(40);
         qnice_write(1, C_ACK, 0);
         wait_cycles(40);
         qnice_write(1, C_DIRTY, 0);
         check_register(0, C_WR, 0, "a block of the old disk, acknowledged");
      end loop;
      check_cache("00", "00", "after the blocks of the old disk");
      check(disk = expected, "a block of the old disk is in the new image");
      wait for 2 * C_MS;
      wait_cycles(1);
      check_cache("00", "00", "some time after the blocks of the old disk");
      read_blocks(0, 1, 1, 51);
      check_cache("00", "00", "the drive reads the new disk");
      write_blocks(0, 8, 1, 52);
      start := now;
      check_cache("01", "00", "the drive writes to the new disk");
      wait_for_flush(0, start, C_MS, "drive 0, new disk");

      report "vdrives_transfer_test: PASS" severity note;
      finish;
   end process stimulus;
end architecture test;
