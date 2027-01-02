-------------------------------------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Virtual Drives
--
-- This module covers the virtual drives part of the MiSTer framework's "hps_io.sv" module. It is
-- an interface to the QNICE firmware which makes sure that we stay compatible to the MiSTer protocol,
-- so this module can be directly wired to the "SD" interface of MiSTer's drives. It is also
-- multi-drive compatible: Just set the generic VDNUM to the number of drives.
--
-- Constraint: Right now, we only support 8-bit data width and 14-bit address width, for the
-- "SD byte level access". That means the "WIDE" mode of "hps_io.sv" is not supported, yet.
--
-- QNICE memory map:
--
-- Window 0x0000: Control and data registers
--    0x0000   img_mounted_o (drive 0 = lowest bit of std_logic_vector)
--    0x0001   img_readonly_o
--    0x0002   img_size_o: low word
--    0x0003   img_size_o: high word
--    0x0004   img_type_o: type of disk image (if the core supports multiple disk image types), 0 = default
--    0x0005   sd_buff_addr_o
--    0x0006   sd_buff_dout_o
--    0x0007   sd_buff_wr_o
--    0x0008   Number of virtual drives
--    0x0009   Block size for LBA adressing
--    0x000A   drive_mounted_o (in contrast to the strobed img_mounted_o, see below)
--
-- Window 0x0001 and onwards: window 1 = drive 0, window 2 = drive 1, ...
--    0x0000   sd_lba_i: low word
--    0x0001   sd_lba_i: high word
--    0x0002   sd_blk_cnt_i + 1 (because the input is too low by 1)
--    0x0003   sd_lba_i in bytes: low word
--    0x0004   sd_lba_i in bytes: high word
--    0x0005   (sd_blk_cnt_i + 1) in bytes
--    0x0006   sd_lba_i in 4k window logic: number of 4k window
--    0x0007   sd_lba_i in 4k window logic: offset within the window
--    0x0008   sd_rd_i
--    0x0009   sd_wr_i
--    0x000A   sd_ack_o: Write 1 or, for a write request, 3: then sd_ack_o only goes high if the drive is still
--             waiting. A reset may have ended the request while QNICE was copying the block, and the drive
--             would take the acknowledge for the answer to its next request.
--    0x000B   sd_buff_din_i (read-only)
--    0x000C   cache_dirty_o
--    0x000D   cache_flushing_o: Writing to this resets the cache flush start signal to 0
--    0x000E   Cache flush start signal: 1=It is time to start flushing (read-only, to be checked by software)
--    0x000F   Delay in ms between last sd_wr_i and cache flush start signaling "start": 2000 at power-on.
--             A reset does not change it, and it can be written during a reset, too: the firmware sets it
--             once, before the core starts
--
-- MiSTer's "SD" interface protocol (reverse-engineered, so accuracy may be only 95%):
--
-- This protocol is implemented in the MiSTerMEGA65 firmware. In standard use cases, you do not
-- need to worry about it. Nevertheless, we are documenting it here for our own purposes and
-- "just in case".
--
-- RESET & READING:
--
-- 1. Reset: There are several options in the original MiSTer how and when a drive should be made
--    available (i.e. not being reset). Implement your choice. Use drive_mounted_o as needed, because
--    in contrast to img_mounted_o (which is only strobed), drive_mounted_o is a latched signal.
--    A reset unmounts all drives. A few clock cycles after the reset, each drive that had an image gets
--    an unmount: img_mounted_o is strobed while img_size_o is zero. A drive that keeps running without
--    a disk needs that. It would go on reading the old image otherwise.
--
--    "Unmount on reset": A drive whose bit in unmount_on_reset_i is '0' keeps its image during a reset,
--    unless reset_hard_core_i is '1'. It hears nothing about the reset, its unsaved data stays unsaved
--    data, and a write-back that is running goes on. Four things to know when you use this:
--    a) The reset has to reset the drive as well. If it hits a block that is on its way from QNICE to the
--       drive, sd_ack_o goes low, and the drive has to ask again. It does so when it was reset.
--    b) The drive has to accept a strobe of img_mounted_o while it is in reset, because the user may
--       replace the image in this moment. The drives of MiSTer do.
--    c) Your core must not lose the memory with the image in a reset.
--    d) If the reset hits a drive that waits with a block to be written, the drive must take back sd_wr_i
--       no later than it changes sd_lba_i. QNICE reads the address, and then it looks at sd_wr_i again. If
--       sd_wr_i were still '1' next to another address, the block would go to the wrong place of the image.
--
-- 2. Mount a drive: MiSTer's logic reacts on the rising edge of the img_mounted_o bits. This is why it
--    is not offering one img_readonly_o, img_size_o and img_type_o per drive but only one for all drives.
--    Instead, values are processed on the rising edge of the mount bit. This means: Do not mount multiple
--    drives simultaneously, unless the img_readonly_o, img_size_o and img_type_o values are the same
--    for these drives. Make sure that you output these values before you actually trigger the rising
--    edge of the mount bit. Also make sure that you only strobe the signal and do not keep it up all the time.
--    img_mounted_toggle_o is an optional persistent representation of the same event: the bit of the drive
--    changes exactly once per mount or unmount, regardless of how many core clock cycles the strobe spans.
--    This includes the unmount after a reset. The reset itself does not change it.
--
-- 3. rd_i should be low while a drive is not mounted. If it is high in such a situation, then there
--    might be something wrong with the logic. (The Shell does not check this, yet.)
--
-- 4. As soon the core's drive needs data, it pulls rd_i to high. The following routine should be executed
--    with as high performance as possible for example by buffering the mounted drive in RAM instead of
--    reading it in realtime from a data source (e.g. SD card).
--
-- 5. When rd_i=1, you stay in the same QNICE window 0x0001 + x (x=0 for drive 0, x=n for drive n)
--    as the one where you detected the rd_i=1. The data, that the core requested sits at the given LBA
--    and is BLK_CNT blocks long. The LBA size can be read in the Control and Data register. There are
--    performance optimizations available: You can access the address and requested data amount in bytes and
--    also in 4k windows plus offset which fits nicely in QNICE's MiSTer2MEGA architecture.
--
-- 6. Signal acknowledge using sd_ack_o and leave the signal high during the data transfer as
--    MiSTer uses the sd_ack_o (per drive) in conjunction with the sd_buff_wr_o as write enable.
--
-- 7. Use window 0x0000 (Control and data registers) to pump the data to the core's data buffer.
--    Set sd_buff_addr_o and sd_buff_dout_o and then strobe sd_buff_wr_o and then repeat.
--
-- 8. Lower sd_ack_o when done and go back to step 4 (i.e. wait until rd_i is high).
--
-- The difference between "mounting a drive" and "mounting an image": If a drive is mounted, it is
-- actually "switched on" and if it is unmounted, it is "switched off" (will be kept in reset state).
-- "Mounting an image" is more like inserting a disk into a drive.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2021 and licensed under GPL v3
-------------------------------------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package vdrives_pkg is
   type vd_vec_array is array(natural range <>) of std_logic_vector;
   type vd_std_array is array(natural range <>) of std_logic;
   type vd_unsigned_array is array(natural range <>) of unsigned;

   constant AW: natural := 13;   -- 14-bit
   constant DW: natural := 7;    -- 8-bit
end package;

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use work.vdrives_pkg.all;
use work.globals.all;

library xpm;
use xpm.vcomponents.all;

entity vdrives is
generic (
   VDNUM             : natural := 1;      -- amount of virtual drives, MiSTer supports a maximum of 10
   BLKSZ             : natural := 2       -- block size for LBA adressing: 0..7: 0 = 128, 1 = 256, 2 = 512(default), .. 7 = 16384
);
port (
   clk_qnice_i       : in std_logic;
   clk_core_i        : in std_logic;
   reset_core_i      : in std_logic;

   ---------------------------------------------------------------------------------------
   -- Core clock domain
   ---------------------------------------------------------------------------------------

   -- MiSTer's "SD config" interface:
   -- While the appropriate bit in img_mounted_o is strobed, the other values are latched by MiSTer
   img_mounted_o     : out std_logic_vector(VDNUM - 1 downto 0);  -- signaling that new image has been mounted
   img_readonly_o    : out std_logic;                             -- mounted as read only; valid only for active bit in img_mounted
   img_size_o        : out std_logic_vector(31 downto 0);         -- size of image in bytes; valid only for active bit in img_mounted
   img_type_o        : out std_logic_vector(1 downto 0);

   -- While "img_mounted_o" needs to be strobed, "drive_mounted" latches the strobe,
   -- so that it can be used for resetting (and unresetting) the drive.
   drive_mounted_o   : out std_logic_vector(VDNUM - 1 downto 0);

   -- Cache output signals: The dirty flags can be used to enforce data consistency
   -- (for example by ignoring/delaying a reset or delaying a drive unmount/mount, etc.)
   -- A drive is dirty from the moment in which it hands in a block (sd_wr_i) until QNICE has written
   -- the block to the SD card. QNICE itself sees the two parts of this one by one: registers 0x9 and 0xC.
   -- The flushing flags can be used to signal the fact that the caches are currently
   -- flushing to the user, for example using a special color/signal for example
   -- at the drive led
   cache_dirty_o     : out std_logic_vector(VDNUM - 1 downto 0);
   cache_flushing_o  : out std_logic_vector(VDNUM - 1 downto 0);

   ---------------------------------------------------------------------------------------
   -- QNICE clock domain
   ---------------------------------------------------------------------------------------

   -- MiSTer's "SD block level access" interface, which runs in QNICE's clock domain using a dedicated signal
   -- on Mister's side such as "clk_sys" (<== oddly deep down in MiSTer code "clk_sys" is not the core, but the "sd write", i.e. QNICE)
   sd_lba_i          : in vd_vec_array(VDNUM - 1 downto 0)(31 downto 0);
   sd_blk_cnt_i      : in vd_vec_array(VDNUM - 1 downto 0)(5 downto 0);  -- number of blocks-1, total size ((sd_blk_cnt+1)*(1<<(BLKSZ+7))) must be <= 16384!
   sd_rd_i           : in vd_std_array(VDNUM - 1 downto 0);
   sd_wr_i           : in vd_std_array(VDNUM - 1 downto 0);
   sd_ack_o          : out vd_std_array(VDNUM - 1 downto 0);

   -- MiSTer's "SD byte level access": the MiSTer components use a combination of the drive-specific sd_ack and the sd_buff_wr
   -- to determine, which RAM buffer actually needs to be written to (using the clk_qnice_i clock domain)
   sd_buff_addr_o    : out std_logic_vector(AW downto 0);
   sd_buff_dout_o    : out std_logic_vector(DW downto 0);
   sd_buff_din_i     : in vd_vec_array(VDNUM - 1 downto 0)(DW downto 0);
   sd_buff_wr_o      : out std_logic;

   -- QNICE interface (MMIO, 4k-segmented)
   -- qnice_addr is 28-bit because we have a 16-bit window selector and a 4k window: 65536*4096 = 268.435.456 = 2^28
   qnice_addr_i      : in std_logic_vector(27 downto 0);
   qnice_data_i      : in std_logic_vector(15 downto 0);
   qnice_data_o      : out std_logic_vector(15 downto 0);
   qnice_ce_i        : in std_logic;
   qnice_we_i        : in std_logic;

   -- Optional persistent event token in the core clock domain. The corresponding
   -- bit toggles once for each mount and each unmount, also for the unmount after
   -- a reset. It is zero at power-on and no reset clears it, because a jump back
   -- to zero would look like a new disk. Keep this defaulted port last to preserve
   -- existing named and positional maps.
   img_mounted_toggle_o : out std_logic_vector(VDNUM - 1 downto 0) := (others => '0');

   -- Optional "Unmount on reset" in the core clock domain, see "1. Reset" above: '0' = the drive keeps its
   -- image and its unsaved data during a reset. While reset_hard_core_i is '1' together with reset_core_i,
   -- every drive is unmounted. With the defaults every reset unmounts every drive. These two ports are
   -- behind the output above to preserve existing positional maps.
   unmount_on_reset_i   : in std_logic_vector(VDNUM - 1 downto 0) := (others => '1');
   reset_hard_core_i    : in std_logic := '0'
);
end vdrives;

architecture beh of vdrives is

-- The reset of the core for QNICE, and per drive in both clock domains: '1' = this reset unmounts the
-- drive. reset_all_qnice: it unmounts all drives, so that there is nothing to do for QNICE.
signal reset_qnice       : std_logic;
signal reset_all_qnice   : std_logic;
signal reset_drive       : std_logic_vector(VDNUM - 1 downto 0);
signal reset_drive_qnice : std_logic_vector(VDNUM - 1 downto 0);

-- QNICE registers for output signals. They need values at power-on: a reset clears the shared ones only
-- if it unmounts all drives.
signal img_mounted      : std_logic_vector(VDNUM - 1 downto 0) := (others => '0');
signal img_readonly     : std_logic := '0';
signal img_size         : std_logic_vector(31 downto 0) := (others => '0');
signal img_type         : std_logic_vector(1 downto 0) := (others => '0');

signal sd_ack           : vd_std_array(VDNUM - 1 downto 0) := (others => '0');

signal sd_buff_addr     : std_logic_vector(AW downto 0) := (others => '0');
signal sd_buff_dout     : std_logic_vector(DW downto 0) := (others => '0');
signal sd_buff_wr       : std_logic := '0';

-- combinatoric (real-time) value: correction of sd_blk_cnt_i, which is too low by 1 by default
-- 7 bits wide, because the highest input 63 means 64 blocks
signal sd_blk_cnt_i_corrected : vd_vec_array(VDNUM - 1 downto 0)(6 downto 0);

-- Signals (not registers) to improve QNICE firmware performance because the calculations
-- are done in hardware instead of in software.
signal sd_lba_bytes     : vd_vec_array(VDNUM - 1 downto 0)(63 downto 0);
signal sd_blk_cnt_bytes : vd_vec_array(VDNUM - 1 downto 0)(31 downto 0);
signal sd_lba_4k_win    : vd_vec_array(VDNUM - 1 downto 0)(15 downto 0);
signal sd_lba_4k_offs   : vd_vec_array(VDNUM - 1 downto 0)(11 downto 0);

-- QNICE clock domain: this drive has handed in a block, and QNICE has not taken it yet
signal sd_wr_waits      : std_logic_vector(VDNUM - 1 downto 0) := (others => '0');

-- CDC signals for QNICE to core clock domain
signal img_mounted_out  : std_logic_vector(VDNUM - 1 downto 0);
signal img_mounted_d    : std_logic_vector(VDNUM - 1 downto 0) := (others => '0');
signal img_readonly_out : std_logic;
signal img_size_out     : std_logic_vector(31 downto 0);
signal img_type_out     : std_logic_vector(1 downto 0);
signal cdc_q2m_in       : std_logic_vector((3 * VDNUM) - 1 downto 0);
signal cdc_q2m_out      : std_logic_vector((3 * VDNUM) - 1 downto 0);

-- Drive mounted register in core's and QNICE's clock domain
signal drive_mounted_reg         : std_logic_vector(VDNUM - 1 downto 0) := (others => '0');
signal drive_mounted_reg_qnice   : std_logic_vector(VDNUM - 1 downto 0);
signal img_mounted_toggle_reg     : std_logic_vector(VDNUM - 1 downto 0) := (others => '0');
signal cdc_m2q_in                 : std_logic_vector(2 * VDNUM downto 0);
signal cdc_m2q_out                : std_logic_vector(2 * VDNUM downto 0);

-- Unmount strobe after a reset: rst_unmounted marks the drives that still have to be told.
-- All drives share one img_size_o, so img_mounted_o carries either this strobe or the one from
-- QNICE. When both meet, img_mounted_o goes low for one cycle between them (rst_unmount_pulse_d),
-- because the drive may wait for a rising edge.
signal rst_unmounted              : std_logic_vector(VDNUM - 1 downto 0) := (others => '0');
signal rst_unmount_cnt            : natural range 0 to 15 := 0;
signal rst_unmount_pulse          : std_logic_vector(VDNUM - 1 downto 0) := (others => '0');
signal rst_unmount_pulse_d        : std_logic_vector(VDNUM - 1 downto 0) := (others => '0');

-- Cache signalling registers in core's and QNICE's clock domain. The ones of QNICE need values at power-on:
-- a reset does not clear them for a drive that keeps its image.
signal cache_dirty_r_core        : std_logic_vector(VDNUM - 1 downto 0);
signal cache_dirty_r_qnice       : std_logic_vector(VDNUM - 1 downto 0) := (others => '0');
signal cache_flushing_r_core     : std_logic_vector(VDNUM - 1 downto 0);
signal cache_flushing_r_qnice    : std_logic_vector(VDNUM - 1 downto 0) := (others => '0');
signal latch_sd_wr               : vd_std_array(VDNUM - 1 downto 0) := (others => '0');
signal cache_flush_st_r_qnice    : std_logic_vector(VDNUM - 1 downto 0) := (others => '0');

-- cache_flush_de_r_qnice: Delay in ms between last sd_wr_i and cache flush start signaling "start"
--    2 seconds is the default. No reset changes this register: the firmware writes it only once.
-- cache_flush_de_cnt_qnice: QNICE CPU cycles that represent the delay in ms
signal cache_flush_de_r_qnice    : vd_unsigned_array(VDNUM - 1 downto 0)(15 downto 0) := (others => to_unsigned(2000, 16));
signal cache_flush_de_cnt_qnice  : vd_unsigned_array(VDNUM - 1 downto 0)(31 downto 0) := (others => to_unsigned(2 * QNICE_CLK_SPEED, 32));

begin
   -- Core clock domain: Output registers
   img_mounted_o     <= rst_unmount_pulse when unsigned(rst_unmount_pulse) /= 0 else
                        img_mounted_out and not rst_unmount_pulse_d;
   img_readonly_o    <= img_readonly_out;
   img_size_o        <= (others => '0') when unsigned(rst_unmount_pulse) /= 0 else img_size_out;
   img_type_o        <= img_type_out;
   drive_mounted_o   <= drive_mounted_reg;
   img_mounted_toggle_o <= img_mounted_toggle_reg;
   cache_dirty_o     <= cache_dirty_r_core;
   cache_flushing_o  <= cache_flushing_r_core;

   cdc_q2m_in            <= cache_flushing_r_qnice & (cache_dirty_r_qnice or sd_wr_waits) & img_mounted;
   img_mounted_out       <= cdc_q2m_out((VDNUM * 1) - 1 downto VDNUM * 0);
   cache_dirty_r_core    <= cdc_q2m_out((VDNUM * 2) - 1 downto VDNUM * 1);
   cache_flushing_r_core <= cdc_q2m_out((VDNUM * 3) - 1 downto VDNUM * 2);

   i_cdc_q2m_img_mounted: xpm_cdc_array_single
      generic map (
         WIDTH => 3 * VDNUM
      )
      port map (
         src_clk  => clk_qnice_i,
         src_in   => cdc_q2m_in,
         dest_clk => clk_core_i,
         dest_out => cdc_q2m_out
      );

   i_cdc_qnice2main: xpm_cdc_array_single
      generic map (
         WIDTH => 35
      )
      port map (
         src_clk                       => clk_qnice_i,
         src_in(0)                     => img_readonly,
         src_in(2 downto 1)            => img_type,
         src_in(34 downto 3)           => img_size,
         dest_clk                      => clk_core_i,
         dest_out(0)                   => img_readonly_out,
         dest_out(2 downto 1)          => img_type_out,
         dest_out(34 downto 3)         => img_size_out
      );

   -- QNICE clock domain: Output registers
   sd_buff_addr_o    <= sd_buff_addr;
   sd_buff_dout_o    <= sd_buff_dout;
   sd_buff_wr_o      <= sd_buff_wr;
   sd_ack_o          <= sd_ack;

   g_reset_drive : for i in 0 to VDNUM - 1 generate
      reset_drive(i) <= reset_core_i and (unmount_on_reset_i(i) or reset_hard_core_i);
   end generate g_reset_drive;

   cdc_m2q_in              <= reset_drive & drive_mounted_reg & reset_core_i;
   reset_qnice             <= cdc_m2q_out(0);
   drive_mounted_reg_qnice <= cdc_m2q_out(VDNUM downto 1);
   reset_drive_qnice       <= cdc_m2q_out(2 * VDNUM downto VDNUM + 1);
   reset_all_qnice         <= '1' when reset_drive_qnice = (reset_drive_qnice'range => '1') else '0';

   i_cdc_main2qnice: xpm_cdc_array_single
      generic map (
         WIDTH => 1 + 2 * VDNUM
      )
      port map (
         src_clk  => clk_core_i,
         src_in   => cdc_m2q_in,
         dest_clk => clk_qnice_i,
         dest_out => cdc_m2q_out
      );

   -- A block that waits for QNICE is unsaved data, too, and QNICE may let it wait for a long time, for
   -- example while it loads a file. The acknowledge makes the cache dirty before the drive takes back
   -- sd_wr_i, so there is no gap between the two. During a reset a request does not count: the drive takes
   -- it back.
   handle_waiting_blocks : process(clk_qnice_i)
   begin
      if falling_edge(clk_qnice_i) then
         for i in 0 to VDNUM - 1 loop
            sd_wr_waits(i) <= sd_wr_i(i) and not reset_qnice;
         end loop;
      end if;
   end process;

   -- speed up the QNICE firmware by doing certain calculations in hardware instead of software
   g_bytecalc : for i in 0 to VDNUM - 1 generate
      -- MiSTer's value is too low by 1 by default, so we correct it; here is the original comment from "hps_io.sv"
      -- "number of blocks-1, total size ((sd_blk_cnt+1)*(1<<(BLKSZ+7))) must be <= 16384!"
      sd_blk_cnt_i_corrected(i) <= std_logic_vector(to_unsigned((to_integer(unsigned(sd_blk_cnt_i(i))) + 1), 7));

      -- calculate lba and block count in bytes by shifting to the left
      sd_lba_bytes(i)((31 + 7 + BLKSZ) downto (7 + BLKSZ))     <= sd_lba_i(i);
      sd_lba_bytes(i)((7 + BLKSZ - 1) downto 0)                <= (others => '0');
      sd_blk_cnt_bytes(i)(31 downto (7 + BLKSZ + 7))           <= (others => '0');
      sd_blk_cnt_bytes(i)((6 + 7 + BLKSZ) downto (7 + BLKSZ))  <= sd_blk_cnt_i_corrected(i);
      sd_blk_cnt_bytes(i)((7 + BLKSZ - 1) downto 0)            <= (others => '0');

      -- calculate the QNICE RAMROM logic 4k window and the offset within the window by selecting the right bits
      sd_lba_4k_win(i)  <= sd_lba_bytes(i)(27 downto 12);
      sd_lba_4k_offs(i) <= sd_lba_bytes(i)(11 downto 0);
   end generate g_bytecalc;

   -- The protocol demands a strobed img_mounted signal, but the drive also needs
   -- a persistent mounted state. Some MiSTer cores additionally use a persistent
   -- event token that changes once per strobe. Since the synchronized strobe can
   -- span multiple core clock cycles, detect its rising edge before toggling.
   handle_drive_mounted : process(clk_core_i)
   begin
      if rising_edge(clk_core_i) then
         rst_unmount_pulse   <= (others => '0');
         rst_unmount_pulse_d <= rst_unmount_pulse;
         img_mounted_d       <= img_mounted_out;

         if reset_core_i = '1' then
            rst_unmount_cnt <= 15;
         else
            -- Unmount after the reset: Wait a few cycles until the drives have left their
            -- synchronized resets, then strobe for 8 cycles, so that also a drive with a
            -- clock enable sees it. When QNICE strobes meanwhile, let it go first and start again.
            if rst_unmount_cnt /= 0 and unsigned(img_mounted_out) /= 0 then
               rst_unmount_cnt <= 15;
            elsif rst_unmount_cnt /= 0 then
               rst_unmount_cnt <= rst_unmount_cnt - 1;
               if rst_unmount_cnt <= 8 then
                  rst_unmount_pulse <= rst_unmounted;
               end if;
               if rst_unmount_cnt = 1 then
                  img_mounted_toggle_reg <= img_mounted_toggle_reg xor rst_unmounted;
                  rst_unmounted          <= (others => '0');
               end if;
            end if;
         end if;

         for i in 0 to VDNUM - 1 loop
            if reset_drive(i) = '1' then
               img_mounted_d(i)     <= '0';
               drive_mounted_reg(i) <= '0';

               -- Remember who has an image, or is just getting one
               if drive_mounted_reg(i) = '1' or img_mounted_out(i) = '1' then
                  rst_unmounted(i) <= '1';
               end if;

            -- also during a reset, if the drive keeps its image
            elsif img_mounted_out(i) = '1' and img_mounted_d(i) = '0' then
               -- to unmount a drive: strobe img_mounted while having the image size set to zero
               if img_size_out = x"00000000" then
                  drive_mounted_reg(i) <= '0';

               -- to mount a drive: strobe img_mounted while having a nonzero image size
               else
                  drive_mounted_reg(i) <= '1';
               end if;

               img_mounted_toggle_reg(i) <= not img_mounted_toggle_reg(i);

               -- the drive knows better now than an unmount that is still waiting
               rst_unmounted(i) <= '0';
            end if;
         end loop;
      end if;
   end process;

   write_qnice_registers : process(clk_qnice_i)
   begin
      if falling_edge(clk_qnice_i) then
         -- Delay in ms between last sd_wr_i and cache flush start signaling "start": VD_INIT writes it while
         -- the core is still in its first reset
         if qnice_we_i = '1' and qnice_addr_i(11 downto 0) = x"00F" then
            for i in 0 to VDNUM - 1 loop
               if to_integer(unsigned(qnice_addr_i(27 downto 12))) = (i + 1) then
                  cache_flush_de_r_qnice(i) <= unsigned(qnice_data_i);
               end if;
            end loop;
         end if;

         if reset_all_qnice = '1' then
            img_mounted             <= (others => '0');
            img_readonly            <= '0';
            img_size                <= (others => '0');
            img_type                <= (others => '0');

            sd_buff_addr            <= (others => '0');
            sd_buff_dout            <= (others => '0');
            sd_buff_wr              <= '0';
         else
            -- we need to latch sd_wr_i so that in conjunction with sd_ack_o we can determine cache_dirty_r_qnice
            for i in 0 to VDNUM - 1 loop
               latch_sd_wr(i) <= latch_sd_wr(i) or sd_wr_i(i);
            end loop;

            -- Only relevant if the cache is dirty:
            -- We only start flushing, if for the period defined by cache_flush_de_r_qnice (in ms) there were no writes.
            -- Reason: The drives tend to perform multiple writes to the virtual drive in a row and this would lead
            -- to "trashing" when it comes to flushing the cache to the SD card as each write makes the cache dirty again
            -- and therefore restarts the whole flushing process.
            for i in 0 to VDNUM - 1 loop
               if cache_dirty_r_qnice(i) then
                  -- writing resets the counter and also the flushing process as such
                  if latch_sd_wr(i) = '1' then
                     cache_flushing_r_qnice(i) <= '0';
                     cache_flush_st_r_qnice(i) <= '0';
                     cache_flush_de_cnt_qnice(i) <= cache_flush_de_r_qnice(i) * to_unsigned(QNICE_CLK_SPEED / 1000, 16);

                     -- since the cache is already marked dirty and since we did reset the waiting period,
                     -- we need to clear this latch, otherwise it will keep resetting the counter until next ack
                     latch_sd_wr(i) <= '0';
                  else
                     if cache_flush_de_cnt_qnice(i) = 0 then
                        cache_flush_st_r_qnice(i) <= '1';
                     else
                        cache_flush_de_cnt_qnice(i) <= cache_flush_de_cnt_qnice(i) - 1;
                     end if;
                  end if;
               end if;
            end loop;

            -- QNICE registers written by QNICE
            if qnice_we_i = '1' then
               -- Window 0x0000: Control and data registers
               if qnice_addr_i(27 downto 4) = x"000000" then
                  case qnice_addr_i(3 downto 0) is
                     -- img_mounted_o (drive 0 = lowest bit of std_logic_vector)
                     when x"0" =>
                        img_mounted(VDNUM - 1 downto 0) <= qnice_data_i(VDNUM - 1 downto 0);

                     -- img_readonly_o
                     when x"1" =>
                        img_readonly <= qnice_data_i(0);

                     -- img_size_o: low word
                     when x"2" =>
                        img_size(15 downto 0) <= qnice_data_i;

                     -- img_size_o: high word
                     when x"3" =>
                        img_size(31 downto 16) <= qnice_data_i;

                     -- img_type_o
                     when x"4" =>
                        img_type <= qnice_data_i(1 downto 0);

                     -- sd_buff_addr_o
                     when x"5" =>
                        sd_buff_addr(AW downto 0) <= qnice_data_i(AW downto 0);

                     -- sd_buff_dout_o
                     when x"6" =>
                        sd_buff_dout(DW downto 0) <= qnice_data_i(DW downto 0);

                     -- sd_buff_wr_o
                     when x"7" =>
                        sd_buff_wr <= qnice_data_i(0);

                     -- 8 .. A are read-only: Number of virtual drives, Block size for LBA adressing, drive_mounted_o
                     when x"8" =>
                     when x"9" =>
                        null;

                     when others =>
                        null;
                  end case;

               -- Window 0x0001 and onwards: window 1 = drive 0, window 2 = drive 1, ...
               elsif qnice_addr_i(27 downto 12) > x"0000" and qnice_addr_i(11 downto 4) = x"00" then
                  case qnice_addr_i(3 downto 0) is
                     -- sd_ack_o
                     when x"A" =>
                        for i in 0 to VDNUM - 1 loop
                           if to_integer(unsigned(qnice_addr_i(19 downto 12))) = (i + 1) then
                              sd_ack(i) <= qnice_data_i(0) and (sd_wr_i(i) or not qnice_data_i(1));

                              -- if we are acknowledging a write request then the cache is dirty from now on
                              -- we need to delete the latched write request because we handled it (otherwise we would not acknowledge)
                              if latch_sd_wr(i) = '1' then
                                 cache_dirty_r_qnice(i) <= '1';
                                 cache_flushing_r_qnice(i) <= '0';
                                 cache_flush_st_r_qnice(i) <= '0';
                                 cache_flush_de_cnt_qnice(i) <= cache_flush_de_r_qnice(i) * to_unsigned(QNICE_CLK_SPEED / 1000, 16);
                                 latch_sd_wr(i) <= '0';
                              end if;
                           end if;
                        end loop;

                     -- x"B" = sd_buff_din_i: read-only

                     -- cache_dirty_o
                     when x"C" =>
                        for i in 0 to VDNUM - 1 loop
                           if to_integer(unsigned(qnice_addr_i(19 downto 12))) = (i + 1) then
                              cache_dirty_r_qnice(i) <= qnice_data_i(0);

                              -- if the cache is not dirty any more then we logically can also not be flushing the cache any more;
                              -- and if the firmware says that it is dirty, then the flushing starts from the beginning after the delay
                              cache_flushing_r_qnice(i) <= '0';
                              cache_flush_st_r_qnice(i) <= '0';
                              cache_flush_de_cnt_qnice(i) <= cache_flush_de_r_qnice(i) * to_unsigned(QNICE_CLK_SPEED / 1000, 16);
                           end if;
                        end loop;

                     -- cache_flushing_o
                     when x"D" =>
                        for i in 0 to VDNUM - 1 loop
                           if to_integer(unsigned(qnice_addr_i(19 downto 12))) = (i + 1) then
                              cache_flushing_r_qnice(i) <= qnice_data_i(0);
                              -- as soon as flushing goes to '1' we have already started, so we can clear the start flag
                              if qnice_data_i(0) = '1' then
                                 cache_flush_st_r_qnice(i) <= '0';
                              end if;
                           end if;
                        end loop;

                     -- x"E" = Cache flush start signal: read-only
                     -- x"F" = Delay: see the beginning of this process

                     when others =>
                        null;
                  end case;
               end if;
            end if;
         end if;

         -- A reset ends every transfer to a drive: the drive starts anew and must not take the rest of an old
         -- block for the answer to its next request. Everything else is cleared only for the drives that this
         -- reset unmounts. A drive that keeps its image also keeps its write cache, and a block that it has
         -- handed in still counts: latch_sd_wr stays, so the cache becomes dirty when QNICE has copied it.
         for i in 0 to VDNUM - 1 loop
            if reset_qnice = '1' or reset_drive_qnice(i) = '1' then
               sd_ack(i) <= '0';
            end if;
            if reset_drive_qnice(i) = '1' then
               img_mounted(i)              <= '0';
               cache_dirty_r_qnice(i)      <= '0';
               cache_flushing_r_qnice(i)   <= '0';
               latch_sd_wr(i)              <= '0';
               cache_flush_st_r_qnice(i)   <= '0';
               cache_flush_de_cnt_qnice(i) <= cache_flush_de_r_qnice(i) * to_unsigned(QNICE_CLK_SPEED / 1000, 16);
            end if;
         end loop;
      end if;
   end process;

   read_qnice_registers : process(all)
   begin
      qnice_data_o <= x"0000";
      -- Address window 0x0000 and address < 0xF
      if qnice_addr_i(27 downto 4) = x"000000" then
         case qnice_addr_i(3 downto 0) is
            -- img_mounted_o (drive 0 = lowest bit of std_logic_vector)
            when x"0" =>
               qnice_data_o(VDNUM - 1 downto 0) <= img_mounted(VDNUM - 1 downto 0);

            -- img_readonly_o
            when x"1" =>
               qnice_data_o(0) <= img_readonly;

            -- img_size_o: low word
            when x"2" =>
               qnice_data_o <= img_size(15 downto 0);

            -- img_size_o: high word
            when x"3" =>
               qnice_data_o <= img_size(31 downto 16);

            -- img_type_o
            when x"4" =>
               qnice_data_o(1 downto 0) <= img_type;

            -- sd_buff_addr_o
            when x"5" =>
               qnice_data_o(AW downto 0) <= sd_buff_addr(AW downto 0);

            -- sd_buff_dout_o
            when x"6" =>
               qnice_data_o(DW downto 0) <= sd_buff_dout(DW downto 0);

            -- sd_buff_wr_o
            when x"7" =>
               qnice_data_o(0) <= sd_buff_wr;

            -- Number of virtual drives
            when x"8" =>
               qnice_data_o <= std_logic_vector(to_unsigned(VDNUM, 16));

            -- Block size for LBA adressing
            when x"9" =>
               qnice_data_o(7 + BLKSZ) <= '1';

            when x"A" =>
               qnice_data_o(VDNUM - 1 downto 0) <= drive_mounted_reg_qnice;

            when others =>
               null;
         end case;

      -- Window 0x0001 and onwards: window 1 = drive 0, window 2 = drive 1, ...
      elsif qnice_addr_i(27 downto 12) > x"0000" and qnice_addr_i(11 downto 4) = x"00" then
         case qnice_addr_i(3 downto 0) is
            -- sd_lba_i: low word
            when x"0" =>
               for i in 0 to VDNUM - 1 loop
                  if to_integer(unsigned(qnice_addr_i(19 downto 12))) = (i + 1) then
                     qnice_data_o <= sd_lba_i(i)(15 downto 0);
                  end if;
               end loop;

            -- sd_lba_i: high word
            when x"1" =>
               for i in 0 to VDNUM - 1 loop
                  if to_integer(unsigned(qnice_addr_i(19 downto 12))) = (i + 1) then
                     qnice_data_o <= sd_lba_i(i)(31 downto 16);
                  end if;
               end loop;

            -- sd_blk_cnt_i + 1 (because the input is too low by 1 we increase it)
            when x"2" =>
               for i in 0 to VDNUM - 1 loop
                  if to_integer(unsigned(qnice_addr_i(19 downto 12))) = (i + 1) then
                     qnice_data_o(6 downto 0) <= sd_blk_cnt_i_corrected(i);
                  end if;
               end loop;

            -- sd_lba_i in bytes: low word
            when x"3" =>
               for i in 0 to VDNUM - 1 loop
                  if to_integer(unsigned(qnice_addr_i(19 downto 12))) = (i + 1) then
                     qnice_data_o <= sd_lba_bytes(i)(15 downto 0);
                  end if;
               end loop;

            -- sd_lba_i in bytes: high word
            when x"4" =>
               for i in 0 to VDNUM - 1 loop
                  if to_integer(unsigned(qnice_addr_i(19 downto 12))) = (i + 1) then
                     qnice_data_o <= sd_lba_bytes(i)(31 downto 16);
                  end if;
               end loop;

            -- (sd_blk_cnt_i + 1) in bytes
            when x"5" =>
               for i in 0 to VDNUM - 1 loop
                  if to_integer(unsigned(qnice_addr_i(19 downto 12))) = (i + 1) then
                     qnice_data_o <= sd_blk_cnt_bytes(i)(15 downto 0);
                  end if;
               end loop;

            -- sd_lba_i in 4k window logic: number of 4k window
            when x"6" =>
               for i in 0 to VDNUM - 1 loop
                  if to_integer(unsigned(qnice_addr_i(19 downto 12))) = (i + 1) then
                     qnice_data_o <= sd_lba_4k_win(i);
                  end if;
               end loop;

            -- sd_lba_i in 4k window logic: offset within the window
            when x"7" =>
               for i in 0 to VDNUM - 1 loop
                  if to_integer(unsigned(qnice_addr_i(19 downto 12))) = (i + 1) then
                     qnice_data_o(11 downto 0) <= sd_lba_4k_offs(i);
                  end if;
               end loop;

            -- sd_rd_i
            when x"8" =>
               for i in 0 to VDNUM - 1 loop
                  if to_integer(unsigned(qnice_addr_i(19 downto 12))) = (i + 1) then
                     qnice_data_o(0) <= sd_rd_i(i);
                  end if;
               end loop;

            -- sd_wr_i
            when x"9" =>
               for i in 0 to VDNUM - 1 loop
                  if to_integer(unsigned(qnice_addr_i(19 downto 12))) = (i + 1) then
                     qnice_data_o(0) <= sd_wr_i(i);
                  end if;
               end loop;

            -- sd_ack_o
            when x"A" =>
               for i in 0 to VDNUM - 1 loop
                  if to_integer(unsigned(qnice_addr_i(19 downto 12))) = (i + 1) then
                     qnice_data_o(0) <= sd_ack(i);
                  end if;
               end loop;

            -- sd_buff_din_i
            when x"B" =>
               for i in 0 to VDNUM - 1 loop
                  if to_integer(unsigned(qnice_addr_i(19 downto 12))) = (i + 1) then
                     qnice_data_o(DW downto 0) <= sd_buff_din_i(i);
                  end if;
               end loop;

            -- cache_dirty_o
            when x"C" =>
               for i in 0 to VDNUM - 1 loop
                  if to_integer(unsigned(qnice_addr_i(19 downto 12))) = (i + 1) then
                     qnice_data_o(0) <= cache_dirty_r_qnice(i);
                  end if;
               end loop;

            -- cache_flushing_o
            when x"D" =>
               for i in 0 to VDNUM - 1 loop
                  if to_integer(unsigned(qnice_addr_i(19 downto 12))) = (i + 1) then
                     qnice_data_o(0) <= cache_flushing_r_qnice(i);
                  end if;
               end loop;

            -- Cache flush start signal
            when x"E" =>
               for i in 0 to VDNUM - 1 loop
                  if to_integer(unsigned(qnice_addr_i(19 downto 12))) = (i + 1) then
                     qnice_data_o(0) <= cache_flush_st_r_qnice(i);
                  end if;
               end loop;

            -- Delay in ms between last sd_wr_i and cache flush start signaling "start"
            when x"F" =>
               for i in 0 to VDNUM - 1 loop
                  if to_integer(unsigned(qnice_addr_i(19 downto 12))) = (i + 1) then
                     qnice_data_o <= std_logic_vector(cache_flush_de_r_qnice(i));
                  end if;
               end loop;

            when others =>
               null;
         end case;
      end if;
   end process;

end beh;
