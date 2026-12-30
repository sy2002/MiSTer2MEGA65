# Menus with up to 512 lines

- Kind: feature
- Area: menu
- Size: M

## What you get

The menu can have 512 lines instead of 254. All lines count, also headlines, separators and the lines inside of submenus. The settings file grows with the number of lines as before, one byte per line.

## Who needs it

Cores with a very large menu. The C64 core needed it when each of its six shortcut keys got a list of actions.

## Does your core have it?

Run this in the root of your core:

```
grep -n M2M.CFM_BANKS M2M/rom/sysdef.asm
```

If it finds nothing, you do not have it.

## Files

- `M2M/rom/sysdef.asm` (`M2M$CFM_BANKS`), `M2M/rom/options.asm`, `M2M/rom/optm_deps.asm`, `M2M/rom/shell_vars.asm` (`OLD_SETTINGS`), `M2M/rom/strings.asm`
- `M2M/vhdl/QNICE/qnice.vhd`: the register `control_m_o` and its address
- `M2M/vhdl/qnice_wrapper.vhd`, `M2M/vhdl/framework.vhd`, `M2M/vhdl/top_mega65-r3.vhd` to `-r6.vhd`: the way of the bits to the core
- `CORE/vhdl/mega65.vhd`: the ports `qnice_osm_control_i` and `main_osm_control_i`
- `CORE/vhdl/config.vhd`: the case `SEL_OPTM_ICOUNT`

## How to take it over

1. Take the firmware and the VHDL together. The firmware writes 32 banks of 16 bits. With the old hardware the upper 16 banks would overwrite the lower ones.
2. Change 255 to 511 in the vectors of the menu bits, from `qnice.vhd` through the tops to `mega65.vhd`. The general purpose register `qnice_gp_reg` stays at 256 bits. In `qnice.vhd` the address of the register needs a fifth bit as well: `reg_cfm_addr` gets the range 0 to 31, and behind `cfm_addr_we` it takes `cpu_data_out(4 downto 0)`. If you forget this, everything builds, but the lines from 256 on switch the lines from 0 on. Only the suite `menu-bits` notices it, so take it along.
3. In `framework.vhd` the clock crossing `i_qnice2main` grows by 256 bits, and all entries behind the menu bits move up by 256. If your core has added signals there, count again.
4. In `config.vhd`, `SEL_OPTM_ICOUNT` returned only eight bits. A menu with 300 lines would look like one with 44.
5. A large menu needs more RAM. Each line takes four words on the heap of the menu plus its text, and the Shell stops with a message when `MENU_HEAP_SIZE` in `m2m-rom.asm` is too small. Raise `MENU_HEAP_SIZE` and lower `HEAP_SIZE` by the same number. The general stack gets what is left between the heap and `0xFEE0`, minus `B_STACK_SIZE`, and `OPTM_RUN` and `OPTM_SHOW` each take one word per line from it: a menu of N lines needs 2 N words. `STACK_SIZE` does not reserve these words, it only says how many there have to be. The suite `stack-room` checks both, see `fix-shell-stack-sizes.md`; without it, nothing does.
6. The complete text of the menu has to stay below 4096 characters, because the firmware reads it through one window.

It costs up to about 1,500 flip-flops, not measured: 256 in `qnice.vhd` and five for each of the 256 new bits in the clock crossing. Vivado may keep them for the bits that the core does not use, too.

## Test

`python3 run_tests.py menu-bits menu-struct optm-deps menu-nav menu-start config-menu`

## Origin

C64MEGA65, issue #142, commit `ea48c0d1` by sy2002. New in the template: the error message about the size of the menu shows the size.
