----------------------------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench: who gets which memory on which board? This file replaces the bodies of some entities, so
-- that the real framework.vhd and the real board tops run without the rest of the framework:
--
--    clk_m2m        the clocks and the reset of the memories
--    av_pipeline    writes and reads in the place of the HDMI scaler
--    MEGA65_Core    writes and reads in the place of the core
--    avm_fifo       writes and reads in the place of QNICE
--    hyperram       a memory that tells who used it
--
-- run.py cuts the entity declarations out of the real files, so the ports are always the real ones.
-- All other entities have an empty body.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- One user of a memory. It writes bursts, some of them with a byte mask, reads them back, compares,
-- and reports the result as "USER <name> words=<n> errors=<n>".
entity memory_user is
   generic (
      G_NAME          : string;
      G_BASE          : natural;                      -- its addresses: 1024 words from here
      G_LENGTH        : positive                      -- words of a burst
   );
   port (
      clk_i           : in  std_logic;
      rst_i           : in  std_logic;
      write_o         : out std_logic := '0';
      read_o          : out std_logic := '0';
      address_o       : out std_logic_vector(31 downto 0) := (others => '0');
      writedata_o     : out std_logic_vector(15 downto 0) := (others => '0');
      byteenable_o    : out std_logic_vector(1 downto 0)  := (others => '1');
      burstcount_o    : out std_logic_vector(7 downto 0)  := (others => '0');
      readdata_i      : in  std_logic_vector(15 downto 0);
      readdatavalid_i : in  std_logic;
      waitrequest_i   : in  std_logic
   );
end entity memory_user;

architecture simulation of memory_user is

begin

   user_proc : process

      -- Different for each user, address and round
      function pattern(word, round : natural) return std_logic_vector is
      begin
         return std_logic_vector(to_unsigned((word*257 + round*4099 + G_BASE/1024*31 + 77) mod 65536, 16));
      end function pattern;

      procedure write_burst(first, round : natural; mask : std_logic_vector(1 downto 0)) is
      begin
         write_o      <= '1';
         address_o    <= std_logic_vector(to_unsigned(G_BASE + first, 32));
         burstcount_o <= std_logic_vector(to_unsigned(G_LENGTH, 8));
         byteenable_o <= mask;
         for i in 0 to G_LENGTH-1 loop
            writedata_o <= pattern(first + i, round);
            wait until rising_edge(clk_i) and waitrequest_i = '0';
         end loop;
         write_o      <= '0';
      end procedure write_burst;

      variable words, errors : natural := 0;
      variable expected      : std_logic_vector(15 downto 0);
      variable first         : natural;
   begin
      wait until rising_edge(clk_i) and rst_i = '0';
      for round in 0 to 15 loop
         -- All words in the first round, then only one of the two bytes
         first := round / 2 * G_LENGTH;
         if round mod 2 = 0 then
            write_burst(first, round, "11");
            next;
         end if;
         write_burst(first, round, "10");
         read_o <= '1';
         wait until rising_edge(clk_i) and waitrequest_i = '0';
         read_o <= '0';
         for i in 0 to G_LENGTH-1 loop
            wait until rising_edge(clk_i) and readdatavalid_i = '1' for 20 us;
            exit when readdatavalid_i /= '1';
            expected             := pattern(first + i, round);
            expected(7 downto 0) := pattern(first + i, round - 1)(7 downto 0);
            words := words + 1;
            if readdata_i /= expected then
               errors := errors + 1;
            end if;
         end loop;
      end loop;
      report "USER " & G_NAME & " words=" & integer'image(words) & " errors=" & integer'image(errors);
      wait;
   end process user_proc;

end architecture simulation;

----------------------------------------------------------------------------------------------------

architecture bench of clk_m2m is
begin

   hr_clk_o    <= sys_clk_i;
   hr_rst_o    <= '1', '0' after 1 us;
   qnice_rst_o <= '1', '0' after 1 us;

   qnice_proc : process
   begin
      qnice_clk_o <= '0';
      wait for 10 ns;
      qnice_clk_o <= '1';
      wait for 10 ns;
   end process qnice_proc;

end architecture bench;

----------------------------------------------------------------------------------------------------

architecture bench of av_pipeline is
begin

   user_inst : entity work.memory_user
      generic map (
         G_NAME          => "scaler",
         G_BASE          => 16#0F5400#,               -- its frame buffer is below 0x100000
         G_LENGTH        => 64
      )
      port map (
         clk_i           => hr_clk_i,
         rst_i           => hr_rst_i,
         write_o         => hr_write_o,
         read_o          => hr_read_o,
         address_o       => hr_address_o,
         writedata_o     => hr_writedata_o,
         byteenable_o    => hr_byteenable_o,
         burstcount_o    => hr_burstcount_o,
         readdata_i      => hr_readdata_i,
         readdatavalid_i => hr_readdatavalid_i,
         waitrequest_i   => hr_waitrequest_i
      ); -- user_inst

end architecture bench;

----------------------------------------------------------------------------------------------------

architecture bench of MEGA65_Core is
begin

   user_inst : entity work.memory_user
      generic map (
         G_NAME          => "core",
         G_BASE          => 16#200000#,
         G_LENGTH        => 16
      )
      port map (
         clk_i           => hr_clk_i,
         rst_i           => hr_rst_i,
         write_o         => hr_core_write_o,
         read_o          => hr_core_read_o,
         address_o       => hr_core_address_o,
         writedata_o     => hr_core_writedata_o,
         byteenable_o    => hr_core_byteenable_o,
         burstcount_o    => hr_core_burstcount_o,
         readdata_i      => hr_core_readdata_i,
         readdatavalid_i => hr_core_readdatavalid_i,
         waitrequest_i   => hr_core_waitrequest_i
      ); -- user_inst

end architecture bench;

----------------------------------------------------------------------------------------------------

architecture bench of avm_fifo is
begin

   user_inst : entity work.memory_user
      generic map (
         G_NAME          => "qnice",
         G_BASE          => 16#300000#,
         G_LENGTH        => 1
      )
      port map (
         clk_i           => m_clk_i,
         rst_i           => m_rst_i,
         write_o         => m_avm_write_o,
         read_o          => m_avm_read_o,
         address_o       => m_avm_address_o,
         writedata_o     => m_avm_writedata_o,
         byteenable_o    => m_avm_byteenable_o,
         burstcount_o    => m_avm_burstcount_o,
         readdata_i      => m_avm_readdata_i,
         readdatavalid_i => m_avm_readdatavalid_i,
         waitrequest_i   => m_avm_waitrequest_i
      ); -- user_inst

end architecture bench;

----------------------------------------------------------------------------------------------------

architecture bench of hyperram is
begin

   memory_proc : process
      type vector_t is array (0 to 4*1024-1) of std_logic_vector(15 downto 0);
      variable mem     : vector_t;
      variable writes  : integer_vector(0 to 3) := (others => 0);
      variable reads   : integer_vector(0 to 3) := (others => 0);
      variable address : unsigned(31 downto 0);
      variable length  : natural;
      variable index   : natural;
      variable told    : boolean := false;
   begin
      avm_readdatavalid_o <= '0';
      avm_waitrequest_o   <= '0';
      wait until rising_edge(clk_i);

      if rst_i = '0' and (avm_write_i = '1' or avm_read_i = '1') then
         address := unsigned(avm_address_i);
         length  := to_integer(unsigned(avm_burstcount_i));
         -- Bits 20 and 21 tell the user, and each of them uses 1024 words
         index   := to_integer(address(21 downto 20) & address(9 downto 0));
         if avm_write_i = '1' then
            writes(index/1024) := writes(index/1024) + length;
            for i in 1 to length loop
               for b in 0 to 1 loop
                  if avm_byteenable_i(b) = '1' then
                     mem(index)(8*b+7 downto 8*b) := avm_writedata_i(8*b+7 downto 8*b);
                  end if;
               end loop;
               index := index + 1;
               if i < length then
                  wait until rising_edge(clk_i) and avm_write_i = '1';
               end if;
            end loop;
         else
            reads(index/1024) := reads(index/1024) + length;
            avm_waitrequest_o <= '1';
            for i in 1 to 4 loop
               wait until rising_edge(clk_i);
            end loop;
            for i in 1 to length loop
               avm_readdata_o      <= mem(index);
               avm_readdatavalid_o <= '1';
               index := index + 1;
               wait until rising_edge(clk_i);
            end loop;
         end if;
      end if;

      if now > 180 us and not told then
         report "HYPERRAM scaler=" & integer'image(writes(0) + reads(0)) &
            " core="  & integer'image(writes(2) + reads(2)) &
            " qnice=" & integer'image(writes(3) + reads(3)) &
            " other=" & integer'image(writes(1) + reads(1));
         told := true;
      end if;
   end process memory_proc;

end architecture bench;
