----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Bench of hyperram_mount_buffer.vhd
--
-- 1. The bench loads an image byte by byte, as the Shell does, and reads it back.
-- 2. Random reads and writes of single bytes, compared with a copy of the image.
-- 3. Random reads, and a reset of the HyperRAM in the middle of them, again and again.
-- 4. The same with resets that last longer than the watchdog of qnice2hyperram.vhd, like a
--    press of the button. Every other time QNICE also writes. The only write that may be
--    missing after a reset is the last command that left the queue of avm_fifo before it,
--    and a reset makes QNICE send at most one read again. Every other copy of a read would
--    bring an answer that belongs to nobody.
--
-- It checks the data, that the other byte of a word and the words around the region stay as
-- they are, that each command goes to the right address of the HyperRAM, and that the
-- buffer keeps still when QNICE uses another device.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen since 2021 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

use work.avm_test_pkg.all;

entity tb_hyperram_mount_buffer is
   generic (
      G_IMAGE_BYTES : positive := 1025;      -- an odd number: the last word is half used
      G_ACCESSES    : positive := 4000;
      G_RESETS      : natural  := 40;
      G_LONG_RESETS : natural  := 6;
      G_SEED        : positive := 1
   );
end entity tb_hyperram_mount_buffer;

architecture simulation of tb_hyperram_mount_buffer is

   -- The model of the memory has 4096 words, so it only sees the lower 12 bits
   constant C_BASE       : std_logic_vector(21 downto 0) := 22X"3A5700";
   constant C_BASE_MODEL : natural := 16#700#;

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

   signal hr_write         : std_logic;
   signal hr_read          : std_logic;
   signal hr_address       : std_logic_vector(31 downto 0);
   signal hr_writedata     : std_logic_vector(15 downto 0);
   signal hr_byteenable    : std_logic_vector(1 downto 0);
   signal hr_burstcount    : std_logic_vector(7 downto 0);
   signal hr_readdata      : std_logic_vector(15 downto 0);
   signal hr_readdatavalid : std_logic;
   signal hr_waitrequest   : std_logic;

   signal button        : boolean := false;     -- each change starts a reset, some clocks later
   signal long_press    : boolean := false;
   signal resets        : natural := 0;
   signal bus_errors    : natural := 0;         -- commands to a wrong address
   signal commands      : natural := 0;
   signal endangered    : integer := -1;        -- the byte that the last reset may have cost

begin

   qnice_clk <= not qnice_clk after 10 ns;
   hr_clk    <= not hr_clk after 5 ns;
   qnice_rst <= '0' after 200 ns;

   dut_inst : entity work.hyperram_mount_buffer
      generic map (
         G_BASE_ADDRESS => C_BASE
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
         hr_write_o         => hr_write,
         hr_read_o          => hr_read,
         hr_address_o       => hr_address,
         hr_writedata_o     => hr_writedata,
         hr_byteenable_o    => hr_byteenable,
         hr_burstcount_o    => hr_burstcount,
         hr_readdata_i      => hr_readdata,
         hr_readdatavalid_i => hr_readdatavalid,
         hr_waitrequest_i   => hr_waitrequest
      ); -- dut_inst

   memory_inst : entity work.avm_test_memory
      generic map (
         G_ADDRESS_SIZE => 32,
         G_DATA_SIZE    => 16,
         G_MEM_BYTES    => 8192,
         G_STALL        => 30,
         G_MIN_LATENCY  => 2,
         G_MAX_LATENCY  => 12,
         G_SEED         => G_SEED
      )
      port map (
         clk_i               => hr_clk,
         rst_i               => hr_rst,
         avm_waitrequest_o   => hr_waitrequest,
         avm_write_i         => hr_write,
         avm_read_i          => hr_read,
         avm_address_i       => hr_address,
         avm_writedata_i     => hr_writedata,
         avm_byteenable_i    => hr_byteenable,
         avm_burstcount_i    => hr_burstcount,
         avm_readdata_o      => hr_readdata,
         avm_readdatavalid_o => hr_readdatavalid
      ); -- memory_inst

   address_proc : process (hr_clk)
      constant C_LAST   : natural   := (G_IMAGE_BYTES - 1) / 2;
      variable last     : integer   := -1;      -- the byte of the last command, if it is a write
      variable hr_rst_d : std_logic := '1';
   begin
      if rising_edge(hr_clk) then
         if hr_waitrequest = '0' and (hr_write = '1' or hr_read = '1') then
            commands <= commands + 1;
            last     := -1;
            if unsigned(hr_address) < unsigned(C_BASE) or unsigned(hr_address) > unsigned(C_BASE) + C_LAST then
               bus_errors <= bus_errors + 1;
            elsif hr_write = '1' then
               last := 2 * to_integer(unsigned(hr_address) - unsigned(C_BASE)) + to_integer(unsigned(hr_byteenable)) / 2;
            end if;
         end if;
         if hr_rst = '1' and hr_rst_d = '0' then
            endangered <= last;
         end if;
         hr_rst_d := hr_rst;
      end if;
   end process address_proc;

   reset_proc : process
      variable seed1, seed2 : positive := G_SEED + 21;
      variable clocks       : natural;
   begin
      wait for 200 ns;
      hr_rst <= '0';
      loop
         wait on button;
         random(seed1, seed2, 1, 60, clocks);
         wait for clocks * 10 ns;
         wait until rising_edge(hr_clk);
         hr_rst <= '1';
         if long_press then
            random(seed1, seed2, 200000, 240000, clocks);   -- three times the watchdog, or more
         else
            random(seed1, seed2, 20, 200, clocks);
         end if;
         wait for clocks * 10 ns;
         wait until rising_edge(hr_clk);
         hr_rst <= '0';
         resets <= resets + 1;
      end loop;
   end process reset_proc;

   main_proc : process
      variable seed1, seed2 : positive := G_SEED + 3;
      type image_t is array (0 to G_IMAGE_BYTES - 1) of std_logic_vector(7 downto 0);
      variable image     : image_t;
      variable index     : natural;
      variable value     : natural;
      variable write     : boolean;
      variable errors    : natural := 0;
      variable accesses  : natural := 0;
      variable count     : natural := 0;
      variable lost      : natural := 0;
      variable repeated  : integer := 0;

      procedure access_end is
         variable cycles : natural := 0;
      begin
         loop
            wait until rising_edge(qnice_clk);
            exit when qnice_wait = '0';
            cycles := cycles + 1;
            assert cycles < 200000 report "QNICE hangs" severity failure;
         end loop;
         accesses := accesses + 1;
      end procedure access_end;

      -- After each access QNICE works with its own memory for some cycles
      procedure pause is
      begin
         qnice_ce <= '0';
         qnice_we <= '0';
         for i in 1 to 3 loop
            wait until rising_edge(qnice_clk);
            if qnice_wait /= '0' or qnice_rdata /= X"0000" then
               errors := errors + 1;
            end if;
         end loop;
      end procedure pause;

      procedure write_byte(address : natural; data : std_logic_vector(7 downto 0)) is
      begin
         qnice_addr  <= std_logic_vector(to_unsigned(address, 28));
         qnice_wdata <= X"5A" & data;           -- the upper byte does not count
         qnice_ce    <= '1';
         qnice_we    <= '1';
         access_end;
         pause;
      end procedure write_byte;

      procedure read_byte(address : natural) is
      begin
         qnice_addr <= std_logic_vector(to_unsigned(address, 28));
         qnice_ce   <= '1';
         qnice_we   <= '0';
         access_end;
      end procedure read_byte;

      procedure check_byte(address : natural; data : std_logic_vector(7 downto 0)) is
      begin
         read_byte(address);
         if qnice_rdata /= X"00" & data then
            errors := errors + 1;
            if errors < 5 then
               report "Byte " & to_string(address) & " is " & to_hstring(qnice_rdata) &
                      " and not " & to_hstring(data) severity warning;
            end if;
         end if;
         pause;
      end procedure check_byte;

      procedure report_end(what : string) is
      begin
         report "COUNTERS " & what & ": errors=" & to_string(errors) & " bus=" & to_string(bus_errors) &
                " accesses=" & to_string(accesses) & " repeated=" & to_string(commands - accesses);
         assert errors = 0 and bus_errors = 0 report "tb_hyperram_mount_buffer: failed" severity failure;
      end procedure report_end;
   begin
      wait until qnice_rst = '0';
      wait for 1 us;
      wait until rising_edge(qnice_clk);

      -- The last word of the region has one byte that belongs to nobody. It keeps its value.
      for i in image'range loop
         image(i) := std_logic_vector(to_unsigned((i * 7 + i / 256 * 5 + 3) mod 256, 8));
         write_byte(i, image(i));
      end loop;
      for i in image'range loop
         check_byte(i, image(i));
      end loop;
      index := G_IMAGE_BYTES;
      check_byte(index, init_byte(2 * C_BASE_MODEL + index));
      report_end("load");

      for i in 1 to G_ACCESSES loop
         random(seed1, seed2, 0, G_IMAGE_BYTES - 1, index);
         chance(seed1, seed2, 40, write);
         if write then
            random(seed1, seed2, 0, 255, value);
            image(index) := std_logic_vector(to_unsigned(value, 8));
            write_byte(index, image(index));
         else
            check_byte(index, image(index));
         end if;
      end loop;
      for i in image'range loop
         check_byte(i, image(i));
      end loop;
      report_end("random");

      -- A read that gets lost has to wait for the watchdog of qnice2hyperram.vhd
      for i in 1 to G_RESETS loop
         button <= not button;
         loop
            random(seed1, seed2, 0, G_IMAGE_BYTES - 1, index);
            check_byte(index, image(index));
            exit when resets = i;
         end loop;
      end loop;
      report_end("resets");
      assert commands > accesses report "No reset has hit a read, the bench proves nothing" severity failure;

      long_press <= true;
      for i in 1 to G_LONG_RESETS loop
         button   <= not button;
         repeated := commands - accesses;
         count    := 0;
         if i mod 2 = 0 then
            random(seed1, seed2, 1, 24, count);        -- the queue has room for 16
         end if;
         random(seed1, seed2, 0, G_IMAGE_BYTES - count, index);
         for j in index to index + count - 1 loop
            write_byte(j, not image(j));
         end loop;
         for j in index to index + count - 1 loop
            read_byte(j);
            if qnice_rdata = X"00" & image(j) and j = endangered then
               lost     := lost + 1;
            else
               image(j) := not image(j);
            end if;
            pause;
            check_byte(j, image(j));
         end loop;
         while resets < G_RESETS + i loop
            random(seed1, seed2, 0, G_IMAGE_BYTES - 1, index);
            check_byte(index, image(index));
         end loop;
         repeated := commands - accesses - repeated;
         if repeated /= 0 and repeated /= 1 then
            errors := errors + 1;
            report "The HyperRAM got " & to_string(repeated) & " commands more than QNICE has sent" severity warning;
         end if;
      end loop;
      for i in image'range loop
         check_byte(i, image(i));
      end loop;
      report "COUNTERS lost=" & to_string(lost);
      report_end("long resets");
      report "tb_hyperram_mount_buffer: ok";
      std.env.finish;
   end process main_proc;

end architecture simulation;
