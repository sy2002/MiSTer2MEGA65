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

-- A FIFO between two clocks that shows its words with the same clock cycles as the macro: the
-- registers and the synchronizers are those of the macro, and everything else is simpler.
--
-- The writing side sees the pointer of the reading side late, and the other way round. Two more
-- registers follow the memory on the reading side, so that the next word is always there.
--
-- The reset passes a synchronizer, too, before it does anything. Until then the FIFO still says
-- that it is ready, and the words that it takes in this time are lost. Then the reset travels to
-- the reading side and back, twice, and the FIFO takes no data until it has returned.
-- README.md describes what this means for a design.
architecture behav of xpm_fifo_axis is

   constant C_COMMON : boolean := CLOCKING_MODE = "common_clock" or CLOCKING_MODE = "COMMON_CLOCK";

   function reset_stages return natural is
   begin
      if C_COMMON then
         return 4;                                    -- whatever CDC_SYNC_STAGES says
      end if;
      return CDC_SYNC_STAGES;
   end function reset_stages;

   function log2(value : natural) return natural is
      variable result : natural := 0;
   begin
      while 2**result < value loop
         result := result + 1;
      end loop;
      return result;
   end function log2;

   -- The digits of USE_ADV_FEATURES switch the optional outputs on. An output that is off is '0'.
   function feature(bit_no : natural) return boolean is
      constant C_DIGIT : character := USE_ADV_FEATURES(USE_ADV_FEATURES'high - bit_no / 4);
      variable value   : natural;
   begin
      case C_DIGIT is
         when '0' to '9' => value := character'pos(C_DIGIT) - character'pos('0');
         when 'a' to 'f' => value := character'pos(C_DIGIT) - character'pos('a') + 10;
         when 'A' to 'F' => value := character'pos(C_DIGIT) - character'pos('A') + 10;
         when others     => value := 0;
      end case;
      return (value / 2**(bit_no mod 4)) mod 2 = 1;
   end function feature;

   -- The macro shows the upper bits of a count, if the port is too narrow for all of them
   constant C_COUNT_WIDTH : natural := log2(FIFO_DEPTH) + 1;
   function upper_bits(count, width : natural) return std_logic_vector is
      constant C_BITS : std_logic_vector(C_COUNT_WIDTH-1 downto 0) := std_logic_vector(to_unsigned(count, C_COUNT_WIDTH));
   begin
      return C_BITS(C_COUNT_WIDTH-1 downto C_COUNT_WIDTH-width);
   end function upper_bits;

   -- Pointers count to twice the depth, so that a full FIFO differs from an empty one
   constant C_WRAP : natural := 2 * FIFO_DEPTH;
   subtype pointer_t is natural range 0 to C_WRAP-1;
   type pointers_t is array (natural range <>) of pointer_t;

   subtype word_t is std_logic_vector(TDATA_WIDTH + 2 * (TDATA_WIDTH/8) + TID_WIDTH + TDEST_WIDTH + TUSER_WIDTH downto 0);
   type memory_t is array (0 to FIFO_DEPTH-1) of word_t;
   signal memory      : memory_t;

   -- writing side
   signal rst_sync    : std_logic_vector(reset_stages-1 downto 0) := (others => '0');
   signal power_on    : std_logic_vector(1 downto 0) := "11";
   signal reset       : std_logic;                    -- s_aresetn behind its synchronizer
   type wr_state_t is (IDLE, ASKING, LEAVING, RETURNED, REPEAT);
   signal wr_state    : wr_state_t := IDLE;
   signal repeated    : std_logic := '0';
   signal request     : std_logic := '0';             -- to the reading side
   signal busy_reg    : std_logic := '0';
   signal busy_tail   : std_logic_vector(2 downto 0) := "000";
   signal busy        : std_logic;
   signal busy_d      : std_logic := '0';
   signal answer_sync : std_logic_vector(CDC_SYNC_STAGES-1 downto 0) := (others => '0');
   signal full        : std_logic := '1';
   signal wr_en       : std_logic;
   signal wr_ptr      : pointer_t := 0;
   signal wr_ptr_out  : pointer_t := 0;               -- register in front of the synchronizer
   signal rd_ptr_sync : pointers_t(0 to CDC_SYNC_STAGES-1) := (others => 0);
   signal rd_ptr_seen : pointer_t := 0;
   signal taken_sync  : pointers_t(0 to CDC_SYNC_STAGES-1) := (others => 0);
   signal taken_seen  : pointer_t := 0;
   signal wr_fill     : pointer_t := 0;

   -- reading side
   signal request_sync : std_logic_vector(CDC_SYNC_STAGES-1 downto 0) := (others => '0');
   type rd_state_t is (IDLE, START, HOLD, LEAVE);
   signal rd_state    : rd_state_t := IDLE;
   signal rd_reset_reg : std_logic := '0';
   signal rd_reset    : std_logic;
   signal empty       : std_logic := '1';             -- the memory, without the two registers
   signal rd_en       : std_logic;
   signal rd_ptr      : pointer_t := 0;
   signal rd_ptr_out  : pointer_t := 0;
   signal wr_ptr_sync : pointers_t(0 to CDC_SYNC_STAGES+1) := (others => 0);
   signal wr_ptr_seen : pointer_t := 0;
   signal wr_ptr_late : pointer_t := 0;               -- two clocks later, for the count
   signal valid_1     : std_logic := '0';             -- register at the output of the memory
   signal valid_2     : std_logic := '0';             -- register at the output of the FIFO
   signal word_1      : word_t;
   signal word_2      : word_t;
   signal word_out    : word_t;
   signal taken       : pointer_t;                    -- words that have left the FIFO
   signal taken_out   : pointer_t := 0;
   signal rd_fill     : pointer_t := 0;
   signal rd_count    : pointer_t;

begin

   ----------------------------------------------------------------------------------
   -- Reset
   ----------------------------------------------------------------------------------

   reset <= rst_sync(rst_sync'high) or power_on(1);

   wr_reset_proc : process (s_aclk)
   begin
      if rising_edge(s_aclk) then
         power_on    <= power_on(0) & '0';
         rst_sync    <= rst_sync(rst_sync'high-1 downto 0) & not s_aresetn;
         answer_sync <= answer_sync(answer_sync'high-1 downto 0) & rd_reset;

         -- with a common clock
         if reset = '1' then
            busy_tail <= "111";
         else
            busy_tail <= busy_tail(1 downto 0) & '0';
         end if;

         -- with two clocks
         busy_reg <= '1';
         request  <= '0';
         case wr_state is
            when IDLE =>
               busy_reg <= reset;
               request  <= reset;
               if reset = '1' then
                  wr_state <= ASKING;
               end if;
            when ASKING =>
               request <= '1';
               if reset = '0' and answer_sync(answer_sync'high) = '1' then
                  wr_state <= LEAVING;
               end if;
            when LEAVING =>
               if reset = '1' then
                  wr_state <= ASKING;
               elsif answer_sync(answer_sync'high) = '0' then
                  wr_state <= RETURNED;
               end if;
            when RETURNED =>
               if reset = '1' then
                  wr_state <= ASKING;
               elsif repeated = '0' then
                  wr_state <= REPEAT;
               else
                  wr_state <= IDLE;
               end if;
            when REPEAT =>
               request  <= '1';
               wr_state <= ASKING;
         end case;
         if reset = '1' then
            repeated <= '0';
         elsif wr_state = REPEAT then
            repeated <= '1';
         end if;
         busy_d <= busy;
      end if;
   end process wr_reset_proc;

   busy <= (reset or busy_tail(2)) when C_COMMON else busy_reg;

   rd_reset_proc : process (m_aclk)
   begin
      if rising_edge(m_aclk) then
         request_sync <= request_sync(request_sync'high-1 downto 0) & request;
         rd_reset_reg <= '0';
         case rd_state is
            when IDLE =>
               rd_reset_reg <= request_sync(request_sync'high);
               if request_sync(request_sync'high) = '1' then
                  rd_state <= START;
               end if;
            when START =>
               rd_reset_reg <= '1';
               rd_state     <= HOLD;
            when HOLD =>
               rd_reset_reg <= '1';
               if request_sync(request_sync'high) = '0' then
                  rd_state <= LEAVE;
               end if;
            when LEAVE =>
               rd_state <= IDLE;
         end case;
      end if;
   end process rd_reset_proc;

   rd_reset <= busy when C_COMMON else rd_reset_reg;

   ----------------------------------------------------------------------------------
   -- Writing side
   ----------------------------------------------------------------------------------

   s_axis_tready <= not full and not busy;
   wr_en         <= s_axis_tvalid and not full and not busy and not busy_d;

   wr_sync_proc : process (s_aclk)
   begin
      if rising_edge(s_aclk) then
         wr_ptr_out  <= wr_ptr;
         rd_ptr_sync <= rd_ptr_out & rd_ptr_sync(0 to rd_ptr_sync'high-1);
         taken_sync  <= taken_out & taken_sync(0 to taken_sync'high-1);
         if wr_en = '1' then
            memory(wr_ptr mod FIFO_DEPTH) <= s_axis_tlast & s_axis_tuser & s_axis_tdest & s_axis_tid & s_axis_tkeep &
                                             s_axis_tstrb & s_axis_tdata;
         end if;
      end if;
   end process wr_sync_proc;

   wr_proc : process (s_aclk, busy)
      variable next_ptr : pointer_t;
   begin
      if busy = '1' then
         full        <= '1';
         wr_ptr      <= 0;
         rd_ptr_seen <= 0;
         taken_seen  <= 0;
         wr_fill     <= 0;
      elsif rising_edge(s_aclk) then
         next_ptr := wr_ptr;
         if wr_en = '1' then
            next_ptr := (wr_ptr + 1) mod C_WRAP;
         end if;
         wr_ptr <= next_ptr;

         if C_COMMON then
            -- all words fit into the memory
            full <= '0';
            if (rd_en = '0' and (next_ptr + FIFO_DEPTH) mod C_WRAP = rd_ptr) then
               full <= '1';
            end if;
            wr_fill <= (wr_ptr + C_WRAP - taken) mod C_WRAP;
         else
            -- one place of the memory stays free
            full <= '0';
            if (next_ptr + 1) mod FIFO_DEPTH = rd_ptr_seen mod FIFO_DEPTH then
               full <= '1';
            end if;
            wr_fill <= (wr_ptr + C_WRAP - taken_seen) mod C_WRAP;
         end if;
         rd_ptr_seen <= rd_ptr_sync(rd_ptr_sync'high);
         taken_seen  <= taken_sync(taken_sync'high);
      end if;
   end process wr_proc;

   wr_data_count_axis <= upper_bits(wr_fill, WR_DATA_COUNT_WIDTH) when feature(2) else (others => '0');
   prog_full_axis     <= '1' when feature(1) and (wr_fill >= PROG_FULL_THRESH or busy = '1') else '0';
   almost_full_axis   <= '1' when feature(3) and (wr_fill >= FIFO_DEPTH-1 or busy = '1') else '0';

   ----------------------------------------------------------------------------------
   -- Reading side
   ----------------------------------------------------------------------------------

   -- A word moves on when the register behind it is free or gets free in this clock
   rd_en <= '1' when empty = '0' and (valid_1 = '0' or valid_2 = '0' or m_axis_tready = '1') else '0';
   taken <= (rd_ptr + C_WRAP - 2) mod C_WRAP when valid_1 = '1' and valid_2 = '1' else
            (rd_ptr + C_WRAP - 1) mod C_WRAP when valid_1 = '1' or valid_2 = '1' else rd_ptr;

   -- With a common clock the macro uses s_aclk for both sides. A copy of the clock in a
   -- signal of its own would be one delta cycle late, so the processes look at both.
   rd_sync_proc : process (s_aclk, m_aclk)
   begin
      if (C_COMMON and rising_edge(s_aclk)) or (not C_COMMON and rising_edge(m_aclk)) then
         rd_ptr_out  <= rd_ptr;
         taken_out   <= taken;
         wr_ptr_sync <= wr_ptr_out & wr_ptr_sync(0 to wr_ptr_sync'high-1);
         if rd_en = '1' then
            word_1 <= memory(rd_ptr mod FIFO_DEPTH);
         end if;
         if valid_1 = '1' and (valid_2 = '0' or m_axis_tready = '1') then
            word_2 <= word_1;
         end if;
      end if;
   end process rd_sync_proc;

   rd_proc : process (s_aclk, m_aclk, rd_reset)
      variable next_ptr : pointer_t;
      variable wr_next  : pointer_t;
   begin
      if rd_reset = '1' then
         empty       <= '1';
         rd_ptr      <= 0;
         wr_ptr_seen <= 0;
         wr_ptr_late <= 0;
         valid_1     <= '0';
         valid_2     <= '0';
         rd_fill     <= 0;
      elsif (C_COMMON and rising_edge(s_aclk)) or (not C_COMMON and rising_edge(m_aclk)) then
         next_ptr := rd_ptr;
         if rd_en = '1' then
            next_ptr := (rd_ptr + 1) mod C_WRAP;
         end if;
         rd_ptr <= next_ptr;

         valid_2 <= valid_1 or (valid_2 and not m_axis_tready);
         valid_1 <= rd_en or (valid_1 and valid_2 and not m_axis_tready);

         if C_COMMON then
            wr_next := wr_ptr;
            if wr_en = '1' then
               wr_next := (wr_ptr + 1) mod C_WRAP;
            end if;
            rd_fill <= (wr_ptr + C_WRAP - taken) mod C_WRAP;
         else
            wr_next := wr_ptr_seen;
            rd_fill <= (wr_ptr_late + C_WRAP - taken) mod C_WRAP;
         end if;
         empty <= '0';
         if next_ptr = wr_next then
            empty <= '1';
         end if;
         if valid_1 = '0' and valid_2 = '0' then
            rd_fill <= 0;
         end if;
         wr_ptr_seen <= wr_ptr_sync(CDC_SYNC_STAGES-1);
         wr_ptr_late <= wr_ptr_sync(CDC_SYNC_STAGES+1);
      end if;
   end process rd_proc;

   m_axis_tvalid <= valid_2;
   (m_axis_tlast, m_axis_tuser, m_axis_tdest, m_axis_tid, m_axis_tkeep, m_axis_tstrb, m_axis_tdata) <= word_out;
   word_out      <= word_2 when valid_2 = '1' else (others => 'X');

   rd_count           <= rd_fill when valid_1 = '1' or valid_2 = '1' else 0;
   rd_data_count_axis <= upper_bits(rd_count, RD_DATA_COUNT_WIDTH) when feature(10) else (others => '0');
   prog_empty_axis    <= '1' when feature(9) and rd_count <= PROG_EMPTY_THRESH else '0';
   almost_empty_axis  <= '1' when feature(11) and rd_count <= 1 else '0';
   sbiterr_axis       <= '0';
   dbiterr_axis       <= '0';

end architecture behav;
