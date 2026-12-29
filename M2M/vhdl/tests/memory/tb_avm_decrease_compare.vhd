----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench for avm_decrease.vhd, part 1: compares it with the file of M2M V2.0.1
--
-- Both files get the same random inputs, also combinations that no Avalon master
-- would send, and random resets. All outputs have to be the same in every clock
-- cycle in which they mean something: data and byte enables during a write, for
-- example. There is one difference on purpose: the reset also clears
-- s_avm_readdatavalid_o.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.avm_test_pkg.all;

entity tb_avm_decrease_compare is
   generic (
      G_SHIFT  : positive := 3; -- 2**G_SHIFT narrow words in a wide word
      G_CYCLES : positive := 200000;
      G_STALL  : natural  := 40;
      G_RESET  : natural  := 1;
      G_SEED   : positive := 1
   );
end entity tb_avm_decrease_compare;

architecture simulation of tb_avm_decrease_compare is

   constant C_NARROW_ADDRESS : positive := 22;
   constant C_NARROW_DATA    : positive := 16;
   constant C_WIDE_ADDRESS   : positive := C_NARROW_ADDRESS - G_SHIFT;
   constant C_WIDE_DATA      : positive := C_NARROW_DATA * 2 ** G_SHIFT;

   signal clk     : std_logic := '0';
   signal rst     : std_logic := '1';
   signal running : boolean   := true;

   signal s_write         : std_logic := '0';
   signal s_read          : std_logic := '0';
   signal s_address       : std_logic_vector(C_WIDE_ADDRESS - 1 downto 0)  := (others => '0');
   signal s_writedata     : std_logic_vector(C_WIDE_DATA - 1 downto 0)     := (others => '0');
   signal s_byteenable    : std_logic_vector(C_WIDE_DATA / 8 - 1 downto 0) := (others => '0');
   signal s_burstcount    : std_logic_vector(7 downto 0)                   := x"01";
   signal m_readdata      : std_logic_vector(C_NARROW_DATA - 1 downto 0)   := (others => '0');
   signal m_readdatavalid : std_logic := '0';
   signal m_waitrequest   : std_logic := '0';

   type outputs_t is record
      s_readdata      : std_logic_vector(C_WIDE_DATA - 1 downto 0);
      s_readdatavalid : std_logic;
      s_waitrequest   : std_logic;
      m_write         : std_logic;
      m_read          : std_logic;
      m_address       : std_logic_vector(C_NARROW_ADDRESS - 1 downto 0);
      m_writedata     : std_logic_vector(C_NARROW_DATA - 1 downto 0);
      m_byteenable    : std_logic_vector(C_NARROW_DATA / 8 - 1 downto 0);
      m_burstcount    : std_logic_vector(7 downto 0);
   end record outputs_t;

   signal ref : outputs_t; -- the file of V2.0.1
   signal dut : outputs_t;

begin

   clk <= not clk after 5 ns when running else '0';

   i_ref : entity work.avm_decrease_reference
      generic map (
         G_SLAVE_ADDRESS_SIZE  => C_WIDE_ADDRESS,
         G_SLAVE_DATA_SIZE     => C_WIDE_DATA,
         G_MASTER_ADDRESS_SIZE => C_NARROW_ADDRESS,
         G_MASTER_DATA_SIZE    => C_NARROW_DATA
      )
      port map (
         clk_i                 => clk,
         rst_i                 => rst,
         s_avm_write_i         => s_write,
         s_avm_read_i          => s_read,
         s_avm_address_i       => s_address,
         s_avm_writedata_i     => s_writedata,
         s_avm_byteenable_i    => s_byteenable,
         s_avm_burstcount_i    => s_burstcount,
         s_avm_readdata_o      => ref.s_readdata,
         s_avm_readdatavalid_o => ref.s_readdatavalid,
         s_avm_waitrequest_o   => ref.s_waitrequest,
         m_avm_write_o         => ref.m_write,
         m_avm_read_o          => ref.m_read,
         m_avm_address_o       => ref.m_address,
         m_avm_writedata_o     => ref.m_writedata,
         m_avm_byteenable_o    => ref.m_byteenable,
         m_avm_burstcount_o    => ref.m_burstcount,
         m_avm_readdata_i      => m_readdata,
         m_avm_readdatavalid_i => m_readdatavalid,
         m_avm_waitrequest_i   => m_waitrequest
      ); -- i_ref

   i_dut : entity work.avm_decrease
      generic map (
         G_SLAVE_ADDRESS_SIZE  => C_WIDE_ADDRESS,
         G_SLAVE_DATA_SIZE     => C_WIDE_DATA,
         G_MASTER_ADDRESS_SIZE => C_NARROW_ADDRESS,
         G_MASTER_DATA_SIZE    => C_NARROW_DATA
      )
      port map (
         clk_i                 => clk,
         rst_i                 => rst,
         s_avm_write_i         => s_write,
         s_avm_read_i          => s_read,
         s_avm_address_i       => s_address,
         s_avm_writedata_i     => s_writedata,
         s_avm_byteenable_i    => s_byteenable,
         s_avm_burstcount_i    => s_burstcount,
         s_avm_readdata_o      => dut.s_readdata,
         s_avm_readdatavalid_o => dut.s_readdatavalid,
         s_avm_waitrequest_o   => dut.s_waitrequest,
         m_avm_write_o         => dut.m_write,
         m_avm_read_o          => dut.m_read,
         m_avm_address_o       => dut.m_address,
         m_avm_writedata_o     => dut.m_writedata,
         m_avm_byteenable_o    => dut.m_byteenable,
         m_avm_burstcount_o    => dut.m_burstcount,
         m_avm_readdata_i      => m_readdata,
         m_avm_readdatavalid_i => m_readdatavalid,
         m_avm_waitrequest_i   => m_waitrequest
      ); -- i_dut

   test_proc : process
      variable seed1    : positive := G_SEED;
      variable seed2    : positive := G_SEED + 99;
      variable yes      : boolean;
      variable number   : integer;
      variable accepted : boolean  := true;
      variable last_rst : std_logic;
      variable errors   : natural  := 0;
      variable writes   : natural  := 0;
      variable reads    : natural  := 0;
      variable answers  : natural  := 0;

      procedure compare(same : in boolean; name : in string) is
      begin
         if not same then
            errors := errors + 1;
            if errors <= 20 then
               report name & " differs" severity error;
            end if;
         end if;
      end procedure compare;

      impure function random_bit(percent : natural) return std_logic is
      begin
         chance(seed1, seed2, percent, yes);
         if yes then
            return '1';
         end if;
         return '0';
      end function random_bit;

   begin
      for i in 1 to 4 loop
         wait until rising_edge(clk);
      end loop;

      for cycle in 1 to G_CYCLES loop
         -- New inputs shortly after the edge. A request stays until it is accepted,
         -- but in some cycles it changes all the same.
         wait for 1 ns;
         last_rst        := rst;
         rst             <= random_bit(G_RESET);
         m_waitrequest   <= random_bit(G_STALL);
         m_readdatavalid <= random_bit(40);
         random(seed1, seed2, 0, 65535, number);
         m_readdata      <= std_logic_vector(to_unsigned(number, 16));

         chance(seed1, seed2, 2, yes);
         if accepted or yes then
            s_write <= random_bit(40);
            s_read  <= random_bit(40);
            random(seed1, seed2, 0, 2 ** C_WIDE_ADDRESS - 1, number);
            s_address <= std_logic_vector(to_unsigned(number, C_WIDE_ADDRESS));
            for i in 0 to C_WIDE_DATA / 16 - 1 loop
               random(seed1, seed2, 0, 65535, number);
               s_writedata(16 * i + 15 downto 16 * i) <= std_logic_vector(to_unsigned(number, 16));
               random(seed1, seed2, 0, 3, number);
               s_byteenable(2 * i + 1 downto 2 * i)   <= std_logic_vector(to_unsigned(number, 2));
            end loop;
            random(seed1, seed2, 1, 2 ** (8 - G_SHIFT) - 1, number);
            s_burstcount <= std_logic_vector(to_unsigned(number, 8));
         end if;

         -- Compare what the next edge samples
         wait for 7 ns;
         compare(ref.s_waitrequest = dut.s_waitrequest, "s_avm_waitrequest_o");
         compare(ref.m_write = dut.m_write, "m_avm_write_o");
         compare(ref.m_read = dut.m_read, "m_avm_read_o");
         if ref.m_write = '1' or ref.m_read = '1' then
            compare(ref.m_address = dut.m_address, "m_avm_address_o");
            compare(ref.m_burstcount = dut.m_burstcount, "m_avm_burstcount_o");
         end if;
         if ref.m_write = '1' then
            compare(ref.m_byteenable = dut.m_byteenable, "m_avm_byteenable_o");
            compare(ref.m_writedata = dut.m_writedata, "m_avm_writedata_o");
         end if;
         if last_rst = '1' then
            compare(dut.s_readdatavalid = '0', "s_avm_readdatavalid_o after a reset");
         else
            compare(ref.s_readdatavalid = dut.s_readdatavalid, "s_avm_readdatavalid_o");
            if ref.s_readdatavalid = '1' then
               compare(ref.s_readdata = dut.s_readdata, "s_avm_readdata_o");
               answers := answers + 1;
            end if;
         end if;

         if m_waitrequest = '0' and dut.m_write = '1' then
            writes := writes + 1;
         end if;
         if m_waitrequest = '0' and dut.m_read = '1' then
            reads := reads + 1;
         end if;
         accepted := dut.s_waitrequest = '0';
         wait until rising_edge(clk);
      end loop;

      report integer'image(writes) & " narrow writes, " & integer'image(reads) & " reads, " &
             integer'image(answers) & " wide answers compared";
      assert errors = 0
         report "tb_avm_decrease_compare: " & integer'image(errors) & " differences"
         severity failure;
      assert writes > G_CYCLES / 20 and reads > G_CYCLES / 100 and answers > G_CYCLES / 50
         report "tb_avm_decrease_compare: the inputs did not cause enough traffic"
         severity failure;
      report "tb_avm_decrease_compare: PASS";
      running <= false;
      wait;
   end process test_proc;

end architecture simulation;
