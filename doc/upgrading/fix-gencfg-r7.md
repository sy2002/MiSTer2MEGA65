# The Shell controls when the core leaves the reset

- Kind: fix
- Area: firmware
- Size: S

## What goes wrong without it

After power-on the core is in reset, with keyboard and joysticks connected. `RP_SYSTEM_START` in `gencfg.asm` should release the reset after `RESET_COUNTER` loops and connect only the devices that `config.vhd` allows. It writes to the control register of QNICE through the register `R7`. Since M2M V2.0.0 the instruction that gives `R7` its value is missing, so these writes go to a random address.

The core therefore stays in reset until `START_CONNECT` in `shell.asm` releases it: after the welcome screen and after the callback `PREP_START`. `RESET_COUNTER` and the switches `KEYBOARD_AT_RESET`, `JOY_1_AT_RESET` and `JOY_2_AT_RESET` have no effect, and a word of the RAM can be damaged.

If you only add the missing instruction, the core starts much earlier: it runs behind the welcome screen and while `PREP_START` is still at work.

The repair therefore comes with a new switch in `config.vhd`, which decides when the core starts:

- `RESET_KEEP` is `true`: the core stays in reset until the welcome screen is closed and `PREP_START` has returned. Keyboard and joysticks stay connected all the time, so the core knows which keys and buttons the user holds when it leaves the reset. The three switches `*_AT_RESET` have no effect. All cores of V2.0.0 and V2.0.1 behave like this, and it is the setting of the template.
- `RESET_KEEP` is `false`: the core starts after `RESET_COUNTER` loops. It already runs behind the welcome screen and during `PREP_START`. The three switches `*_AT_RESET` work: if a switch is `false`, then the core does not see the device before `START_CONNECT`. The C64 core and the Amiga core start like this since August 2026. They have no welcome screen.

## Who needs it

Every core.

## Does your core have it?

Run this in the root of your core:

```
sed -n '/^RP_SYSTEM_START/,/RET/p' M2M/rom/gencfg.asm | grep 'MOVE *M2M.CSR, R7'
grep -n RESET_KEEP CORE/vhdl/config.vhd
```

No output of the first command: you have the defect. Output of the first and not of the second command: you have the missing instruction, but not the switch.

## Files

- `M2M/rom/gencfg.asm`, the routine `RP_SYSTEM_START`
- `M2M/rom/sysdef.asm`, the constant `M2M$CFG_RP_RELEASE`
- `CORE/vhdl/config.vhd`, the constant `RESET_KEEP` and its line in the function `getGenConf`
- `M2M/rom/shell.asm` and `CORE/m2m-rom/m2m-rom.asm`, only comments
- `M2M/rom/tests/system_start_test.asm`, `system_start_test.py` and `menu_model.py`, and two helpers in `M2M/rom/tests/testbed.py`
- `CORE/vhdl/tests/config/`

## How to take it over

1. Take `RP_SYSTEM_START` and the constant in `sysdef.asm`.
2. Take the constant `RESET_KEEP` in `config.vhd`, and in `getGenConf` the line `when 16 => return bool2slv(not RESET_KEEP);`. The value is inverted on purpose: the firmware releases the reset early only if it reads a 1. A `config.vhd` without this line returns 0 for the address, so a core that only takes the firmware behaves as if `RESET_KEEP` was `true`.
3. Choose the value. Take `true` if your core has a welcome screen, or if `PREP_START` prepares something that the core needs from its first moment on. Take `false` if your core already has the missing instruction and you want to keep its behavior.
4. If you set `RESET_KEEP` to `false`, look at `KEYBOARD_AT_RESET` and its two neighbors. If they are `false`, too, then a key that the user holds down while the core starts arrives at least 0.3 seconds later than the start, and not before the welcome screen is closed. A core that looks at the keyboard at its very beginning needs `KEYBOARD_AT_RESET` at `true`. Without the repair the core sees all devices all the time, whatever the switches say: set all three to `true` to keep it like this.

Your `config.vhd` has a `RESET_KEEP` that is the first line of `getGenConf` (`when 0`)? Then it is from V1.0.0 or older. Delete this line, the firmware does not read it.

## Test

`python3 run_tests.py system-start config-menu`

`system-start` is the test of this card. `config-menu` looks at all tables of `config.vhd`, so it also needs `feature-osm-deps.md`, `feature-menu-action-items.md` and `feature-menu-512-items.md`. Without them leave it out.

## Origin

The missing instruction: C64MEGA65, commit `c18c6d79`, and the Amiga core (AExp), commit `9699af7`, both by sy2002. In the Amiga core it is marked with `M2M-UPSTREAM gencfg-r7`. The switch and the repair of `*_AT_RESET` are new in the template.
