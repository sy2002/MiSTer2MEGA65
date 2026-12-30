#!/usr/bin/env python3
"""Test of the 512 bits of the menu, in a simulation of QNICE.

menu_bits_test.asm sets and reads the bits with the routines of the Shell, and
it loads and saves settings files of up to 512 bytes. It
runs on the real CPU inside of M2M/vhdl/QNICE/qnice.vhd, which contains the
register. menu_bits_tb.vhd looks at the result.

done by sy2002 in 2026 and licensed under GPL v3
"""

import os
import random
import re
import subprocess
import tempfile

from testbed import HERE, QNICE, TestbedError, assemble, compare, report, routine

ROOT = os.path.join(HERE, "..", "..", "..")
GHDL = os.environ.get("GHDL", "ghdl")

# QNICE in the order in which the files depend on each other
FILES = """M2M/vhdl/QNICE/qnice_globals.vhd M2M/QNICE/vhdl/tools.vhd M2M/QNICE/vhdl/cpu_constants.vhd
    M2M/QNICE/vhdl/alu_shifter.vhd M2M/QNICE/vhdl/alu.vhd M2M/QNICE/vhdl/register_file.vhd
    M2M/QNICE/vhdl/qnice_cpu.vhd M2M/QNICE/vhdl/block_rom.vhd M2M/QNICE/vhdl/block_ram.vhd
    M2M/QNICE/vhdl/byte_bram.vhd M2M/QNICE/vhdl/fifo.vhd M2M/QNICE/vhdl/basic_uart.vhd M2M/QNICE/vhdl/bus_uart.vhd
    M2M/QNICE/vhdl/EAE.vhd M2M/QNICE/vhdl/sdcard.vhd M2M/QNICE/vhdl/cycle_counter.vhd M2M/vhdl/QNICE/qnice_mmio.vhd
    M2M/vhdl/QNICE/sdmux.vhd M2M/vhdl/QNICE/qnice.vhd""".split()

# GHDL does not accept these lines, Vivado does. So the test changes copies.
CHANGES = {
    "block_rom.vhd": (r"file\s+rom_file\s*:\s*text\s+is\s+in\s+rom_file_name;",
                      "file rom_file : text open read_mode is rom_file_name;"),
    "cycle_counter.vhd": (r"(\n(\s*)when \"11\" => [^\n]*\n)", "\\1\\2when others => null;\n"),
    # Without a card the controller only gets in the way: empty body
    "sdcard.vhd": (r"(?s)(\bend\s+(?:entity\s+)?sdcard\s*;).*", """\\1
        architecture empty of sdcard is
        begin
           data_out <= (others => '0'); sd_reset <= '1'; sd_clk <= '0'; sd_mosi <= '1';
        end architecture empty;
        """),
}


def settings_file():
    """The loop that loads the settings as a routine, and the files for it."""
    with open(os.path.join(HERE, "..", "options.asm")) as f:
        loop = re.findall(r"^ +MOVE +M2M\$CFM_ADDR, R0 +; R0: select \"bank\".*?(?=^_HLP_CA_15 )", f.read(), re.M | re.S)
    if len(loop) != 1:
        raise TestbedError("options.asm: the loop that loads the settings is not where it was")
    chance = random.Random(512)
    data = [chance.randrange(2) for _ in range(512)]
    lines = ["TB_LOAD SYSCALL(enter, 1)", loop[0], "_HLP_CA_15 SYSCALL(leave, 1)", " RET",
             "TB_SIZES .DW 1, 35, 256, 257, 512, 0", "TB_BYTES"]
    lines += [" .DW " + ", ".join(map(str, data[at:at + 16])) for at in range(0, 512, 16)]
    return "\n".join(lines) + "\n"


def variables():
    """The variables of ../shell_vars.asm that the code uses, and the one behind them."""
    with open(os.path.join(HERE, "..", "shell_vars.asm")) as f:
        found = re.findall(r"^CONFIG_FILE .*\nOLD_SETTINGS .*\nINITIAL_SD .*\n", f.read(), re.M)
    if len(found) != 1:
        raise TestbedError("shell_vars.asm: the variables are not where they were")
    return found[0]


def simulate(folder, rom):
    """Return the output of the simulation, or of the first step that fails."""
    files = []
    for name in FILES:
        path, name = os.path.join(ROOT, name), os.path.basename(name)
        if name in CHANGES:
            with open(path) as f:
                text, found = re.subn(CHANGES[name][0], CHANGES[name][1], f.read())
            if not found:
                raise TestbedError("%s does not contain the line that the test changes" % name)
            path = os.path.join(folder, name)
            with open(path, "w") as f:
                f.write(text)
        files.append(path)
    options = ["--std=08", "-frelaxed", "-fsynopsys"]
    for command in (["-a"] + options + files + [os.path.join(HERE, "menu_bits_tb.vhd")],
                    ["-e"] + options + ["menu_bits_tb"],
                    ["-r"] + options + ["menu_bits_tb", "-gG_ROM=" + rom, "--ieee-asserts=disable",
                                       # the ROM is one large object
                                       "--max-stack-alloc=0"]):
        done = subprocess.run([GHDL] + command, cwd=folder, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        if done.returncode != 0:
            break
    return re.findall(r"^.*(?:error|failure\)?|note\)?): (.*)$", done.stdout.decode("latin-1"), re.M)


def test():
    code = "".join(routine("tools.asm", name) for name in ("M2M$GET_SETTING", "_M2M$GOSSTTNG", "M2M$SET_SETTING"))
    code += "".join(routine("options.asm", name) for name in ("ROSM_REM_OLD", "ROSM_NO_SETTING", "ROSM_CHANGES", "ROSM_SAVE"))
    code += settings_file()
    code = re.sub(r"SYSCALL\(f32_(fseek|fread|fwrite|fflush), 1\)", lambda m: "RSUB TB_%s, 1" % m.group(1).upper(), code)
    with tempfile.TemporaryDirectory() as folder:
        out = assemble("menu_bits_test", folder, {"menu_bits_code.asm": code, "menu_bits_vars.asm": variables()})
        rom = os.path.join(folder, "menu_bits_test.rom")
        subprocess.run([os.path.join(QNICE, "assembler", "qasm2rom"), out, rom], stdout=subprocess.DEVNULL)
        return [compare("the bits and the settings files of 512 lines", ["menu_bits_tb: done"], simulate(folder, rom))]


if __name__ == "__main__":
    report(test)
