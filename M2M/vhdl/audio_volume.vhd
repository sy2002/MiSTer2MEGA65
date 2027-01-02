----------------------------------------------------------------------------------
-- MiSTer2MEGA65 Framework
--
-- Volume and Stereo Mix, controlled by two groups of menu lines
--
-- The MEGA65 has no volume knob, and a machine with strictly separate channels is tiring on
-- headphones. Place this entity behind the sound of the core, in the clock domain of the core:
-- there it works for HDMI and for the analog jack.
--
-- volume_menu_i: 21 menu lines, from 100% (bit 0) down to 0% (bit 20) in steps of 5%.
-- stereo_menu_i: four menu lines: bit 0 = Full Stereo, 1 = Wide Stereo, 2 = Narrow Stereo, 3 = Mono.
--
-- Example, if the line of 100% is the lowest number in C_MENU_VOLUME and the line of 0% the highest:
--    subtype C_MENU_VOLUME is natural range 62 downto 42;
--    volume_menu_i => main_osm_control_i(C_MENU_VOLUME)
-- A menu with fewer steps leaves bits at '0', and a core without one of the two menus uses the
-- default of the port.
--
-- A sample needs two clock cycles. At 100% and with Full Stereo it comes out as it went in.
--
-- done by sy2002 in 2026 and licensed under GPL v3
----------------------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity audio_volume is
   port (
      clk_i         : in  std_logic;

      volume_menu_i : in  std_logic_vector(20 downto 0) := (0 => '1', others => '0');
      stereo_menu_i : in  std_logic_vector( 3 downto 0) := (0 => '1', others => '0');

      audio_left_i  : in  signed(15 downto 0);
      audio_right_i : in  signed(15 downto 0);
      audio_left_o  : out signed(15 downto 0);
      audio_right_o : out signed(15 downto 0)
   );
end entity audio_volume;

architecture synthesis of audio_volume is

   -- Gain = (percent / 100) ^ (log2(10) / 2), as an unsigned number with 15 bits behind the point
   -- (x"8000" = 1.0). The ear does not hear in a linear way: with this curve 50% sounds half as loud
   -- as 100%, which is -10 dB. The test M2M/vhdl/tests/audio_volume/test_audio_volume.py
   -- calculates the values.
   type     vol_lut_t is array (0 to 20) of unsigned(15 downto 0);
   constant C_VOL_LUT : vol_lut_t := (
      x"0000", x"00E2", x"02CB", x"057B", x"08D6", x"0CCD", x"1154", x"1662",
      x"1BF1", x"21FB", x"287A", x"2F6C", x"36CB", x"3E96", x"46C8", x"4F60",
      x"585C", x"61B8", x"6B73", x"758C", x"8000");

   signal volume : natural range 0 to 20 := 20;    -- 0 = mute, 20 = 100%
   signal stereo : natural range 0 to 3  := 0;     -- number of the menu line

   signal mix_l  : signed(15 downto 0) := (others => '0');
   signal mix_r  : signed(15 downto 0) := (others => '0');

begin

   -- Both numbers are registers that keep their value while no line is selected. The Shell writes
   -- the menu bits one at a time, so when the user moves to another line, we see for a moment no bit
   -- or two bits. A decoder that answers "no bit" with 100% would let a loud sample through: a click.
   -- With two bits the last one counts. For the volume this is the quieter one.
   menu_proc : process (clk_i)
   begin
      if rising_edge(clk_i) then
         for i in volume_menu_i'low to volume_menu_i'high loop
            if volume_menu_i(i) = '1' then
               volume <= 20 - i;
            end if;
         end loop;
         for i in stereo_menu_i'low to stereo_menu_i'high loop
            if stereo_menu_i(i) = '1' then
               stereo <= i;
            end if;
         end loop;
      end if;
   end process menu_proc;

   -- Stereo Mix: some of the left channel goes to the right and the other way round. This is the
   -- arithmetic of aud_mix_top in MiSTer's sys/audio_out.v. The two weights of each line add up to
   -- one, so the sum always fits into 16 bits.
   stereo_mix_proc : process (clk_i)
      variable l, r   : signed(16 downto 0);
      variable lm, rm : signed(16 downto 0);
   begin
      if rising_edge(clk_i) then
         l := resize(audio_left_i, 17);
         r := resize(audio_right_i, 17);
         case stereo is
            when 0 =>                                                -- Full Stereo: no mix
               lm := l;
               rm := r;
            when 1 =>                                                -- Wide Stereo: 87.5% and 12.5%
               lm := l - shift_right(l, 3) + shift_right(r, 3);
               rm := r - shift_right(r, 3) + shift_right(l, 3);
            when 2 =>                                                -- Narrow Stereo: 75% and 25%
               lm := l - shift_right(l, 2) + shift_right(r, 2);
               rm := r - shift_right(r, 2) + shift_right(l, 2);
            when 3 =>                                                -- Mono: 50% and 50%
               lm := shift_right(l, 1) + shift_right(r, 1);
               rm := lm;
         end case;
         mix_l <= lm(15 downto 0);
         mix_r <= rm(15 downto 0);
      end if;
   end process stereo_mix_proc;

   -- Volume. Registered, so that Vivado maps the two products into DSP48 slices. The gain is never
   -- above 1.0, so the result always fits into 16 bits.
   volume_proc : process (clk_i)
      variable gain   : signed(16 downto 0);
      variable prod_l : signed(32 downto 0);
      variable prod_r : signed(32 downto 0);
   begin
      if rising_edge(clk_i) then
         gain          := signed('0' & C_VOL_LUT(volume));
         prod_l        := mix_l * gain;             -- signed(16) * signed(17) = signed(33)
         prod_r        := mix_r * gain;
         audio_left_o  <= prod_l(30 downto 15);
         audio_right_o <= prod_r(30 downto 15);
      end if;
   end process volume_proc;

end architecture synthesis;
