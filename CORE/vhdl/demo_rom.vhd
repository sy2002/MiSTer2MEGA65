----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Demo core: the picture of the ball, a small ROM that the user loads from the SD card
--
-- This is an example for a core that lets the user load a ROM, a cartridge or a program:
--
--    * The menu line " ROM: %s" (OPTM_G_LOAD_ROM in config.vhd) opens the file browser.
--    * C_CRTROMS_MAN in globals.vhd says that the first line of this kind loads its file into
--      the device C_DEV_DEMO_ROM.
--    * The firmware writes the file into this device: one byte per address, from address 0 on.
--    * Then it tells the device how long the file is and asks whether the file is right. For
--      this there are some registers in the last 4k window of the device (0xFFFF). The entity
--      qnice_csr takes care of them.
--    * If the file is wrong, the user sees "Error code: 0001" and our text.
--    * Space on the menu line unloads the ROM: see UNLOAD_CRTROM in CORE/m2m-rom/m2m-rom.asm.
--
-- A file that the device refuses has already taken the place of the one before: it is in the RAM, the menu
-- shows its name, and the ball has its built-in color. So check in PREP_LOAD_IMAGE (CORE/m2m-rom/m2m-rom.asm)
-- what can be seen without reading the file, like its size. Then the old ROM stays, and a user who has picked a
-- large file by mistake does not wait until all of it is copied.
--
-- The file has the four letters "BALL" at its beginning. Behind them is one byte for each pixel,
-- 10 lines with 20 pixels each. A byte has the color (3 bits red, 3 bits green, 2 bits blue), and
-- 0 is transparent. M2M/vhdl/democore/make_ball.py makes such a file.
--
-- @PORT-TODO: Delete this file with the demo core, or change it into the ROM of your machine.
--
-- MiSTer2MEGA65 done by sy2002 and MJoergen in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library work;
use work.qnice_csr_pkg.all;

entity demo_rom is
   port (
      -- QNICE: the bus for devices of mega65.vhd
      qnice_clk_i    : in  std_logic;
      qnice_rst_i    : in  std_logic;
      qnice_addr_i   : in  std_logic_vector(27 downto 0);
      qnice_data_i   : in  std_logic_vector(15 downto 0);
      qnice_ce_i     : in  std_logic;
      qnice_we_i     : in  std_logic;
      qnice_data_o   : out std_logic_vector(15 downto 0);
      qnice_wait_o   : out std_logic;

      -- '1' while a correct file is loaded
      qnice_loaded_o : out std_logic;

      -- Core: the data comes one clock cycle after the address
      main_clk_i     : in  std_logic;
      main_addr_i    : in  std_logic_vector(7 downto 0);
      main_data_o    : out std_logic_vector(7 downto 0)
   );
end entity demo_rom;

architecture synthesis of demo_rom is

   type     bytes_t is array (natural range <>) of std_logic_vector(7 downto 0);
   constant C_HEAD   : bytes_t(0 to 3) := (x"42", x"41", x"4C", x"4C");      -- "BALL"
   constant C_LENGTH : natural := C_HEAD'length + 20 * 10;

   -- What the user sees when the file is wrong. Every string needs 21 characters, "\n" counts as two.
   constant C_WRONG_LENGTH : natural := 1;
   constant C_WRONG_HEAD   : natural := 2;
   constant C_ERRORS : string_vector(0 to 15) := (
      C_WRONG_LENGTH => "Not 204 bytes long \n",
      C_WRONG_HEAD   => "This is no ball    \n",
      others         => "                     ");

   signal ram_selected    : std_logic;                        -- the first 256 bytes of the device
   signal ram_data        : std_logic_vector(7 downto 0);
   signal csr_selected    : std_logic;
   signal csr_data        : std_logic_vector(15 downto 0);
   signal request         : std_logic_vector(3 downto 0);     -- what the firmware does
   signal request_d       : std_logic_vector(3 downto 0) := C_CSR_REQ_IDLE;
   signal length          : std_logic_vector(22 downto 0);    -- of the file
   signal answer          : std_logic_vector(3 downto 0);
   signal error           : natural range 0 to 15;
   signal head_ok         : std_logic_vector(C_HEAD'range) := (others => '0');

begin

   -- The firmware writes the complete file, also when it is longer than our RAM. The bytes behind the RAM must not
   -- start at its beginning again.
   ram_selected <= '1' when qnice_ce_i = '1' and unsigned(qnice_addr_i(27 downto 8)) = 0 else '0';

   -- QNICE reads and writes at the falling edge of its clock, therefore FALLING_A. RAM_STYLE_SELECT has to be "block"
   -- for such a small RAM. Vivado would make it out of LUTs, and then a write of QNICE is a timing path into the
   -- clock domain of the core.
   i_ram : entity work.dualport_2clk_ram
      generic map (
         ADDR_WIDTH       => 8,
         DATA_WIDTH       => 8,
         RAM_STYLE_SELECT => "block",
         FALLING_A        => true
      )
      port map (
         clock_a          => qnice_clk_i,
         address_a        => qnice_addr_i(7 downto 0),
         data_a           => qnice_data_i(7 downto 0),
         wren_a           => ram_selected and qnice_we_i,
         q_a              => ram_data,

         clock_b          => main_clk_i,
         address_b        => main_addr_i,
         q_b              => main_data_o
      ); -- i_ram

   i_qnice_csr : entity work.qnice_csr
      generic map (
         G_ERROR_STRINGS      => C_ERRORS
      )
      port map (
         qnice_clk_i          => qnice_clk_i,
         qnice_rst_i          => qnice_rst_i,
         qnice_addr_i         => qnice_addr_i,
         qnice_data_i         => qnice_data_i,
         qnice_ce_i           => qnice_ce_i,
         qnice_we_i           => qnice_we_i,
         qnice_data_o         => csr_data,
         qnice_wait_o         => qnice_wait_o,
         qnice_csr_o          => csr_selected,
         qnice_req_status_o   => request,
         qnice_req_length_o   => length,
         qnice_resp_status_i  => answer,
         qnice_resp_error_i   => std_logic_vector(to_unsigned(error, 4)),
         qnice_resp_address_i => (others => '0')
      ); -- i_qnice_csr

   qnice_data_o <= csr_data          when csr_selected = '1' else
                   x"00" & ram_data  when ram_selected = '1' else
                   x"0000";

   -- Compare the head of the file while it comes in. A device that has to look at the whole file starts with it when
   -- "request" changes to C_CSR_REQ_OK, and it answers C_CSR_RESP_PARSING until it is ready.
   p_head : process (qnice_clk_i)
   begin
      if falling_edge(qnice_clk_i) then
         request_d <= request;
         if request = C_CSR_REQ_LDNG and request_d /= C_CSR_REQ_LDNG then
            -- A new file begins. Forget the head of the file before: the new one may be too short to have a head.
            head_ok <= (others => '0');
         elsif ram_selected = '1' and qnice_we_i = '1' then
            for i in C_HEAD'range loop
               if unsigned(qnice_addr_i(7 downto 0)) = i then
                  head_ok(i) <= '1' when qnice_data_i(7 downto 0) = C_HEAD(i) else '0';
               end if;
            end loop;
         end if;
      end if;
   end process p_head;

   -- The answer. As long as the firmware has not finished the file, there is nothing to say.
   p_answer : process (all)
   begin
      answer <= C_CSR_RESP_IDLE;
      error  <= 0;
      if request = C_CSR_REQ_OK then
         if unsigned(length) /= C_LENGTH then
            answer <= C_CSR_RESP_ERROR;
            error  <= C_WRONG_LENGTH;
         elsif head_ok /= (head_ok'range => '1') then
            answer <= C_CSR_RESP_ERROR;
            error  <= C_WRONG_HEAD;
         else
            answer <= C_CSR_RESP_READY;
         end if;
      end if;
   end process p_answer;

   qnice_loaded_o <= '1' when answer = C_CSR_RESP_READY else '0';

end architecture synthesis;
