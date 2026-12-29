-- Stub for the Xilinx XPM library (package xpm.vcomponents), so that GHDL and nvc can
-- analyze files that instantiate XPM macros as components. Generic and port names,
-- types and defaults follow the Xilinx documentation of the macros (UG974). The macros
-- that M2M uses also have small behavioral entities, so that a bench can simulate a
-- design with them. These are NOT timing-accurate models. See README.md for how to
-- compile it and for what the models do.
--
-- done by sy2002 in 2026 and licensed under GPL v3

library ieee;
use ieee.std_logic_1164.all;

package vcomponents is

   component xpm_cdc_async_rst is
      generic (
         DEST_SYNC_FF    : integer := 4;
         INIT_SYNC_FF    : integer := 0;
         RST_ACTIVE_HIGH : integer := 0
      );
      port (
         src_arst  : in  std_logic;
         dest_clk  : in  std_logic;
         dest_arst : out std_logic
      );
   end component xpm_cdc_async_rst;

   component xpm_cdc_sync_rst is
      generic (
         DEST_SYNC_FF   : integer := 4;
         INIT           : integer := 1;
         INIT_SYNC_FF   : integer := 0;
         SIM_ASSERT_CHK : integer := 0
      );
      port (
         src_rst  : in  std_logic;
         dest_clk : in  std_logic;
         dest_rst : out std_logic
      );
   end component xpm_cdc_sync_rst;

   component xpm_cdc_single is
      generic (
         DEST_SYNC_FF   : integer := 4;
         INIT_SYNC_FF   : integer := 0;
         SIM_ASSERT_CHK : integer := 0;
         SRC_INPUT_REG  : integer := 1
      );
      port (
         src_clk  : in  std_logic;
         src_in   : in  std_logic;
         dest_clk : in  std_logic;
         dest_out : out std_logic
      );
   end component xpm_cdc_single;

   component xpm_cdc_array_single is
      generic (
         DEST_SYNC_FF   : integer := 4;
         INIT_SYNC_FF   : integer := 0;
         SIM_ASSERT_CHK : integer := 0;
         SRC_INPUT_REG  : integer := 1;
         WIDTH          : integer := 2
      );
      port (
         src_clk  : in  std_logic;
         src_in   : in  std_logic_vector(WIDTH-1 downto 0);
         dest_clk : in  std_logic;
         dest_out : out std_logic_vector(WIDTH-1 downto 0)
      );
   end component xpm_cdc_array_single;

   component xpm_cdc_pulse is
      generic (
         DEST_SYNC_FF   : integer := 4;
         INIT_SYNC_FF   : integer := 0;
         REG_OUTPUT     : integer := 0;
         RST_USED       : integer := 1;
         SIM_ASSERT_CHK : integer := 0
      );
      port (
         src_clk    : in  std_logic;
         src_pulse  : in  std_logic;
         src_rst    : in  std_logic;
         dest_clk   : in  std_logic;
         dest_rst   : in  std_logic;
         dest_pulse : out std_logic
      );
   end component xpm_cdc_pulse;

   component xpm_cdc_gray is
      generic (
         DEST_SYNC_FF          : integer := 4;
         INIT_SYNC_FF          : integer := 0;
         REG_OUTPUT            : integer := 0;
         SIM_ASSERT_CHK        : integer := 0;
         SIM_LOSSLESS_GRAY_CHK : integer := 0;
         WIDTH                 : integer := 2
      );
      port (
         src_clk      : in  std_logic;
         src_in_bin   : in  std_logic_vector(WIDTH-1 downto 0);
         dest_clk     : in  std_logic;
         dest_out_bin : out std_logic_vector(WIDTH-1 downto 0)
      );
   end component xpm_cdc_gray;

   component xpm_cdc_handshake is
      generic (
         DEST_EXT_HSK   : integer := 1;
         DEST_SYNC_FF   : integer := 4;
         INIT_SYNC_FF   : integer := 0;
         SIM_ASSERT_CHK : integer := 0;
         SRC_SYNC_FF    : integer := 4;
         WIDTH          : integer := 1
      );
      port (
         src_clk  : in  std_logic;
         src_in   : in  std_logic_vector(WIDTH-1 downto 0);
         src_send : in  std_logic;
         src_rcv  : out std_logic;
         dest_clk : in  std_logic;
         dest_req : out std_logic;
         dest_ack : in  std_logic;
         dest_out : out std_logic_vector(WIDTH-1 downto 0)
      );
   end component xpm_cdc_handshake;

   component xpm_fifo_axis is
      generic (
         CDC_SYNC_STAGES     : integer := 2;
         CLOCKING_MODE       : string  := "common_clock";
         ECC_MODE            : string  := "no_ecc";
         FIFO_DEPTH          : integer := 2048;
         FIFO_MEMORY_TYPE    : string  := "auto";
         PACKET_FIFO         : string  := "false";
         PROG_EMPTY_THRESH   : integer := 10;
         PROG_FULL_THRESH    : integer := 10;
         RD_DATA_COUNT_WIDTH : integer := 1;
         RELATED_CLOCKS      : integer := 0;
         SIM_ASSERT_CHK      : integer := 0;
         TDATA_WIDTH         : integer := 32;
         TDEST_WIDTH         : integer := 1;
         TID_WIDTH           : integer := 1;
         TUSER_WIDTH         : integer := 1;
         USE_ADV_FEATURES    : string  := "1000";
         WR_DATA_COUNT_WIDTH : integer := 1
      );
      port (
         almost_empty_axis  : out std_logic;
         almost_full_axis   : out std_logic;
         dbiterr_axis       : out std_logic;
         m_axis_tdata       : out std_logic_vector(TDATA_WIDTH-1 downto 0);
         m_axis_tdest       : out std_logic_vector(TDEST_WIDTH-1 downto 0);
         m_axis_tid         : out std_logic_vector(TID_WIDTH-1 downto 0);
         m_axis_tkeep       : out std_logic_vector(TDATA_WIDTH/8-1 downto 0);
         m_axis_tlast       : out std_logic;
         m_axis_tstrb       : out std_logic_vector(TDATA_WIDTH/8-1 downto 0);
         m_axis_tuser       : out std_logic_vector(TUSER_WIDTH-1 downto 0);
         m_axis_tvalid      : out std_logic;
         prog_empty_axis    : out std_logic;
         prog_full_axis     : out std_logic;
         rd_data_count_axis : out std_logic_vector(RD_DATA_COUNT_WIDTH-1 downto 0);
         s_axis_tready      : out std_logic;
         sbiterr_axis       : out std_logic;
         wr_data_count_axis : out std_logic_vector(WR_DATA_COUNT_WIDTH-1 downto 0);
         injectdbiterr_axis : in  std_logic;
         injectsbiterr_axis : in  std_logic;
         m_aclk             : in  std_logic;
         m_axis_tready      : in  std_logic;
         s_aclk             : in  std_logic;
         s_aresetn          : in  std_logic;
         s_axis_tdata       : in  std_logic_vector(TDATA_WIDTH-1 downto 0);
         s_axis_tdest       : in  std_logic_vector(TDEST_WIDTH-1 downto 0);
         s_axis_tid         : in  std_logic_vector(TID_WIDTH-1 downto 0);
         s_axis_tkeep       : in  std_logic_vector(TDATA_WIDTH/8-1 downto 0);
         s_axis_tlast       : in  std_logic;
         s_axis_tstrb       : in  std_logic_vector(TDATA_WIDTH/8-1 downto 0);
         s_axis_tuser       : in  std_logic_vector(TUSER_WIDTH-1 downto 0);
         s_axis_tvalid      : in  std_logic
      );
   end component xpm_fifo_axis;

end package vcomponents;

-------------------------------------------------------------------------------
-- Behavioral entities
-------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;

entity xpm_cdc_async_rst is
   generic (
      DEST_SYNC_FF    : integer := 4;
      INIT_SYNC_FF    : integer := 0;
      RST_ACTIVE_HIGH : integer := 0
   );
   port (
      src_arst  : in  std_logic;
      dest_clk  : in  std_logic;
      dest_arst : out std_logic
   );
end entity xpm_cdc_async_rst;

architecture behav of xpm_cdc_async_rst is
   function act return std_logic is
   begin
      if RST_ACTIVE_HIGH = 1 then return '1'; else return '0'; end if;
   end function act;
   signal chain : std_logic_vector(DEST_SYNC_FF-1 downto 0) := (others => act);
begin
   process (dest_clk, src_arst)
   begin
      if src_arst = act then
         chain <= (others => act);
      elsif rising_edge(dest_clk) then
         chain <= chain(DEST_SYNC_FF-2 downto 0) & (not act);
      end if;
   end process;
   dest_arst <= chain(DEST_SYNC_FF-1);
end architecture behav;

library ieee;
use ieee.std_logic_1164.all;

entity xpm_cdc_single is
   generic (
      DEST_SYNC_FF   : integer := 4;
      INIT_SYNC_FF   : integer := 0;
      SIM_ASSERT_CHK : integer := 0;
      SRC_INPUT_REG  : integer := 1
   );
   port (
      src_clk  : in  std_logic;
      src_in   : in  std_logic;
      dest_clk : in  std_logic;
      dest_out : out std_logic
   );
end entity xpm_cdc_single;

architecture behav of xpm_cdc_single is
   signal chain : std_logic_vector(DEST_SYNC_FF-1 downto 0) := (others => '0');
begin
   process (dest_clk)
   begin
      if rising_edge(dest_clk) then
         chain <= chain(DEST_SYNC_FF-2 downto 0) & src_in;
      end if;
   end process;
   dest_out <= chain(DEST_SYNC_FF-1);
end architecture behav;

library ieee;
use ieee.std_logic_1164.all;

entity xpm_cdc_array_single is
   generic (
      DEST_SYNC_FF   : integer := 4;
      INIT_SYNC_FF   : integer := 0;
      SIM_ASSERT_CHK : integer := 0;
      SRC_INPUT_REG  : integer := 1;
      WIDTH          : integer := 2
   );
   port (
      src_clk  : in  std_logic;
      src_in   : in  std_logic_vector(WIDTH-1 downto 0);
      dest_clk : in  std_logic;
      dest_out : out std_logic_vector(WIDTH-1 downto 0)
   );
end entity xpm_cdc_array_single;

architecture behav of xpm_cdc_array_single is
   type chain_t is array (0 to DEST_SYNC_FF-1) of std_logic_vector(WIDTH-1 downto 0);
   signal chain : chain_t := (others => (others => '0'));
begin
   process (dest_clk)
   begin
      if rising_edge(dest_clk) then
         chain(0) <= src_in;
         for i in 1 to DEST_SYNC_FF-1 loop
            chain(i) <= chain(i-1);
         end loop;
      end if;
   end process;
   dest_out <= chain(DEST_SYNC_FF-1);
end architecture behav;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity xpm_fifo_axis is
   generic (
      CDC_SYNC_STAGES     : integer := 2;
      CLOCKING_MODE       : string  := "common_clock";
      ECC_MODE            : string  := "no_ecc";
      FIFO_DEPTH          : integer := 2048;
      FIFO_MEMORY_TYPE    : string  := "auto";
      PACKET_FIFO         : string  := "false";
      PROG_EMPTY_THRESH   : integer := 10;
      PROG_FULL_THRESH    : integer := 10;
      RD_DATA_COUNT_WIDTH : integer := 1;
      RELATED_CLOCKS      : integer := 0;
      SIM_ASSERT_CHK      : integer := 0;
      TDATA_WIDTH         : integer := 32;
      TDEST_WIDTH         : integer := 1;
      TID_WIDTH           : integer := 1;
      TUSER_WIDTH         : integer := 1;
      USE_ADV_FEATURES    : string  := "1000";
      WR_DATA_COUNT_WIDTH : integer := 1
   );
   port (
      almost_empty_axis  : out std_logic;
      almost_full_axis   : out std_logic;
      dbiterr_axis       : out std_logic;
      m_axis_tdata       : out std_logic_vector(TDATA_WIDTH-1 downto 0);
      m_axis_tdest       : out std_logic_vector(TDEST_WIDTH-1 downto 0);
      m_axis_tid         : out std_logic_vector(TID_WIDTH-1 downto 0);
      m_axis_tkeep       : out std_logic_vector(TDATA_WIDTH/8-1 downto 0);
      m_axis_tlast       : out std_logic;
      m_axis_tstrb       : out std_logic_vector(TDATA_WIDTH/8-1 downto 0);
      m_axis_tuser       : out std_logic_vector(TUSER_WIDTH-1 downto 0);
      m_axis_tvalid      : out std_logic;
      prog_empty_axis    : out std_logic;
      prog_full_axis     : out std_logic;
      rd_data_count_axis : out std_logic_vector(RD_DATA_COUNT_WIDTH-1 downto 0);
      s_axis_tready      : out std_logic;
      sbiterr_axis       : out std_logic;
      wr_data_count_axis : out std_logic_vector(WR_DATA_COUNT_WIDTH-1 downto 0);
      injectdbiterr_axis : in  std_logic;
      injectsbiterr_axis : in  std_logic;
      m_aclk             : in  std_logic;
      m_axis_tready      : in  std_logic;
      s_aclk             : in  std_logic;
      s_aresetn          : in  std_logic;
      s_axis_tdata       : in  std_logic_vector(TDATA_WIDTH-1 downto 0);
      s_axis_tdest       : in  std_logic_vector(TDEST_WIDTH-1 downto 0);
      s_axis_tid         : in  std_logic_vector(TID_WIDTH-1 downto 0);
      s_axis_tkeep       : in  std_logic_vector(TDATA_WIDTH/8-1 downto 0);
      s_axis_tlast       : in  std_logic;
      s_axis_tstrb       : in  std_logic_vector(TDATA_WIDTH/8-1 downto 0);
      s_axis_tuser       : in  std_logic_vector(TUSER_WIDTH-1 downto 0);
      s_axis_tvalid      : in  std_logic
   );
end entity xpm_fifo_axis;

-- A FIFO of FIFO_DEPTH words between two clocks. Each side sees the pointer of the
-- other side late, after a synchronizer of CDC_SYNC_STAGES registers.
--
-- The reset passes a synchronizer, too, before it does anything. Until then the FIFO
-- still says that it is ready, and the words that it takes in this time are lost. Then
-- the reset travels to the reading side and back, and the FIFO takes no data until it
-- has returned. README.md describes what this means for a design.
architecture behav of xpm_fifo_axis is

   constant C_COMMON : boolean := CLOCKING_MODE = "common_clock";

   type mem_t is array (0 to FIFO_DEPTH-1) of std_logic_vector(TDATA_WIDTH-1 downto 0);
   type keep_t is array (0 to FIFO_DEPTH-1) of std_logic_vector(TDATA_WIDTH/8-1 downto 0);
   type user_t is array (0 to FIFO_DEPTH-1) of std_logic_vector(TUSER_WIDTH-1 downto 0);
   type id_t   is array (0 to FIFO_DEPTH-1) of std_logic_vector(TID_WIDTH-1 downto 0);
   type dest_t is array (0 to FIFO_DEPTH-1) of std_logic_vector(TDEST_WIDTH-1 downto 0);
   type sync_t is array (0 to CDC_SYNC_STAGES) of natural;

   signal mem_data    : mem_t;
   signal mem_keep    : keep_t;
   signal mem_strb    : keep_t;
   signal mem_user    : user_t;
   signal mem_id      : id_t;
   signal mem_dest    : dest_t;
   signal mem_last    : std_logic_vector(0 to FIFO_DEPTH-1);

   -- writing side
   signal wr_count    : natural := 0;                 -- words written since the last reset
   signal wr_rd_sync  : sync_t := (others => 0);
   signal wr_fill     : natural;
   signal wr_rst_n    : std_logic_vector(CDC_SYNC_STAGES downto 0) := (others => '0');
   signal wr_reset    : std_logic := '1';             -- request to the reading side
   signal wr_ack_sync : std_logic_vector(CDC_SYNC_STAGES downto 0) := (others => '0');

   -- reading side
   signal rd_count    : natural := 0;                 -- words read since the last reset
   signal rd_wr_sync  : sync_t := (others => 0);
   signal rd_fill     : natural;
   signal rd_rst_sync : std_logic_vector(CDC_SYNC_STAGES downto 0) := (others => '0');
   signal rd_index    : natural range 0 to FIFO_DEPTH-1;

begin

   wr_fill            <= wr_count - wr_rd_sync(CDC_SYNC_STAGES);
   s_axis_tready      <= '1' when wr_reset = '0' and wr_ack_sync(CDC_SYNC_STAGES) = '0' and
                                  wr_fill < FIFO_DEPTH else '0';
   wr_data_count_axis <= std_logic_vector(to_unsigned(wr_fill mod 2**WR_DATA_COUNT_WIDTH, WR_DATA_COUNT_WIDTH));
   almost_full_axis   <= '1' when wr_fill >= FIFO_DEPTH-1 else '0';
   prog_full_axis     <= '1' when wr_fill >= PROG_FULL_THRESH else '0';

   wr_proc : process (s_aclk)
   begin
      if rising_edge(s_aclk) then
         if s_axis_tvalid = '1' and s_axis_tready = '1' then
            mem_data(wr_count mod FIFO_DEPTH) <= s_axis_tdata;
            mem_keep(wr_count mod FIFO_DEPTH) <= s_axis_tkeep;
            mem_strb(wr_count mod FIFO_DEPTH) <= s_axis_tstrb;
            mem_user(wr_count mod FIFO_DEPTH) <= s_axis_tuser;
            mem_id(wr_count mod FIFO_DEPTH)   <= s_axis_tid;
            mem_dest(wr_count mod FIFO_DEPTH) <= s_axis_tdest;
            mem_last(wr_count mod FIFO_DEPTH) <= s_axis_tlast;
            wr_count <= wr_count + 1;
         end if;

         wr_rst_n    <= wr_rst_n(CDC_SYNC_STAGES-1 downto 0) & s_aresetn;
         wr_rd_sync  <= rd_count & wr_rd_sync(0 to CDC_SYNC_STAGES-1);
         wr_ack_sync <= wr_ack_sync(CDC_SYNC_STAGES-1 downto 0) & rd_rst_sync(CDC_SYNC_STAGES);

         if wr_reset = '1' then
            if wr_ack_sync(CDC_SYNC_STAGES) = '1' and wr_rst_n(CDC_SYNC_STAGES) = '1' then
               wr_reset <= '0';
            end if;
         elsif wr_ack_sync(CDC_SYNC_STAGES) = '0' and wr_rst_n(CDC_SYNC_STAGES) = '0' then
            -- while the last reset still returns, the FIFO is empty and needs no new one
            wr_reset   <= '1';
            wr_count   <= 0;
            wr_rd_sync <= (others => 0);
         end if;
         if wr_reset = '1' then
            wr_rd_sync <= (others => 0);
         end if;
      end if;
   end process wr_proc;

   rd_fill            <= rd_wr_sync(CDC_SYNC_STAGES) - rd_count;
   m_axis_tvalid      <= '1' when rd_fill > 0 else '0';
   rd_data_count_axis <= std_logic_vector(to_unsigned(rd_fill mod 2**RD_DATA_COUNT_WIDTH, RD_DATA_COUNT_WIDTH));
   almost_empty_axis  <= '1' when rd_fill <= 1 else '0';
   prog_empty_axis    <= '1' when rd_fill <= PROG_EMPTY_THRESH else '0';
   sbiterr_axis       <= '0';
   dbiterr_axis       <= '0';

   rd_index     <= rd_count mod FIFO_DEPTH;
   m_axis_tdata <= mem_data(rd_index) when rd_fill > 0 else (others => 'X');
   m_axis_tkeep <= mem_keep(rd_index) when rd_fill > 0 else (others => 'X');
   m_axis_tstrb <= mem_strb(rd_index) when rd_fill > 0 else (others => 'X');
   m_axis_tuser <= mem_user(rd_index) when rd_fill > 0 else (others => 'X');
   m_axis_tid   <= mem_id(rd_index)   when rd_fill > 0 else (others => 'X');
   m_axis_tdest <= mem_dest(rd_index) when rd_fill > 0 else (others => 'X');
   m_axis_tlast <= mem_last(rd_index) when rd_fill > 0 else 'X';

   -- With a common clock the macro uses s_aclk for both sides. A copy of the clock in a
   -- signal of its own would be one delta cycle late, so the process looks at both.
   rd_proc : process (s_aclk, m_aclk)
   begin
      if (C_COMMON and rising_edge(s_aclk)) or (not C_COMMON and rising_edge(m_aclk)) then
         if m_axis_tvalid = '1' and m_axis_tready = '1' then
            rd_count <= rd_count + 1;
         end if;

         rd_wr_sync  <= wr_count & rd_wr_sync(0 to CDC_SYNC_STAGES-1);
         rd_rst_sync <= rd_rst_sync(CDC_SYNC_STAGES-1 downto 0) & wr_reset;

         if rd_rst_sync(CDC_SYNC_STAGES-1) = '1' then
            rd_count   <= 0;
            rd_wr_sync <= (others => 0);
         end if;
      end if;
   end process rd_proc;

end architecture behav;
