-------------------------------------------------------------------------------
-- Description: This module implements a single-line read-ahead (prefetch) buffer using the
-- Avalon Memory-Mapped (AVM) bus interface.
--
-- Behavior:
--   On a read miss, the module fetches G_CACHE_SIZE words starting from the
--   requested address and fills the internal buffer. The first word(s) of the
--   burst are forwarded to the client as they arrive.
--
--   On a read hit, data is served directly from the buffer in a single cycle.
--   Multi-word reads (burstcount > 1) always bypass the cache and trigger a
--   full-line fetch.  As fill data arrives from memory, the first
--   'burstcount' words are forwarded to the client in-order.  If the client's
--   burst spans more than G_CACHE_SIZE words, the module chains additional
--   G_CACHE_SIZE-word fetches (continuation reads) until all requested words
--   have been delivered.
--
--   When the client reads past the midpoint of the buffer, the module performs
--   a sliding-window operation: the upper half of the buffer is shifted into
--   the lower half, the base address advances by G_CACHE_SIZE/2, and a
--   speculative read of G_CACHE_SIZE/2 new words is issued to fill the upper
--   half. So a client that reads sequentially rarely has to wait.
--
--   Writes are passed through to the master bus. If a single-word write falls
--   within the currently cached region, the buffer is updated (write-through)
--   with byte-enable granularity. If a write burst overlaps the currently cached
--   region, the buffer is invalidated instead.
--
--   There is no external mechanism to invalidate the cache on request. In other
--   words, it is assumed that no other master writes to the memory region of
--   the client at any time.
--
-- Rules for using it (MiSTer2MEGA65 issue #71):
--
--   1. An avm_fifo between this cache and the memory needs a G_RD_DEPTH of at
--      least two times G_CACHE_SIZE. The memory delivers the whole line without
--      a pause and avm_fifo cannot stop it, so a word that finds the FIFO full
--      is lost. The cache then waits for the rest of its line forever.
--
--   2. The window slides only on a read that has the most significant byte
--      enable set, so that a client which fetches a word as two bytes finds
--      both in the buffer. A client that only ever uses the lower byte lane
--      gets correct data, but no read-ahead: it waits for a new line each time
--      it reaches the end of the buffer. Such a client should set all byte
--      enables when it reads. The cache returns the whole word in any case.
--
--   3. The client has to take waitrequest at the rising edge of clk_i. After a read
--      that slides the window, a client that still shows the address of this read
--      sees readdatavalid and waitrequest both at '1': here is your answer, but no
--      new request yet. (A client that already asks for the next word is accepted in
--      this cycle.) A client that works on the other clock edge and looks at
--      waitrequest half a cycle later takes this for "not accepted" and sends the
--      same read again. The word has just left the buffer, so a whole line is
--      fetched again. And when waitrequest falls, such a client takes its request
--      back before the cache has seen it, and waits forever for the data.
--      qnice2hyperram works on the falling edge, but takes waitrequest at the
--      rising edge. Even so, this cache does not belong between qnice2hyperram and
--      its avm_fifo, because the reset button resets the HyperRAM and not QNICE. If
--      this happens in the middle of a line, the cache waits for the rest of the
--      line forever. It takes no other request meanwhile, so the watchdog of
--      qnice2hyperram cannot help, and QNICE stands still. To reset the cache, too,
--      is no way out: a line that still waits in the avm_fifo comes after the reset,
--      and the cache takes it for the next line that it asks for.
--
-- Bus interfaces:
--   s_* : Avalon-MM slave  (toward the client / upstream master)
--   m_* : Avalon-MM master (toward the memory / downstream slave)
--
-- Created by Michael Jørgensen in 2022 (mjoergen.github.io/HyperRAM).
-- Changed by Michael Jørgensen in 2026 for C64MEGA65 (GitHub issue #243).
--
-- SPDX-License-Identifier: MIT
-------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity avm_cache is
   generic (
      G_CACHE_SIZE   : natural;      -- Number of words in the buffer (must be even for sliding window)
      G_ADDRESS_SIZE : natural;      -- Address width in bits
      G_DATA_SIZE    : natural;      -- Data word width in bits
      G_BURST_BITS   : natural := 8  -- Number of bits in the *_burstcount_* ports
   );
   port (
      clk_i                 : in    std_logic;
      rst_i                 : in    std_logic;

      -- Avalon-MM slave interface (client-facing)
      s_avm_waitrequest_o   : out   std_logic;
      s_avm_write_i         : in    std_logic;
      s_avm_read_i          : in    std_logic;
      s_avm_address_i       : in    std_logic_vector(G_ADDRESS_SIZE - 1 downto 0);
      s_avm_writedata_i     : in    std_logic_vector(G_DATA_SIZE - 1 downto 0);
      s_avm_byteenable_i    : in    std_logic_vector(G_DATA_SIZE / 8 - 1 downto 0);
      s_avm_burstcount_i    : in    std_logic_vector(G_BURST_BITS - 1 downto 0);
      s_avm_readdata_o      : out   std_logic_vector(G_DATA_SIZE - 1 downto 0);
      s_avm_readdatavalid_o : out   std_logic;

      -- Avalon-MM master interface (memory-facing)
      m_avm_waitrequest_i   : in    std_logic;
      m_avm_write_o         : out   std_logic;
      m_avm_read_o          : out   std_logic;
      m_avm_address_o       : out   std_logic_vector(G_ADDRESS_SIZE - 1 downto 0);
      m_avm_writedata_o     : out   std_logic_vector(G_DATA_SIZE - 1 downto 0);
      m_avm_byteenable_o    : out   std_logic_vector(G_DATA_SIZE / 8 - 1 downto 0);
      m_avm_burstcount_o    : out   std_logic_vector(G_BURST_BITS - 1 downto 0);
      m_avm_readdata_i      : in    std_logic_vector(G_DATA_SIZE - 1 downto 0);
      m_avm_readdatavalid_i : in    std_logic
   );
end entity avm_cache;

architecture synthesis of avm_cache is

   type mem_t is array (0 to G_CACHE_SIZE-1) of std_logic_vector(G_DATA_SIZE-1 downto 0);
   type t_state is (IDLE_ST, READING_ST);

   ---------------------------------------------------------------------------
   -- Registers
   ---------------------------------------------------------------------------
   signal cache_data    : mem_t;                                        -- Buffer storage (one contiguous line of G_CACHE_SIZE words)
   signal cache_addr    : std_logic_vector(G_ADDRESS_SIZE-1 downto 0);  -- Base address of the currently cached region
   signal cache_count   : natural range 0 to G_CACHE_SIZE;              -- Number of valid words received so far (0 = empty, G_CACHE_SIZE = full)
   signal rd_burstcount : std_logic_vector(G_BURST_BITS-1 downto 0);    -- Remaining words to forward to the client for the current read burst.
   -- Loaded from s_avm_burstcount_i on a read miss.  Decremented each
   -- cycle a word is forwarded via s_avm_readdatavalid_o.  When a cache
   -- fill completes and rd_burstcount > 1 (accounting for the word
   -- forwarded in the same cycle), a continuation read is issued to
   -- fetch the next G_CACHE_SIZE words.

   signal state : t_state := IDLE_ST;

   ---------------------------------------------------------------------------
   -- Combinatorial signals
   ---------------------------------------------------------------------------
   signal cache_offset_s : std_logic_vector(G_ADDRESS_SIZE-1 downto 0); -- Offset of the requested address relative to cache_addr
   signal cache_rd_hit_s : std_logic;                                   -- Read hit indicator
   signal cache_wr_hit_s : std_logic;                                   -- Write hit indicator (for write-through update)
   signal cache_wr_inv_s : std_logic;                                   -- Write burst overlaps the buffer (invalidate)
   signal cache_valid_s  : natural range 0 to G_CACHE_SIZE;             -- Number of valid words, including a word arriving this cycle
   signal cache_filled_s : std_logic;                                   -- Pulses high for one cycle when the last fill word arrives

begin

   -- Compile-Time Validation of G_CACHE_SIZE
   assert G_CACHE_SIZE >= 2 and G_CACHE_SIZE mod 2 = 0
      report "G_CACHE_SIZE must be even and >= 2"
      severity failure;
   assert real(G_CACHE_SIZE) < 2.0 ** G_ADDRESS_SIZE
      report "G_CACHE_SIZE must be < 2**G_ADDRESS_SIZE"
      severity failure;
   assert G_CACHE_SIZE < 2 ** G_BURST_BITS
      report "G_CACHE_SIZE must be < 2**G_BURST_BITS"
      severity failure;

   -- Compile-Time Validation of G_DATA_SIZE
   assert G_DATA_SIZE >= 8
      report "G_DATA_SIZE must be >= 8"
      severity failure;
   assert G_DATA_SIZE mod 8 = 0
      report "G_DATA_SIZE must be a multiple of 8"
      severity failure;


   ---------------------------------------------------------------------------
   -- cache_filled_s: Asserted for exactly one cycle when the final word of
   -- a cache fill burst is received from the master bus.
   ---------------------------------------------------------------------------
   cache_filled_s      <= '1' when state = READING_ST and m_avm_readdatavalid_i = '1' and cache_count = G_CACHE_SIZE - 1 else
                          '0';

   ---------------------------------------------------------------------------
   -- Read hit detection (single-word reads only; burst reads always miss):
   --   Case 1: The requested word is already stored in the buffer
   --           (offset < count, i.e. it was received in a previous cycle).
   --   Case 2: The requested word is arriving from memory this very cycle
   --           (offset = count and readdatavalid is asserted now).
   --           This is a same-cycle forwarding optimization.
   ---------------------------------------------------------------------------
   cache_rd_hit_s      <= '1' when s_avm_read_i = '1' and unsigned(s_avm_burstcount_i) = 1 and unsigned(cache_offset_s) < cache_count else
                          '1' when s_avm_read_i = '1' and unsigned(s_avm_burstcount_i) = 1 and unsigned(cache_offset_s) = cache_count and
                                   cache_count < G_CACHE_SIZE and m_avm_readdatavalid_i = '1' else
                          '0';

   ---------------------------------------------------------------------------
   -- Write hit detection (single-word writes only):
   --   The write address falls within the currently valid cached region.
   --   Used to perform a write-through update of the buffer contents.
   ---------------------------------------------------------------------------
   cache_wr_hit_s      <= '1' when s_avm_write_i = '1' and unsigned(s_avm_burstcount_i) = 1 and unsigned(cache_offset_s) < cache_count else
                          '1' when s_avm_write_i = '1' and unsigned(s_avm_burstcount_i) = 1 and unsigned(cache_offset_s) = cache_count and
                                   cache_count < G_CACHE_SIZE and m_avm_readdatavalid_i = '1' else
                          '0';

   ---------------------------------------------------------------------------
   -- Write burst invalidation:
   --   Write bursts do not update the buffer. If the burst overlaps the valid
   --   part of the buffer, the buffer is discarded, so that later reads do not
   --   hit old data. cache_valid_s includes a fill word that arrives in this
   --   very cycle, because a write can be accepted while the fill completes.
   --   Both comparisons wrap around on G_ADDRESS_SIZE bits: the first one finds
   --   a burst that starts inside the buffer, the second one a burst that starts
   --   before the buffer and runs into it.
   ---------------------------------------------------------------------------
   cache_valid_s       <= cache_count + 1 when state = READING_ST and m_avm_readdatavalid_i = '1' and cache_count < G_CACHE_SIZE else
                          cache_count;

   cache_wr_inv_s      <= '1' when s_avm_write_i = '1' and unsigned(s_avm_burstcount_i) /= 1 and
                                   (unsigned(cache_offset_s) < cache_valid_s or
                                    unsigned(cache_addr) - unsigned(s_avm_address_i) < unsigned(s_avm_burstcount_i)) else
                          '0';

   ---------------------------------------------------------------------------
   -- Slave waitrequest logic (active-high; deasserted = slave is ready):
   --   Condition 1: Cache fill just completed, no pending write, and no
   --                outstanding client burst words: ready to accept.
   --   Condition 2: Read hit during READING_ST with no pending write: serve
   --                directly from the buffer.
   --   Condition 3: IDLE_ST: pass through the master's waitrequest when a
   --                bus transaction (read or write) is active on the master.
   --   Condition 4: READING_ST with outstanding client burst (rd_burstcount
   --                > 0): must wait until burst data is forwarded.
   --   Condition 5: Cache is full (all data received): ready.
   --   Condition 6: Otherwise: wait (fill in progress, no hit).
   ---------------------------------------------------------------------------
   s_avm_waitrequest_o <= '0' when cache_filled_s = '1' and unsigned(rd_burstcount) = 0 else
                          '0' when cache_rd_hit_s = '1' and s_avm_write_i = '0' and unsigned(rd_burstcount) = 0 and state = READING_ST else
                          m_avm_waitrequest_i and (m_avm_write_o or m_avm_read_o) when state = IDLE_ST else
                          '1' when unsigned(rd_burstcount) /= 0 else
                          '0' when cache_count = G_CACHE_SIZE else
                          '1';

   ---------------------------------------------------------------------------
   -- Compute the offset of the requested address relative to the cache base.
   -- Unsigned modular subtraction with natural wrap-around on G_ADDRESS_SIZE bits.
   ---------------------------------------------------------------------------
   cache_offset_s      <= std_logic_vector(unsigned(s_avm_address_i) - unsigned(cache_addr));


   ---------------------------------------------------------------------------
   -- Main FSM
   ---------------------------------------------------------------------------
   p_fsm : process (clk_i)
      -----------------------------------------------------------------
      -- Procedure: Pass a write through to the master bus and perform
      -- an optional write-through update of cached data using
      -- byte-enables, or discard the buffer if a write burst overlaps
      -- it.  Sets state <= IDLE_ST.
      --
      -- Called from both IDLE_ST and the READING_ST fill-completion
      -- overlap section.
      -----------------------------------------------------------------

      procedure proc_write_passthrough is
      begin
         m_avm_write_o      <= '1';
         m_avm_read_o       <= '0';
         m_avm_address_o    <= s_avm_address_i;
         m_avm_writedata_o  <= s_avm_writedata_i;
         m_avm_byteenable_o <= s_avm_byteenable_i;
         m_avm_burstcount_o <= s_avm_burstcount_i;
         if cache_wr_hit_s = '1' then
            for i in 0 to G_DATA_SIZE / 8 - 1 loop
               if s_avm_byteenable_i(i) = '1' then
                  cache_data(to_integer(unsigned(cache_offset_s)))(8 * i + 7 downto 8 * i) <= s_avm_writedata_i(8 * i + 7 downto 8 * i);
               end if;
            end loop;
         elsif cache_wr_inv_s = '1' then
            cache_count <= 0;
         end if;
         state <= IDLE_ST;
      end procedure proc_write_passthrough;

      -----------------------------------------------------------------
      -- Procedure: Initiate a full-line cache read from the client's
      -- requested address on a cache miss.  Resets cache_addr and
      -- cache_count, and enters READING_ST.
      --
      -- Called from both IDLE_ST and the READING_ST fill-completion
      -- overlap section.
      -----------------------------------------------------------------

      procedure proc_read_miss is
      begin
         m_avm_write_o      <= '0';
         m_avm_read_o       <= '1';
         m_avm_byteenable_o <= (others => '1');
         m_avm_address_o    <= s_avm_address_i;
         m_avm_burstcount_o <= std_logic_vector(to_unsigned(G_CACHE_SIZE, G_BURST_BITS));
         rd_burstcount      <= s_avm_burstcount_i;
         cache_count        <= 0;
         cache_addr         <= s_avm_address_i;
         state              <= READING_ST;
      end procedure proc_read_miss;

   begin
      if rising_edge(clk_i) then
         -- synthesis translate_off
         if rst_i = '0' then
            assert not (s_avm_write_i = '1' and s_avm_read_i = '1')
               report "Simultaneous read and write not supported"
               severity failure;
         end if;
         -- synthesis translate_on

         -- Default: clear slave read outputs every cycle (overridden below on hit/valid)
         s_avm_readdata_o      <= (others => '0');
         s_avm_readdatavalid_o <= '0';

         -- Default: deassert master bus request once accepted by the slave
         if m_avm_waitrequest_i = '0' then
            m_avm_write_o      <= '0';
            m_avm_read_o       <= '0';
         end if;

         case state is

            ------------------------------------------------------------------
            -- IDLE_ST: No fill in progress. Accept new read or write requests.
            ------------------------------------------------------------------
            when IDLE_ST =>
               -----------------------------------------------------------------
               -- Write handling: pass through to master bus, with optional
               -- write-through update of cached data using byte-enables.
               -----------------------------------------------------------------
               if s_avm_write_i = '1' and s_avm_waitrequest_o = '0' then
                  proc_write_passthrough;
               end if;

               -----------------------------------------------------------------
               -- Read handling
               -----------------------------------------------------------------
               if s_avm_read_i = '1' and s_avm_waitrequest_o = '0' then
                  if cache_rd_hit_s = '1' then
                     -- Cache hit: return data from the buffer immediately
                     s_avm_readdata_o      <= cache_data(to_integer(unsigned(cache_offset_s)));
                     s_avm_readdatavalid_o <= '1';

                     --------------------------------------------------------
                     -- Read-ahead trigger: When the client reads a word at or past the
                     -- midpoint (offset >= G_CACHE_SIZE/2 - 1), slide the window forward.
                     --
                     -- It is ">=" and not "=", because the client may already be past the
                     -- midpoint when we get here: no slide fires in READING_ST, neither
                     -- during a speculative fill nor at fill completion (see NOTE). A late
                     -- slide only means less look-ahead. cache_rd_hit_s guarantees that the
                     -- offset is within the valid buffer.
                     --
                     -- NOTE: Do not slide in the fill-completion path of READING_ST: the
                     -- last word is not yet committed to cache_data in that cycle, so the
                     -- slide would copy a stale word into the lower half.
                     --
                     -- HACK: The condition on the MSB of s_avm_byteenable_i makes sure that we
                     -- slide only after the entire word has been read. We assume that reads
                     -- are byte-sized and sequential, from LSB to MSB.
                     --------------------------------------------------------
                     if unsigned(cache_offset_s) >= G_CACHE_SIZE / 2 - 1
                        and s_avm_byteenable_i(G_DATA_SIZE / 8 - 1) = '1' then
                        -- Slide the window: shift the upper half into the lower half
                        cache_data(0 to G_CACHE_SIZE / 2 - 1) <= cache_data(G_CACHE_SIZE / 2 to G_CACHE_SIZE - 1);
                        -- Advance the base address by half the buffer size
                        cache_addr                            <= std_logic_vector(unsigned(cache_addr) + G_CACHE_SIZE / 2);
                        -- Half the data is preserved; the upper half will be filled
                        cache_count                           <= G_CACHE_SIZE / 2;
                        -- Issue speculative read for the next G_CACHE_SIZE/2 words
                        m_avm_write_o                         <= '0';
                        m_avm_read_o                          <= '1';
                        m_avm_byteenable_o                    <= (others => '1');
                        m_avm_address_o                       <= std_logic_vector(unsigned(cache_addr) + G_CACHE_SIZE);
                        m_avm_burstcount_o                    <= std_logic_vector(to_unsigned(G_CACHE_SIZE / 2, G_BURST_BITS));
                        -- Speculative prefetch: no client burst to forward data to
                        rd_burstcount                         <= (others => '0');
                        state                                 <= READING_ST;
                     end if;
                  else
                     -- Cache miss: initiate a full-line read from the requested address
                     proc_read_miss;
                  end if;
               end if;

            ------------------------------------------------------------------
            -- READING_ST: Cache fill is in progress.
            --   - Incoming master data is stored into cache_data.
            --   - If a client burst is pending (rd_burstcount > 0), data is
            --     forwarded to the slave as it arrives.
            --   - On fill completion, new slave requests can be accepted in
            --     the same cycle (overlapping transaction handling).
            --   - Read hits against already-filled entries are served even
            --     while more data is still arriving.
            ------------------------------------------------------------------
            when READING_ST =>
               if m_avm_readdatavalid_i = '1' then
                  -- Store the incoming word in the buffer
                  cache_data(cache_count) <= m_avm_readdata_i;

                  -- Forward to client if there are outstanding burst words
                  if unsigned(rd_burstcount) /= 0 then
                     s_avm_readdata_o      <= m_avm_readdata_i;
                     s_avm_readdatavalid_o <= '1';
                     rd_burstcount         <= std_logic_vector(unsigned(rd_burstcount) - 1);
                  end if;

                  if cache_count >= G_CACHE_SIZE - 1 then
                     -----------------------------------------------------------
                     -- Cache fill complete: mark buffer as full and return to
                     -- IDLE.  Then check for overlapping requests that can be
                     -- accepted in this same cycle.
                     --
                     -- Priority is explicit via if/elsif ordering (highest
                     -- priority first).  The default assignments above this
                     -- chain (cache_count, state) are overridden by whichever
                     -- branch fires.
                     -----------------------------------------------------------
                     cache_count <= G_CACHE_SIZE;
                     state       <= IDLE_ST;

                     if unsigned(rd_burstcount) > 1 then
                        ---------------------------------------------------------
                        -- (Highest priority) Continuation read: the client burst
                        -- spans more than G_CACHE_SIZE words and data is still owed,
                        -- so fetch the next G_CACHE_SIZE words. rd_burstcount keeps
                        -- being decremented by the forwarding logic. The threshold
                        -- is > 1 and not > 0, because the forwarding block already
                        -- scheduled a decrement in this cycle.
                        --------------------------------------------------
                        m_avm_write_o      <= '0';
                        m_avm_read_o       <= '1';
                        m_avm_byteenable_o <= (others => '1');
                        m_avm_address_o    <= std_logic_vector(unsigned(cache_addr) + G_CACHE_SIZE);
                        m_avm_burstcount_o <= std_logic_vector(to_unsigned(G_CACHE_SIZE, G_BURST_BITS));
                        cache_count        <= 0;
                        cache_addr         <= std_logic_vector(unsigned(cache_addr) + G_CACHE_SIZE);
                        state              <= READING_ST;
                     elsif s_avm_read_i = '1' and s_avm_waitrequest_o = '0' then
                        ---------------------------------------------------------
                        -- (Medium priority) Accept a new read immediately.
                        -- No sliding-window check here; see the NOTE in the
                        -- IDLE_ST read-ahead trigger block for the rationale.
                        -- The >= threshold there guarantees the slide fires on
                        -- the very next cycle if the offset is past the midpoint.
                        ---------------------------------------------------------
                        if cache_rd_hit_s = '1' then
                           -- Hit: serve from buffer
                           s_avm_readdata_o      <= cache_data(to_integer(unsigned(cache_offset_s)));
                           s_avm_readdatavalid_o <= '1';
                        else
                           -- Miss: initiate new full-line read
                           proc_read_miss;
                        end if;
                     elsif s_avm_write_i = '1' and s_avm_waitrequest_o = '0' then
                        ---------------------------------------------------------
                        -- (Lowest priority) Accept a new write immediately.
                        ---------------------------------------------------------
                        proc_write_passthrough;
                     end if;
                  else
                     -- Fill still in progress: advance the word counter
                     cache_count <= cache_count + 1;
                  end if;
               end if;

               -----------------------------------------------------------------
               -- Serve read hits during the fill, even before fill completion.
               -- If the hit targets the word being received this very cycle
               -- (offset = count), forward directly from the master bus since
               -- cache_data hasn't been updated yet in this delta cycle.
               -----------------------------------------------------------------
               if cache_rd_hit_s = '1' and s_avm_waitrequest_o = '0' then
                  s_avm_readdata_o      <= cache_data(to_integer(unsigned(cache_offset_s)));
                  s_avm_readdatavalid_o <= '1';

                  if unsigned(cache_offset_s) = cache_count then
                     -- Same-cycle forwarding: data not yet in cache_data
                     s_avm_readdata_o <= m_avm_readdata_i;
                  end if;
               end if;

            when others =>
               null;

         end case;

         -----------------------------------------------------------------
         -- Synchronous reset: clear all outputs and return to IDLE
         -----------------------------------------------------------------
         if rst_i = '1' then
            s_avm_readdatavalid_o <= '0';
            m_avm_write_o         <= '0';
            m_avm_read_o          <= '0';
            m_avm_address_o       <= (others => '0');
            m_avm_writedata_o     <= (others => '0');
            m_avm_byteenable_o    <= (others => '1');
            m_avm_burstcount_o    <= (others => '0');
            cache_count           <= 0;
            cache_addr            <= (others => '0');
            rd_burstcount         <= (others => '0');
            state                 <= IDLE_ST;
         end if;
      end if;
   end process p_fsm;

end architecture synthesis;

