# From Quartus to Vivado: the pattern catalog

This chapter is for you if you have a MiSTer source file open that Vivado rejects, or a core that builds and does not work. It lists the places where the two tools differ, says how each one shows itself, and gives a replacement that a real core uses. You look something up here. To learn how a whole port goes, read [Porting](porting.md).

MiSTer cores are written for Quartus, the tool of Intel, and for a Cyclone V FPGA. The MEGA65 has an Artix-7 FPGA of Xilinx, and its tool is Vivado. Three things follow from that:

- **Parts of the chip have other names.** A MiSTer core gets its memories and its clock generator from modules that only exist in Quartus, like `altsyncram` and `altera_pll`. Vivado does not know them.
- **Quartus forgives more.** It accepts Verilog and VHDL that the language standards forbid. Vivado stops at most of these places with an error.
- **Some code means something else.** Vivado accepts it, prints a warning at best, and builds another circuit than Quartus does.

## The rule that saves the most time

An error costs you minutes: Vivado names the file and the line, and you look it up here. The third kind costs days. The bitstream gets built, it meets timing, and one part of the machine is dead. **So read the warnings of the first build before you put the bitstream on the machine.** They come from two steps. The *synthesis* turns the sources into logic, and the *implementation* places this logic on the chip and connects it. `CORE/build_all.sh` writes the messages of both into one file, `CORE/build_R6.log` (with the name of your board). These are the ones that matter:

| Message | What it says | What it means for you |
| --- | --- | --- |
| `Synth 8-3848` | `Net fdd[0].fd_any does not have driver` | Nothing drives this signal, and it reads 0. Look at each one. Often it is [a name used in an instance before its declaration](#a-name-used-in-an-instance-before-its-declaration). These are always there and harmless: the pins `kb_tck_o`, `kb_tms_o`, `kb_tdi_o` and `kb_jtagen_o` of the board, and `i_ldrm` in `ascal.vhd`, the scaler for HDMI |
| `Synth 8-6859`, `Synth 8-3352` | `multi-driven net` | Two parts of the design drive the same bit. This does not stop the synthesis: it goes on, and the value is wrong. A later step can stop with `MDRV-1`. Find the second driver and remove it |
| `Synth 8-3876` | `$readmem data file '...' is read successfully` | This line has to be there, once for each file that your Verilog sources load. If it is missing, the ROM is empty: [Did Vivado read the file?](#did-vivado-read-the-file) |
| `Synth 8-7186` | the array is `not inferred as ram due to incorrect usage` | The memory became thousands of flip-flops: [An array that does not become a RAM](#an-array-that-does-not-become-a-ram) |
| `Synth 8-5835` | `Resources of type BRAM have been overutilized` | The block RAM is used up, and Vivado builds the rest from logic: [Block RAM turns into logic](#block-ram-turns-into-logic) |
| `Synth 8-295` | `found timing loop` | Logic feeds its own input without a flip-flop in between. Find the loop and break it with a register |
| `Synth 8-6901`, `Synth 8-8895` | a name is used before it is declared | Harmless in most places. Compare the names with the messages `Synth 8-3848` |
| `No pins matched`, `No cells matched`, `No valid object(s) found` | a constraint found no object | The constraint has no effect: [Constraints that match nothing](#constraints-that-match-nothing). This one comes from the implementation |

This command finds them:

```
grep -nE 'does not have driver|multi-driven|readmem|8-7186|8-5835|8-295[^0-9]|8-6901|8-8895|matched|No valid object' CORE/build_R6.log
```

After a build in the window of Vivado, search two files instead: `CORE/CORE-R6.runs/synth_1/runme.log` for the synthesis and `CORE/CORE-R6.runs/impl_1/runme.log` for the implementation. The messages about constraints are in the second one.

**Vivado prints each message number only about 100 times per run.** After that it is silent, and a new warning with the same number does not appear. The C64 core reached this limit with `Synth 8-6901` and `Synth 8-7129` from sources that are all right. So the harmless ones have to be hidden, and then the others get printed. `CORE/m2m-rom/synth_pre.tcl`, the script that Vivado runs before each synthesis, does this for four groups of messages that come from the files of the template:

| Message | Only if it contains | Where it comes from |
| --- | --- | --- |
| `Synth 8-7129` | `xpm_memory_base` | a FIFO of Xilinx, which leaves ports open that it does not use |
| `Synth 8-6014` | `av_pipeline` | the stages that draw the menu and the filter for the sound carry values along that nobody reads, and the synthesis removes them |
| `Constraints 18-4570` | `i_hyperram` | 11 registers of the HyperRAM have two rules for their place, and the right one wins |
| `Designutils 20-1567` | `common.xdc` | the synthesis leaves out a rule about hold times, and the implementation applies it |

These messages were read in the logs of the C64 core. Their causes are in the files of the template as well, but no log of the template was made with these rules.

The sources of a MiSTer core bring harmless messages of their own. Add rules for them at the end of the script. The C64 core has these:

```
foreach id {{Synth 8-6901} {Synth 8-10180} {Synth 8-8895} {Synth 8-9661} {Synth 8-9400} {Synth 8-4747}} {
    set_msg_config -id $id -string {{C64_MiSTerMEGA65}} -suppress
}
```

`-string` limits the rule to messages that contain this text, here the folder of the MiSTer core. The same number still appears for all other files, and a rule changes only the log and not the circuit. Never hide `Synth 8-3848`, and look at each message that you hide once. If you want to see everything, take the rules out for one build.

## How to use the catalog

Fix errors first. In Vivado, "Open Elaborated Design" reads all sources and connects the modules, without building anything. This is called elaboration. It takes minutes and not an hour, and it stops at the first error, so you fix one, start again, and repeat this until it is quiet. You find many of these errors before that, without Vivado: see [Checks without Vivado](#checks-without-vivado).

Each entry says what the MiSTer source looks like, what Vivado does with it, what to write instead, and which core did it. The examples come from three cores whose sources are public. The name of the repository stands in front of a path, and the path belongs to the commit in this table:

| Name | Commit | The MiSTer core in it |
| --- | --- | --- |
| `C64MEGA65` | [`7773d0ac`](https://github.com/MJoergen/C64MEGA65/tree/7773d0ac37d4545f6e367c9dfdc8e3bc33dda18f) | `CORE/C64_MiSTerMEGA65`, a submodule: [`9026e14`](https://github.com/MJoergen/C64_MiSTerMEGA65/tree/9026e14683df93c98c90a20b2a9eddcb84db2ea0) of `MJoergen/C64_MiSTerMEGA65` |
| `AExp`, the Amiga 500 | [`0ffd8f1`](https://github.com/sy2002/AExp/tree/0ffd8f1f94d824a9f8caa3b3a738383b01b6006d) | `CORE/Minimig_MiSTerMEGA65`, a submodule: [`2dcb273`](https://github.com/sy2002/Minimig_MiSTerMEGA65/tree/2dcb273f2f9947f08376f185adf5e85312229e9e) of `sy2002/Minimig_MiSTerMEGA65` |
| `gbc4mega65`, the Game Boy | [`5fc0ad7`](https://github.com/sy2002/gbc4mega65/tree/5fc0ad7b8f612b8ea37895581464f642f8638d6d) | `CORE/GameBoy`, a copy of the files |

Take these commits and not the default branch: the one of the C64 core is older and does not have all of the examples. After `git clone` and `git checkout <commit>`, the command `git submodule update --init CORE/C64_MiSTerMEGA65` fetches the files of the MiSTer core. In the Amiga core the folder is `CORE/Minimig_MiSTerMEGA65`, and the Game Boy core does not need this step.

Change the MiSTer sources as little as possible, and leave a comment with your name and the original line at each change. The next version of the MiSTer core has to be merged some day, and then these comments tell what belongs to the MEGA65.

## Find your problem

| You see | It is about | Entry |
| --- | --- | --- |
| **The build stops** | | |
| unknown module `altsyncram` | a direct use of Intel's RAM | [`altsyncram` in Verilog](#altsyncram-in-verilog) |
| no library `altera_mf` | RAM wrapper files | [RAM wrappers around `altera_mf`](#ram-wrappers-around-altera_mf) |
| unknown module `altera_pll` | MiSTer's clock generator | [The PLL of MiSTer](#the-pll-of-mister) |
| unknown module `pll_cfg` | a clock that changes while the machine runs | [A PLL that changes its frequency](#a-pll-that-changes-its-frequency) |
| `Synth 8-1873`: `declarations not allowed in unnamed block` | a `reg` inside of an `always` block, in a `.v` file | [Variables in an unnamed block](#variables-in-an-unnamed-block) |
| `Synth 8-9339`: `data object 'old_vs' is already declared` | two blocks without a name that declare the same variable | [Variables in an unnamed block](#variables-in-an-unnamed-block) |
| `Synth 8-2576`: `procedural assignment to a non-register <name> is not permitted` | a missing `reg` | [A net that is written like a register](#a-net-that-is-written-like-a-register) |
| an instance cannot drive a `reg` | a `reg` that should be a `wire` | [A `reg` at the output of an instance](#a-reg-at-the-output-of-an-instance) |
| a name is unknown behind a `generate` | a wire that only exists in the branch | [A wire declared inside a generate branch](#a-wire-declared-inside-a-generate-branch) |
| a start value inside of a block is refused | SystemVerilog in plain Verilog | [A local variable with a start value](#a-local-variable-with-a-start-value) |
| `Synth 8-2671`: `single value range is not allowed in this mode of verilog` | SystemVerilog in a `.v` file | [SystemVerilog in a `.v` file](#systemverilog-in-a-v-file) |
| an error at `label : work.name` | the word `entity` is missing | [An instance without the word `entity`](#an-instance-without-the-word-entity) |
| `port map is not a static name or globally static expression`, or `process (all)` or `hread` is refused | the file is read as VHDL-93 | [VHDL-93 or VHDL-2008](#vhdl-93-or-vhdl-2008) |
| an old VHDL file uses a reserved word as a name | the file is read as VHDL-2008 | [VHDL-93 or VHDL-2008](#vhdl-93-or-vhdl-2008) |
| `Synth 8-448`: `named port connection '...' does not exist` | upper and lower case | [Upper and lower case of port names](#upper-and-lower-case-of-port-names) |
| VHDL refuses the name of a port | names like `_hsync` and `on` | [Port names that the other language does not allow](#port-names-that-the-other-language-does-not-allow) |
| `Synth 8-3302`: `unable to open file` | the path of a file that VHDL reads | [Where a relative path starts](#where-a-relative-path-starts) |
| the log ends with `Killed` or `std::bad_alloc`, without an error | a constant of the size of a memory | [A default value as large as a memory](#a-default-value-as-large-as-a-memory) |
| Vivado crashes when it opens the project | a wrong word in the `.xpr` | [The type that crashes Vivado](#the-type-that-crashes-vivado) |
| **The build ends, and the machine is wrong** | | |
| `Synth 8-6859` or `Synth 8-3352`: `multi-driven net` | two drivers for the same bit | [The table of messages](#the-rule-that-saves-the-most-time) |
| `Synth 8-3848`: `does not have driver`; a part of the machine is dead | an instance connected to nothing | [A name used in an instance before its declaration](#a-name-used-in-an-instance-before-its-declaration) |
| a ROM is empty | the attribute `ram_init_file` | [The attribute `ram_init_file` does nothing](#the-attribute-ram_init_file-does-nothing) |
| a ROM is empty | the path of its file | [Where a relative path starts](#where-a-relative-path-starts) |
| a ROM has scrambled contents | wrong digits or the wrong direction | [A ROM in VHDL that reads its file](#a-rom-in-vhdl-that-reads-its-file) |
| the machine crashes now and then after a RAM was replaced | another read time, or old in the place of new data | [Memory](#memory) |
| a RAM has the wrong size | generics in the wrong order | [Parameters by position](#parameters-by-position) |
| two drives get each other's data | arrays that run in opposite directions | [Arrays on a port arrive in the opposite order](#arrays-on-a-port-arrive-in-the-opposite-order) |
| a flag never changes, in the simulation it does | an `alias` in VHDL | [A write through an alias that gets lost](#a-write-through-an-alias-that-gets-lost) |
| the simulation and the hardware differ in logic without a clock | a missing signal in the list of a process | [An incomplete sensitivity list](#an-incomplete-sensitivity-list) |
| time of day or sound have the wrong speed | counters with a fixed frequency | [A PLL that changes its frequency](#a-pll-that-changes-its-frequency) |
| **The build is too large, or misses its timing** | | |
| `Synth 8-7186`, thousands of flip-flops too many | an array that is no RAM | [An array that does not become a RAM](#an-array-that-does-not-become-a-ram) |
| `Synth 8-5835`, or a path that is much too slow and leads from QNICE, the small CPU of the template, into the core | block RAM built from logic | [Block RAM turns into logic](#block-ram-turns-into-logic) |
| one memory with ports of different width | bytes here, bits there | [A RAM with two different widths](#a-ram-with-two-different-widths) |
| a violation between two clocks inside of a MiSTer module | no synchronizer, or one without a constraint | [Two clock inputs and no synchronizer](#two-clock-inputs-and-no-synchronizer), [MiSTer's own synchronizer needs a constraint](#misters-own-synchronizer-needs-a-constraint) |
| a hold violation on a clock from logic | divided and gated clocks | [Divided and gated clocks](#divided-and-gated-clocks) |
| `No pins matched`; a constraint seems to have no effect | a wrong name or pattern | [Constraints that match nothing](#constraints-that-match-nothing) |
| a limit is ignored | a false path is stronger | [Which constraint wins](#which-constraint-wins) |

## Memory

This is the largest group. A MiSTer core gets its RAMs and ROMs in three ways: from an array in plain Verilog or VHDL, from a direct use of Intel's module `altsyncram`, or from a small set of wrapper files (`spram`, `dpram`, `bram.vhd`) with `altsyncram` inside.

Plain arrays usually need no change. Vivado recognizes the way in which they are written and builds a block RAM (the memory blocks of the FPGA, 4 KB each), as Quartus does. `C64MEGA65: CORE/C64_MiSTerMEGA65/rtl/spram.vhd` is such a file, compiled as it came from MiSTer.

**Before you replace a memory, write down what the old one does.** The rest of the core was written against exactly this behavior. For `altsyncram` all of it is in the parameters:

| Question | Where `altsyncram` says it |
| --- | --- |
| How many words, how wide, and is it the same on both ports? | `numwords_a`, `width_a`, `widthad_a`, and the same with `_b` |
| How many clocks does a read take? | one, plus one more for each output register: `outdata_reg_b` is `UNREGISTERED` or the name of a clock |
| What does a read show while the same address is written? | `read_during_write_mode_port_a` for the port that writes, `read_during_write_mode_mixed_ports` for the other one |
| Can single bytes be written, and which bit stands for which byte? | `width_byteena_a`, `byte_size`. Bit 0 is the byte `data[7:0]` |
| Do the enable inputs do anything? | `clock_enable_input_a` is `NORMAL` or `BYPASS` |
| What is in it after power-on? | `init_file`, or zeros if `power_up_uninitialized` is `FALSE` |

A read that comes one clock later than before, or old data in the place of new data, gives a machine that crashes now and then. No message tells you about it.

### The attribute `ram_init_file` does nothing

**Source.** An array with an attribute that names a file with the contents, `(* ram_init_file = INITFILE *) reg [DATAWIDTH-1:0] ram[1<<ADDRWIDTH];` in Verilog, or `attribute ram_init_file of ram : variable is INIT_FILE;` in VHDL. **Vivado** ignores the attribute and says nothing. The ROM is full of zeros. A character generator shows nothing, a CPU with this ROM hangs.

**Replacement.** First look whether the memory needs contents at all: many modules carry the attribute with an empty default, and there you delete it. A real ROM becomes one of the next two patterns, and its file has to be converted ([The format of the file](#the-format-of-the-file)). **Example.** `C64MEGA65: CORE/C64_MiSTerMEGA65/rtl/iec_drive/iecdrv_misc.sv` split the MiSTer module into `iecdrv_mem`, a RAM without the attribute, and `iecdrv_mem_rom`, the next pattern.

### A ROM that the firmware can replace

**Source.** A ROM like the one above that the user may want to exchange, for example the system ROM of a disk drive.

**Replacement.** Use the RAM of the template, `dualport_2clk_ram` in `M2M/vhdl/2port2clk_ram.vhd`. It can read a file at build time, and each of its two ports can work on the falling edge of the clock. QNICE needs this, the small CPU that loads files from the SD card. A thin module with the old name keeps the instances in the MiSTer core as they are. This is the C64 core's, without its port list:

```
module iecdrv_mem_rom #(parameter DATAWIDTH, ADDRWIDTH, INITFILE=" ", FALLING_A=1'b0, FALLING_B=1'b0)
...
dualport_2clk_ram #(
   .ADDR_WIDTH(ADDRWIDTH),
   .DATA_WIDTH(DATAWIDTH),
   .FALLING_A(FALLING_A),
   .FALLING_B(FALLING_B),
   .ROM_PRELOAD(INITFILE != " " ? 1'b1 : 1'b0),
   .ROM_FILE(INITFILE),
   .ROM_FILE_HEX(1'b1)
) ram (
```

Two details decide whether it works:

- **The path of the file** does not start where you expect it: [Where a relative path starts](#where-a-relative-path-starts).
- **The number of clocks.** The MiSTer module `iecdrv_mem` puts the address into a register before the RAM sees it, so a read takes two clocks. The new module does the same for the port of the machine. It leaves the register out at the port of QNICE, which works on the falling edge and expects the data after half a clock.

**Example.** `C64MEGA65: CORE/C64_MiSTerMEGA65/rtl/iec_drive/iecdrv_misc.sv`, used in `c1541_multi.sv` and `c1581_multi.sv` next to it. In VHDL no wrapper is needed: the instance `bios` in `gbc4mega65: CORE/vhdl/mega65.vhd` is a `dualport_2clk_ram` with a free boot ROM as contents, which the firmware replaces if the user has the original on the SD card. [Memory](memory.md) has a table of the generics.

### A ROM in VHDL that reads its file

**Source.** A VHDL ROM with `ram_init_file` that nobody has to replace while the machine runs.

**Replacement.** A function that reads the file during the elaboration. The array gets its start value from it:

```vhdl
	subtype word_t is std_logic_vector((DATA_WIDTH-1) downto 0);
	type memory_t is array(0 to 2**ADDR_WIDTH-1) of word_t;

   impure function read_romfile(rom_file_name : in string) return memory_t is
      file     rom_file  : text;
      variable line_v    : line;
      variable rom_v     : memory_t;
   begin
      file_open(rom_file, rom_file_name, read_mode);
      for i in memory_t'range loop
         if not endfile(rom_file) then
            readline(rom_file, line_v);
            hread(line_v, rom_v(i));
         end if;
      end loop;
      return rom_v;
   end function;

	shared variable ram : memory_t := read_romfile(INIT_FILE & ".hex");
```

The file needs `use STD.textio.ALL;` and the type `VHDL2008` in the project ([VHDL-93 or VHDL-2008](#vhdl-93-or-vhdl-2008)), because older VHDL has no `hread` for a `std_logic_vector`. Two mistakes give a ROM with scrambled contents, and Vivado has no message for them:

- **`read` in the place of `hread`.** `read` expects the digits 0 and 1, `hread` expects hexadecimal digits. The simulator nvc stops at the first wrong digit, so a small test bench, VHDL code that runs only this ROM in the simulator, finds the mistake.
- **The direction of the array.** MiSTer declares `array(2**ADDR_WIDTH-1 downto 0)`. The loop goes through the range from left to right, so the first line of the file would land at the highest address. Turn the range around: `0 to 2**ADDR_WIDTH-1`.

**Example.** `C64MEGA65: CORE/C64_MiSTerMEGA65/rtl/dprom.vhd`, which holds the character sets, the BASIC and the Kernal of the C64. Both mistakes were made there.

### `altsyncram` in Verilog

**Source.** A module that contains an instance of `altsyncram` and a long list of `defparam` lines. Quartus writes such files itself. **Vivado** does not know the module and stops.

**Replacement.** Keep the name of the module and its ports, and write the behavior as an array. The color table of the Amiga is a good example, because it uses nearly every option: 256 words of 32 bits, one clock, one port that writes and one that reads, single bytes can be written, and a read of an address that is being written shows the old data.

```verilog
	reg [31:0] ram [0:255];
	reg [31:0] q_reg;

	always @(posedge clock) begin
		if (enable) begin
			// read first (samples pre-write content) -> OLD_DATA on
			// read-during-write collisions, 1 cycle read latency
			q_reg <= ram[rdaddress];
			if (wren) begin
				if (byteena_a[0]) ram[wraddress][ 7: 0] <= data[ 7: 0];
				if (byteena_a[1]) ram[wraddress][15: 8] <= data[15: 8];
				if (byteena_a[2]) ram[wraddress][23:16] <= data[23:16];
				if (byteena_a[3]) ram[wraddress][31:24] <= data[31:24];
			end
		end
	end

	assign q = q_reg;
```

An `initial` block in front of it sets all words to zero. Vivado uses such a block as the contents after power-on.

- **Old or new data.** `q_reg <= ram[rdaddress]` with nonblocking assignments shows the old data. If the original says `NEW_DATA`, the port that writes has to put `data` into its output register itself, as `spram.vhd` of the C64 core does.
- **All users.** Search for every instance before you decide that an option is not needed. This table is used in two modules of the Amiga, `denise_colortable.v` and `denise_hamgenerator.v`, and only one of the two has an obvious name.

**Example.** `AExp: CORE/Minimig_MiSTerMEGA65/rtl/denise_colortable_ram_mf.v`. The old instance is still there as a comment.

### RAM wrappers around `altera_mf`

**Source.** VHDL files that begin with `LIBRARY altera_mf;`, and dozens of instances of the entities in them. **Vivado** does not have this library and stops.

**Replacement.** There are two ways.

*Replace the instances.* If the core uses one simple two-port RAM in a few places, put `dualport_2clk_ram` there. Its ports have the names of the `dpram` with two clocks in many MiSTer cores (`clock_a`, `address_a`, `data_a`, `wren_a`, `q_a`, and the same with `_b`), and its first two generics are the address width and the data width, as in `dpram`. In the Game Boy core this was a search and replace for five instances, `dpram #(13) vram0 (` became `dualport_2clk_ram #(13) vram0 (`. An instance that uses `cs_a`, `enable_a` or a single `clock` needs more than that.

*Rewrite the wrapper file.* If the core has many instances with many options, keep every entity and rewrite what is inside. The Amiga core did this with all five entities of its `bram.vhd`. The rules:

- Keep the names, the order and the defaults of the generics and ports. Verilog files pass the generics [by position](#parameters-by-position) and leave ports open that have a default value in VHDL.
- Copy the odd behavior too. The original `spram_sz` ignores its input `enable`, and `cs` at `'0'` makes the output all ones. Some module may depend on it.
- If you leave an option out, make its use an error. The Amiga core has no RAM with a `.mif` file and says so:

```vhdl
	assert (mem_init_file = " ") or (mem_init_file = "") or (mem_init_file = "UNUSED")
		report "dpram_dif (AExp Vivado port): mem_init_file is not supported"
		severity failure;
```

**Vivado looks at an assertion only if `synth_design` runs with the option `-assert`.** The four projects of the template have it, so the synthesis stops at an instance that uses the missing option. Without Vivado you find only a part of these places. The suite `core-vhdl` evaluates the assertions with `severity failure`, but it does not read Verilog, so it does not see an instance in a Verilog file. `project-vhdl` reads the files of all projects and evaluates no assertion. So search all instances for the option yourself before you leave it out. An assertion about a signal, which only a simulation can judge, must not reach the synthesis: put `-- synthesis translate_off` in front of it and `-- synthesis translate_on` behind it. VHDL files of a MiSTer core can have some of these, and the suite `build-tcl` names the file and the line. If you cannot change the file, look at the assertion and write the path into the list `REVIEWED_ASSERTIONS` in `CORE/tests/build_scripts/test_build_tcl.py`. [Memory](memory.md#the-frame-buffer-of-the-hdmi-scaler) has another example of an assertion that stops the build.

**Example.** `AExp: CORE/Minimig_MiSTerMEGA65/rtl/bram.vhd`, and `gbc4mega65: CORE/GameBoy/gb.v` and `sprites.v`.

### A RAM with two different widths

**Source.** One port reads and writes bytes, the other one single bits of the same memory: `ram[address_b_d[ADDRWIDTH+2:3]][address_b_d[2:0]] <= data_b_d;` **Vivado** 2019.2 could not synthesize this. Newer versions were not tried.

**Replacement.** Eight RAMs of one bit. The wide port uses all of them, the narrow port uses the one that the lower address bits select. Delay these select bits for a read by as many clocks as the RAM needs, otherwise they belong to the next address. **Example.** The module `iecdrv_bitmem` in `C64MEGA65: CORE/C64_MiSTerMEGA65/rtl/iec_drive/iecdrv_misc.sv`. It is inside a comment, because the core does not build the part that needs it, so take it as an idea and not as tested code. If you only have to write single bytes of a wider word, use `dualport_2clk_ram_byteenable` in `M2M/vhdl/` instead.

### The attribute `ramstyle`

**Source.** `(* ramstyle = "no_rw_check" *) reg [15:0] tile_map_ram[32*28];` **Vivado** ignores the attribute. Its own is called `ram_style`, with an underscore, and it has other values:

| Quartus | What the author wanted | Vivado |
| --- | --- | --- |
| `ramstyle = "logic"` | no memory block | `ram_style = "distributed"` for RAM made of logic (LUT RAM), or `"registers"` for flip-flops |
| `ramstyle = "M10K"` | a memory block | `ram_style = "block"` |
| `ramstyle = "no_rw_check"` | "I promise that nobody reads an address while it is written" | nothing. It tells you that your replacement may show old or new data |

**Replacement.** Leave the Quartus attribute where it is. Add `ram_style` only where the kind of memory matters. It does for a small memory between two clocks, see [Block RAM turns into logic](#block-ram-turns-into-logic). **Example.** `M2M/vhdl/av_pipeline/ascal.vhd`, MiSTer's scaler, has both attributes at its two buffers `i_dpram` and `o_dpram`. `M2M/vhdl/controllers/hyperram/hyperram_fifo.vhd` shows `ram_style` in VHDL.

### An array that does not become a RAM

**Source.** An array that is read in several places, or with an index that a function calculates in the middle of an expression. **Vivado** builds a RAM only if the code follows a form that it knows. Otherwise it takes flip-flops, one for each bit, and prints `Synth 8-7186`. The circuit works, but it is huge. In the Amiga core a buffer of 256 words became about 4,000 flip-flops.

**Replacement.** Give the memory one read port in the simplest form, `secbuf_q <= secbuf(to_integer(secbuf_raddr));`, and calculate the address `secbuf_raddr` one clock earlier. This line stands alone at the top of the clocked process, outside of every `if`, and all readers take `secbuf_q`. If you do not want to think about forms at all, use `tdp_ram` or `dualport_2clk_ram` of the template, which Vivado recognizes. **Example.** `AExp: CORE/vhdl/adf_track_engine.vhd`, the signals `secbuf`, `secbuf_raddr` and `secbuf_q`.

### Block RAM turns into logic

Vivado decides by itself where a memory goes, and two of its decisions can hurt you.

**The block RAM is full.** The FPGA has 365 blocks. If the design asks for more, Vivado prints `Synth 8-5835` and builds some memories from LUTs, the small tables that all other logic of the FPGA consists of. The Amiga core lives with that, and its design still fits. For you it is an alarm: look which memories were moved, and put large ones into the HyperRAM, the external memory of the MEGA65 ([Memory](memory.md)).

**A small memory between two clocks becomes LUT RAM.** A block RAM needs a clock for a read. A LUT RAM does not: its output follows the address and the contents at once. If one side writes with the QNICE clock and the other side reads with the clock of the machine, there is suddenly a path from the one clock into the logic of the other. In the Game Boy core this happened to the boot ROM of 4 KB, and the path missed its time by more than 9 ns. The cure is one line in `CORE/CORE.xdc`:

```
set_property RAM_STYLE BLOCK [get_cells CORE/bios/i_tdp_ram/ram_reg*]
```

The path in it consists of the names of your instances. If you rename one, the line has no effect any more. `dualport_2clk_ram` has a generic that does the same without a path: `RAM_STYLE_SELECT => "block"`. **Example.** `CORE/vhdl/demo_rom.vhd` for the generic, `gbc4mega65: CORE/CORE.xdc` for the constraint.

## Clocks

### The PLL of MiSTer

**Source.** Nearly every MiSTer core has `pll.v` and a folder `pll` with `pll_0002.v`, in which an instance of `altera_pll` makes the clocks of the core from 50 MHz. **Vivado** does not know `altera_pll` and stops.

**Replacement.** Do not add these files to the project. The clock of the machine is made in `CORE/vhdl/clk.vhd`, by the clock generator of the Xilinx FPGA, `MMCME2_ADV`. It starts from the 100 MHz of the board, and three numbers decide the result. The Amiga core multiplies by 56.750 and divides by 5 and by 40, which gives 28.375 MHz. The Amiga's crystal has 28.37516 MHz, so this clock is off by 5.6 millionths. A real crystal is off by more. [Clocks and resets](clocks-and-resets.md) has the limits of these numbers, a script that finds them for your clock, and the way to a second clock.

If you want Vivado to read MiSTer's own top file for a first look at its errors, you need a stand-in for the PLL: a module with the name and the ports of `pll.v` and an `MMCME2_ADV` inside. The C64 core has one in `C64MEGA65: CORE/C64_MiSTerMEGA65/rtl/pll.vhd`. It is not part of the build. **Example.** The header of `AExp: CORE/vhdl/clk.vhd` calculates every number and checks every rule. `gbc4mega65: CORE/vhdl/clk.vhd` does it for two clocks, one of them twice as fast as the other.

### A PLL that changes its frequency

**Source.** A module `pll_cfg` next to the PLL, and a small state machine that writes to its `mgmt_` ports. This is how a MiSTer core switches between PAL and NTSC. **Vivado** does not know these modules either.

**Replacement.** Make all the frequencies all the time, and switch between them. `BUFGMUX_CTRL` is a part of the FPGA that changes from one running clock to another without a short pulse in between, and `BUFGCTRL` is the same with more options. All three cores work like this: the C64 core has four clocks (PAL and NTSC, each in two speeds that are very close together), the Amiga core and the Game Boy core have two speeds.

Then no part of the core may count with a fixed frequency any more. The C64 core hands the frequency of its PAL clock or of its NTSC clock in Hertz into the MiSTer sources, `clk32_speed` for the module with the time of day, and what measures time counts with it. It keeps this number also while the second clock of the standard runs, the one that fits the HDMI picture. The next paragraph has the reason. [Clocks and resets](clocks-and-resets.md) shows such a counter.

Decide for each counter whether it has to follow real time or the clock of the machine. The simulated disk drive of the C64 has to follow the machine: when the C64 runs 0.25 percent slower to fit the HDMI picture, the drive has to become slower by the same amount, otherwise *fast loaders* fail, programs that load faster because they count on the exact time that the drive needs. With the number of the original clock the drive becomes slower in the same way. **Example.** `C64MEGA65: CORE/C64_MiSTerMEGA65/rtl/fpga64_sid_iec.vhd` (`clk32_speed`) and `iec_drive_ce_proc` in `C64MEGA65: CORE/vhdl/main.vhd`, with the reason in its comment.

### Divided and gated clocks

**Source.** Logic that runs on a signal and not on the clock of the core. Either a register divides the clock (`always @(posedge clk_div)`), or the clock goes through a gate, as in the Game Boy: `wire clk = clk_sys & ce;`. **Vivado** builds it. The clock then travels through normal wiring and arrives at each flip-flop at another time. If a signal goes from a flip-flop on one of the two clocks to a flip-flop on the other, it can change before the second one has taken the old value (a hold violation).

**Replacement.** In new code, and wherever you can, use the clock of the core and a *clock enable*, a signal that is 1 for one period: `always @(posedge clk) if (ce_div)`. Most MiSTer cores are written like this. The Amiga is the model: `amiga_clk.v` makes the enables `clk7_en` and `clk7n_en` for its bus of 7 MHz, and everything runs on 28 MHz.

But look twice before you rewrite an old core that uses gated clocks on purpose. The Game Boy core keeps its gated clocks and meets timing. They are safe there because `speedcontrol.vhd` changes `ce` on the falling edge of `clk_sys`, when the clock is 0, so the gate never cuts a pulse. On the rising edge, `ce` would change while the clock is 1. **Example.** `AExp: CORE/Minimig_MiSTerMEGA65/rtl/amiga_clk.v`, `gbc4mega65: CORE/GameBoy/gb.v` and `speedcontrol.vhd`.

### A signal in the place of a reset

**Source.** `always @(posedge clk or posedge _as_and_cs)`: a signal of the core stands where a reset stands in other code. **Vivado** builds it correctly, but now this signal can set the flip-flop at any time.

**Replacement.** Usually none. It is safe if the signal comes straight out of a flip-flop of the same clock, because then Vivado checks its timing too. If it comes out of logic, it can have short false pulses, and each of them would set the register. **Example.** `AExp: CORE/Minimig_MiSTerMEGA65/rtl/minimig_m68k_bridge.v` and `paula_floppy.v` next to it. `AExp: CORE/CORE.xdc` lists both as paths to look at in each timing report.

### The `.sdc` files

**Source.** Timing constraints for Quartus, for example `Minimig.sdc`: "this path may take two clocks", "ignore this path". **Vivado** does not read them. Its own constraints are in `.xdc` files, and the names inside are different.

**Replacement.** Do not translate them. Read them as a list of the paths that their author found slow. Your FPGA is another one, the names have changed, and a constraint that allows a path more time than it has makes a machine that fails now and then. One of these files says about itself that its last lines "aren't really correct, but help fitting". The Amiga core meets timing without any of the exceptions of its MiSTer original. Write a constraint into `CORE/CORE.xdc` when your own timing report shows a path that needs one, and write the reason next to it. **Example.** `AExp: CORE/Minimig_MiSTerMEGA65/Minimig.sdc` and `rtl/fx68k/fx68k.sdc` (not used), against `AExp: CORE/CORE.xdc`.

## Verilog and SystemVerilog

Vivado follows the language standards more closely than Quartus. All entries of this section except the last one are errors: the synthesis stops until you have changed the source, or its type in the project.

### SystemVerilog in a `.v` file

**Source.** A file with the ending `.v` that uses SystemVerilog. Quartus reads both languages alike. **Vivado** goes by the ending: `.v` is Verilog, `.sv` is SystemVerilog. So the same line can be an error in the one file and right in the other. An example is an array with a size in the place of a range, `reg [15:0] custom_mirror[256];`. The message is `[Synth 8-2671] single value range is not allowed in this mode of verilog`, or a syntax error at a line that looks right. The next three entries have the same cause.

**Replacement.** Count the places in the file:

- *One or two:* change the line, here to `custom_mirror[0:255]`. This is what the Amiga core did in `cart.v`.
- *Several, or you do not want to touch the file:* tell Vivado that the file is SystemVerilog. In the project file it gets the type `SVerilog` ([What an entry looks like](#what-an-entry-looks-like)). SystemVerilog has more reserved words, for example `bit` and `do`, so an old file that uses one of them as a name fails with this type.

**Example.** `gbc4mega65: CORE/GameBoy/lcd.v` and `C64MEGA65: CORE/C64_MiSTerMEGA65/rtl/iec_drive/fdc1772.v` have the type. So do three files of the template, `scandoubler.v`, `iir_filter.v` and `audio_out.v`.

### Variables in an unnamed block

**Source.** A `reg` that is declared inside of an `always` block without a name. MiSTer code does this often. **Vivado**, in a plain Verilog file: `[Synth 8-1873] declarations not allowed in unnamed block`. A `.sv` file may do this, as `csync.sv` of the template does. Leave such files alone.

**Replacement.** Give the block a name, `always @(posedge clk) begin : label0`. Nothing else has to change. **Example.** `C64MEGA65: CORE/C64_MiSTerMEGA65/rtl/mos6526.v` (`label0`, `label1`). The Amiga core uses names that say what the block does, for example `mouse_cnt_blk` in `AExp: CORE/Minimig_MiSTerMEGA65/rtl/userio.v`.

If Vivado says `[Synth 8-9339] data object 'old_vs' is already declared`, look for two blocks that declare the same variable and have no name, or the same name. Give each block a name of its own. The variables can keep their names, as `st` does in the eight named blocks of `AExp: CORE/Minimig_MiSTerMEGA65/rtl/denise_bitplanes.v`.

### A `reg` at the output of an instance

**Source.** A signal is declared as `reg`, and the output of an instance drives it. **Vivado** wants a `wire` there in plain Verilog.

**Replacement.** `wire [7:0] oam_q;` in the place of `reg [7:0] oam_q;` **Example.** `gbc4mega65: CORE/GameBoy/sprites.v`, at the instance `oam_data`. The original line is in `gbc4mega65: doc/m2m/exceptions.md`.

### A local variable with a start value

**Source.** `reg [5:0] ide_cfg = 0;` inside of an `always` block that already has a name. In plain Verilog, **Vivado** allows a start value only outside of blocks.

**Replacement.** Move the declaration with its start value in front of the block. The value after power-on stays the same. **Example.** `ide_cfg` and `cpu_cfg` in `AExp: CORE/Minimig_MiSTerMEGA65/rtl/userio.v`.

### A net that is written like a register

**Source.** An output or a wire that gets its value in an `always` block, but is not declared as `reg`. This includes blocks without a clock, like `always_comb`. **Vivado:** `[Synth 8-2576] procedural assignment to a non-register <name> is not permitted`

**Replacement.** Add `reg`:

```verilog
	output reg [31:0] sd_lba[NDR],       // was: output [31:0] sd_lba[NDR],
reg [3:0] nibble_out;                  // was: wire [3:0] nibble_out;
```

If a line `assign` writes to the same name as well, Vivado says `[Synth 8-5972] variable '...' cannot be written by both continuous and procedural assignments`. Then find out which of the two is meant. **Example.** Commit [`d4745fd`](https://github.com/MJoergen/C64_MiSTerMEGA65/commit/d4745fd8617b6ed47eb2acecb430cea8f4d9e8fe) of `C64_MiSTerMEGA65` has all variants in one place.

### A wire declared inside a generate branch

**Source.** A wire is declared inside of `generate if (...) begin ... end` and used behind it. **Vivado** says that the name is unknown, because it only exists inside of the branch.

**Replacement.** Declare it in front of the `generate`, and keep only the assignments inside:

```
wire [7:0] R_in;

generate
	if(GAMMA && HALF_DEPTH) begin
		assign R_in = frz ? 8'd0 : {R,R};        // was: wire [7:0] R_in = ...
```

**Example.** `M2M/vhdl/controllers/MiSTer/video_mixer.sv`.

### A name used in an instance before its declaration

This is the most dangerous entry of the catalog, because the bitstream gets built.

**Source.** A module is instantiated inside of a `generate` block, and a signal in its port list is declared further down in the file:

```
generate
	for(i=0; i < FD_NUM; i = i+1) begin : fdd
		floppy floppy ( .select(fd_any && fdn == i), .motor_on(fd_motor), .step_in(step_in), ... );
	end
endgenerate
...
reg step_in, step_out;
wire fd_motor = EXT_MOTOR ? floppy_motor : motor_on;
```

**Vivado** does what the Verilog standard says: a name in the port list of an instance that is not declared yet is a new wire of one bit, and this wire lives in the block around the instance. Nothing drives it, so it reads 0. The real signal further down has the same name and no connection to the instance. Quartus connects the two. Vivado only warns, `[Synth 8-3848] Net fdd[0].fd_any does not have driver`.

In the C64 core this happened twice. The simulated 1581, a disk drive, did not see its motor, and its disk images never became ready. Later the same drive hung with a missing file on the SD card, because the ROM that it used in this case had no address.

**Replacement.** Move the declarations in front of the `generate` block. Do this for every signal that goes into an instance inside of a `generate`. Names that are used too early in other places, in an `always` block or on the right side of an `assign`, are connected correctly. Leave them: every moved line makes the next merge with MiSTer harder.

**The test suite `project-verilog` finds the lost signals** (`python3 run_tests.py project-verilog`, about a second). It reads the Verilog files of the Vivado projects with Icarus Verilog, a free simulator for Verilog. It needs a version of Icarus that warns about such a signal ([Testing](testing.md#the-tools) names one): with an older one, such as 12.0, the suite is skipped and says so. It finds the lost signals only when Icarus can read all files, because another mistake stops it before. In the old file of the C64 core this was an `always begin` without a sensitivity list. With this line repaired, the suite names all five signals, each with its line: `a generate block connects fd_any above its declaration. Vivado makes another signal of it, which nothing drives. Move the declaration up`. The word `generate` is optional in Verilog, and the suite does not need it: a `for` or an `if` around the instance is enough. An element of a vector at a port, such as `late[i]`, passes, because it makes no new wire.

For a file that is not in the projects yet, call Icarus yourself, with the option `-Wimplicit` ([Checks without Vivado](#checks-without-vivado) has the command). It says `warning: implicit definition of wire 'fd_any'.` and leaves the rest to you: only a warning for an instance inside of a `generate` block is a lost signal. Outside of such a block, the wire and the later declaration belong to the same module and become one signal: the Amiga core has six such warnings, for example for `hpos` in `agnus.v`, and works.

**Example.** Commits [`cd2368b`](https://github.com/MJoergen/C64_MiSTerMEGA65/commit/cd2368bbf623a436a9a069625669d800a0e3cdb0) (`fdc1772.v`) and [`1377b8d`](https://github.com/MJoergen/C64_MiSTerMEGA65/commit/1377b8d5160de6ceeb50ede482ebb7cfeae6d5b1) (`c1581_multi.sv`) of `C64_MiSTerMEGA65`.

## VHDL

MiSTer cores have less VHDL than Verilog, but it is often old.

### An instance without the word `entity`

**Source.** `cpu: work.T65 port map (...)` **Vivado** rejects it, and so do GHDL and nvc, two free simulators for VHDL. The standard wants the word `entity`.

**Replacement.** `cpu: entity work.T65 port map (...)`

A second problem often sits in the same files. Quartus does not mind if a file uses an entity that is defined further down in the same file. GHDL and nvc go from top to bottom and do not find it. Move the entity that is used in front of the one that uses it. **Example.** `C64MEGA65: CORE/C64_MiSTerMEGA65/rtl/cpu_6510.vhd`, and `AExp: CORE/Minimig_MiSTerMEGA65/rtl/bram.vhd` for both problems.

### An incomplete sensitivity list

**Source.** A process without a clock lists the signals that it depends on, and one is missing. **Vivado** builds the logic as if the list were complete. A simulator takes the list literally: the output does not change when the missing signal changes. So the simulation shows a mistake that the hardware does not have, or hides one that it has.

**Replacement.** Add the signal, or write `process (all)`. The second form needs the file type VHDL-2008. **Example.** `C64MEGA65: CORE/C64_MiSTerMEGA65/rtl/fpga64_buslogic.vhd` missed one signal in a list of dozens, `cs_UMAXnomapLoc`. `fpga64_sid_iec.vhd` next to it has `process(all)`.

### A write through an alias that gets lost

**Source.** VHDL can give one bit of a vector a second name: `alias timer_a_flag : std_logic is irq_flags(6);`. **Vivado** (2019.2 to 2021.2; newer versions were not tried) lost a write to `timer_a_flag`, without a message. The simulated disk drive never cleared the interrupt of its timer.

**Replacement.** Make the bit a signal of its own, and put it back where the whole vector is read:

```
signal irq_flags     : std_logic_vector(5 downto 0) := (others => '0');
signal timer_a_flag  : std_logic;
...
data_out  <= irq_out & timer_a_flag & irq_flags(5 downto 0);
```

This is one case, not a rule. The same file still writes to the six other bits of the vector through aliases, and they work. An alias that is only read is no problem either. But if a flag in a VHDL file refuses to change on the hardware and changes in the simulation, look whether an `alias` stands behind it. **Example.** `C64MEGA65: CORE/C64_MiSTerMEGA65/rtl/iec_drive/iecdrv_via6522.vhd`.

### VHDL-93 or VHDL-2008

**Source.** VHDL has versions, and each file of a Vivado project has a type that selects one. Without a type, Vivado reads a `.vhd` file as VHDL-93. **Vivado** rejects new syntax in a file without the type, for example `process (all)`, or `hread` for a `std_logic_vector`. If an expression stands in a port map, it says "port map is not a static name or globally static expression". In the other direction, VHDL-2008 has more reserved words, and an old file that uses one of them as a name fails.

**Replacement.** Give the type `VHDL2008` to your own files. All VHDL files of `M2M/` need it. For the VHDL files of the MiSTer core, try it as well, and leave the type out for a file that fails with it. **Example.** The C64 core and the Amiga core compile nearly all their VHDL as VHDL-2008. The Game Boy core leaves the type out for the 13 VHDL files of its MiSTer core: a record in `gbc4mega65: CORE/GameBoy/bus_savestates.vhd` has a field that is called `default`, which is a reserved word in VHDL-2008.

### A default value as large as a memory

This one comes from your own code and not from MiSTer. If a RAM gets a generic for its contents, and the default value of this generic has one bit for each bit of the memory, Vivado calculates this constant for every instance, needs more memory than the computer has, and dies. The log has no line with `ERROR`. Look for `Killed`, `tcmalloc` or `std::bad_alloc` at its end. Leave the size of the generic open and make the default empty, `INIT_VAL : std_logic_vector := ""`, as `C64MEGA65: M2M/vhdl/tdp_ram.vhd` does.

## The border between VHDL and Verilog

A core for the MEGA65 always has both languages: `M2M/`, `main.vhd` and `mega65.vhd` are VHDL, and most MiSTer cores are Verilog or SystemVerilog. No simulator here runs both together, but two suites compare the ports at this border, in seconds and without Vivado. Where VHDL uses a Verilog module, `project-vhdl` compares the names, the directions and the widths that are plain numbers. Where Verilog uses a VHDL entity, `project-verilog` compares the names of the ports and of the generics. What neither of them sees is in the entries below: upper and lower case, parameters by position, and the order of the elements of an array.

### How the two languages find each other

By name, and nothing else is needed. Verilog instantiates a VHDL entity as if it were a module. VHDL has two ways to instantiate a Verilog module, and Vivado accepts both:

| Form | Used in |
| --- | --- |
| a `component` with the name and the ports of the module, then `reu_inst : component reu` | `reu` in `C64MEGA65: CORE/vhdl/main.vhd`, `minimig_m65` in `AExp: CORE/vhdl/main.vhd`, `video_mixer` in `M2M/vhdl/av_pipeline/analog_pipeline.vhd` |
| `entity work.gb`, without a declaration | `gb` in `gbc4mega65: CORE/vhdl/main.vhd`, `iec_drive` in `C64MEGA65: CORE/vhdl/main.vhd` |

**Prefer the component.** The suite `core-vhdl` checks the VHDL of your core in seconds, and it does not read Verilog. It accepts a component whose module it does not know. At `entity work.gb` it stops, because this entity does not exist for it. The price of the component is that you copy the port list. `project-vhdl` compares the copy with the module.

A Verilog vector `[15:0]` fits to a `std_logic_vector(15 downto 0)`, and `unsigned` works as well. Write a Verilog port `[23:1]` as `23 downto 1`.

### Upper and lower case of port names

**Source.** A SystemVerilog file calls a VHDL entity and spells a port in another way than the entity does: `.res_n(~reset)` for the port `Res_n`. For Quartus, and for VHDL, these are the same. **Vivado:** `[Synth 8-448] named port connection '...' does not exist for instance 'cpu' of module 'T65'`

**Replacement.** Use the same letters on both sides. The spelling of the VHDL file counts. The Game Boy core shows that capital letters are fine: `gb.v` calls the VHDL entity `GBse` with `.RESET_n`, `.CLK_n`, `.DI` and `.DO`, exactly as the entity declares them. The suites `project-verilog` and `project-vhdl` do not notice a different spelling, so compare the letters yourself, or let "Open Elaborated Design" do it.

The C64 core chose lower case for all ports of its CPU `T65`. That led to one more change: `DO` became `dout` and `DI` became `din`, because `do` in lower case is a reserved word in SystemVerilog. **Example.** The comment above the entity in `C64MEGA65: CORE/C64_MiSTerMEGA65/rtl/t65/T65.vhd`, and `gbc4mega65: CORE/GameBoy/T80/GBse.vhd`.

### Port names that the other language does not allow

**Source.** A Verilog module that you want to instantiate in `main.vhd` has a port with a name that VHDL forbids. In the Amiga, signals that are active when they are 0 begin with an underscore: `_hsync`, `_cpu_as`. In the Game Boy the LCD has a port `on`, which is a reserved word in VHDL. **Vivado** does not get that far: you cannot write the port map in VHDL.

**Replacement.** A small Verilog module around the original that only gives the ports other names:

```
lcd lcd_inst
(
   ...
   .on             ( lcd_on         ),
```

Use the same module to connect the inputs that your core never needs to a constant. Vivado then removes the logic behind them, and `main.vhd` stays short. Put no logic into it, so that nobody has to test it. And do not rename the ports in the original file: the old names appear hundreds of times in it, and in every future version of the MiSTer core. **Example.** `gbc4mega65: CORE/vhdl/lcd_wrapper.v`, `AExp: CORE/Minimig_MiSTerMEGA65/rtl/minimig_m65.v`.

### Parameters by position

**Source.** Verilog passes the generics of a VHDL entity without their names: `dpram #(12,16) io_buf0 (...)`. The order in the VHDL file decides which is which. **Vivado** accepts every order. If you rewrite the entity and swap `addr_width` and `data_width`, you get a RAM with 65,536 words of 12 bits in the place of 4,096 words of 16 bits.

**Replacement.** Keep the order of the original, or change all callers to names: `#(.addr_width(12), .data_width(16))`. **Example.** `AExp: CORE/Minimig_MiSTerMEGA65/rtl/ide.v` with `dpram` from `bram.vhd` next to it.

### Arrays on a port arrive in the opposite order

**Source.** A SystemVerilog module with one entry for each drive in a port: `output reg [31:0] sd_lba[NDR]`. Such an array counts up, from 0 to `NDR-1`. **Vivado** connects it to a VHDL array and matches the elements from the left. If the VHDL array is declared with `downto`, its leftmost element is the last one. With two drives, each of them gets the requests of the other. There is no message, and with one drive everything works.

**Replacement.** Connect the module to a signal that counts up, and copy it element by element:

```
  signal   iec_sd_lba_sv       : vd_vec_array(0 to G_VDNUM - 1)(31 downto 0);
  ...
    iec_sd_lba(i)          <= iec_sd_lba_sv(i);
```

This is only about arrays. A vector like `output [N:0] sd_rd` connects to a VHDL vector bit by bit, as you expect. **Example.** The generate block `iec_sd_order_gen` in `C64MEGA65: CORE/vhdl/main.vhd`. [Drives and loading](drives.md) explains the signals.

## Clock crossings and constraints

[Clocks and resets](clocks-and-resets.md) explains what a clock domain crossing is, which block of the template you use for it, and which constraint belongs to it. This section is about what comes with the MiSTer sources, and about constraints that do not do what they say.

### Two clock inputs and no synchronizer

**Source.** A module of the MiSTer core has two clock inputs, `clk` and `clk_sys`, and uses signals of one side directly on the other side. **Vivado** reports large timing violations between the two clocks, if you connect two different clocks. On MiSTer both inputs often get the same clock, so nobody noticed that a synchronizer is missing.

**Replacement.** For each module with two clock inputs, look up which clocks you connect. If they differ, find every signal that goes from one side to the other, and put a synchronizer in between. In a core with disk drives this is the normal case: one side belongs to QNICE, which delivers the data from the SD card.

The C64 core uses `xpm_cdc_array_single` for five bits that tell the drive how large its ROM is. Each bit crosses by itself there, which is fine, because these bits only change while the firmware loads a ROM. A number that changes while the machine runs needs `cdc_stable`. **Example.** `C64MEGA65: CORE/C64_MiSTerMEGA65/rtl/iec_drive/c1541_multi.sv`.

### MiSTer's own synchronizer needs a constraint

**Source.** The disk drives of the C64 bring a small module for crossings, `iecdrv_sync`. It takes the input into a register `s1`, from there into `s2`, and it takes the word over when two samples in a row are equal: `if(s1 == s2) out <= s2;`. **Vivado** does not know that this is a synchronizer. It tries to meet the timing between the two clocks at the input of `s1`, and reports a violation.

**Replacement.** Keep the module. It treats the word as a whole, like `cdc_stable` of the template does, and it is better for a number than `xpm_cdc_array_single`, which takes over each bit by itself. Add two things. In the source, `(* ASYNC_REG = "TRUE" *)` in front of the declaration of `s1` and `s2`, which makes Vivado place the two registers close together. In `CORE/CORE.xdc`, one line for each instance that takes the path to `s1` out of the normal check:

```
set_false_path -to   [get_pins CORE/i_main/iec_drive_inst/c1541/drives[*].c1541_drv/c1541_track/track_sync/s1_reg[*]/D]
```

A false path sets no limit at all. The module needs all bits of a word within one period of the receiving clock, so `set_max_delay -datapath_only` with this period is the stricter choice for a wide word. `M2M/common.xdc` has such a line for `cdc_stable`, with 8 ns for all clocks. This is a little less than the 10 ns of the fastest clocks that receive words this way. **Example.** `iecdrv_sync` in `C64MEGA65: CORE/C64_MiSTerMEGA65/rtl/iec_drive/iecdrv_misc.sv`, and `C64MEGA65: CORE/CORE.xdc`.

### Constraints that match nothing

A constraint finds its objects by their names in the finished design. If the name is wrong, the constraint applies to nothing. Vivado prints a message (`No pins matched`) into the log of the implementation and goes on, and the build can still meet timing on paper. These are the usual reasons:

- **An instance or a register got another name.** `CORE/clk_gen/i_clk_fast/CLKOUT0` in the template's `CORE/CORE.xdc` is a chain of instance names. `CORE/hr_core_speed_reg/Q` in the same file is the register `hr_core_speed` of `mega65.vhd`, with the ending `_reg` that Vivado gives to registers. When you rename one of them, change the constraint in the same step.
- **The hierarchy is gone.** By default Vivado may dissolve the borders between modules, and then the names change. The four projects of the template keep the hierarchy (`FlattenHierarchy` in the `.xpr`). Leave this setting alone.
- **The pin has another name.** A flip-flop starts a path at its pin `C`. A LUT RAM starts it at `CLK`. The false paths of the scaler in `M2M/common.xdc` start at pins that end with `/C`, so they do not cover its two buffers, which are LUT RAMs. Two lines of their own cover these.
- **The pattern has to match the whole name.** With `-regexp`, a pattern without `.*` at the beginning finds only names that begin with it. All such patterns in `M2M/common.xdc` therefore begin with `.*/`.
- **`-quiet` hides the warning.** The five false paths of the scaler in `M2M/common.xdc` have this option. Do not use it in your own `CORE.xdc`.

`python3 run_tests.py build-tcl` finds the first of these mistakes without Vivado. It walks through the VHDL files from the board top down and looks for every instance, register and pin that a constraint names with `get_cells` or `get_pins`. It also understands a short form like `-hier`, a condition about `NAME` in a `-filter`, and the search behind `-of_objects`. A search that it cannot check, for example `get_cells -hier -filter {REF_NAME == IDDR}`, is a failure until you have looked at it in Vivado and written it into the list `REVIEWED_SEARCHES` in `CORE/tests/build_scripts/test_build_tcl.py`. The suite does not look into Verilog modules, so a name below such a module counts as found, and it does not know which registers Vivado merges or removes.

To see whether a line finds something, open the finished design in Vivado and type the inner part into the Tcl console, for example `llength [get_pins CORE/clk_gen/i_clk_fast/CLKOUT0]`. The answer has to be larger than 0. For the constraints that matter most, the script `CORE/signoff_gates.tcl` does this after each build with `CORE/build_all.sh` (these checks are called sign-off gates). Add your own ones there. A build in the window of Vivado does not run them: [Timing closure](timing-closure.md#after-a-build-in-the-ide) shows how you start them there.

A message that is harmless: `[Project 1-236]` says that some constraints are ignored in the synthesis and used in the implementation. They name parts that do not exist earlier.

### Which constraint wins

**A false path beats a maximum delay**, even if the maximum delay names the path more exactly. `set_false_path` between two whole clocks therefore switches off every `set_max_delay` that a synchronizer between these clocks needs. The Amiga core uses this between QNICE and the machine:

```
set_max_delay -datapath_only 20.000 \
   -from [get_clocks qnice_clk] -to [get_clocks main_clk]
```

`-datapath_only` tells Vivado to forget the two clock edges and to look only at the time that the signal needs. It also switches off the check of the hold time, which makes no sense between two unrelated clocks and makes Vivado add long detours to the wires.

The C64 core does use a false path between the two clocks. For the one word that needs all its bits at nearly the same time, it adds `set_bus_skew`, which a false path does not switch off. A violation of it does not show up in the normal timing summary, only in `report_bus_skew`. The sign-off gates look there too. **Example.** The comments in `AExp: CORE/CORE.xdc` and `C64MEGA65: CORE/CORE.xdc`.

## Files with initial contents

ROMs and tables read a text file while Vivado builds the design. If Verilog does not find its file, or if a file has the wrong format, you get a ROM with wrong contents, and the rest of the design looks perfect. If VHDL does not find its file, the synthesis stops with `[Synth 8-3302] unable to open file '...' in 'r' mode`.

### Where a relative path starts

In Quartus, the path of a `.mif` file starts in the folder of the project. In Vivado a path can start in two other places, and the cores have examples of both:

| Path in the source | The file that opens it | Where the path starts |
| --- | --- | --- |
| `../font/...`, the font of the menu (`FONT_FILE` in the template's `CORE/vhdl/globals.vhd`) | a RAM in `M2M/vhdl/` | the folder of this VHDL file, `M2M/vhdl/` |
| `../../BootROMs/cgb_boot.rom` (Game Boy) | `M2M/vhdl/tdp_ram.vhd` | the folder of this VHDL file, `M2M/vhdl/` |
| `./roms/chargen.mif.hex` (C64) | `dprom.vhd` in the folder `rtl` | the folder of this VHDL file |
| `../../../CORE/m2m-rom/m2m-rom.rom`, the firmware (`QNICE_FIRMWARE_M2M` in the template's `CORE/vhdl/globals.vhd`) | `M2M/QNICE/vhdl/block_rom.vhd` | it fits both places: the folder of this VHDL file and the folder of the synthesis run, `CORE/CORE-R6.runs/synth_1/`, are both three levels below the root of the repository |
| `../../C64_MiSTerMEGA65/rtl/iec_drive/c1541_rom.mif.hex` (C64) | `M2M/vhdl/tdp_ram.vhd` | the folder of the synthesis run, `CORE/CORE-R6.runs/synth_1/` |
| `../../Minimig_MiSTerMEGA65/rtl/fx68k/microrom.mem` (Amiga) | `$readmemb` in `fx68k.sv` | the folder of the synthesis run |

Two rules follow:

- **If VHDL opens the file, both places work.** Prefer the folder of the VHDL file, because it does not depend on the way in which you build. It is the file with `file_open` in it that counts, and not the one in which you write the path. For `ROM_FILE` of `dualport_2clk_ram` this is `M2M/vhdl/tdp_ram.vhd`, so `../../` is the root of your repository.
- **If Verilog opens the file, start at the folder of the synthesis run.** From there `../../` is the folder `CORE`. The files of the MiSTer core have a bare name here, `$readmemb("microrom.mem", uRam)`, so each of these lines has to be changed.

`python3 run_tests.py project-vhdl` checks the paths before the build: it opens every file that the VHDL of the design reads, tries both places, and fails if there is no file. It does not see a file that Verilog opens, and it does not see a `dualport_2clk_ram` inside of a Verilog module, like those in the disk drives of the C64. For these let the shell follow the path from the folder where it starts. Call it in the root of the repository, for example `ls M2M/vhdl/../../BootROMs/cgb_boot.rom` for a path that starts at `M2M/vhdl/`. The folder of the synthesis run does not exist before the first build, but `../../` leads from it to `CORE`, so in the Amiga core the check for the last row of the table is `ls CORE/Minimig_MiSTerMEGA65/rtl/fx68k/microrom.mem`. A simulator starts somewhere else, usually in the folder in which you call it. If a test bench needs the same file, give it the path in a generic or a parameter.

### Did Vivado read the file?

For `$readmemh` and `$readmemb`, Vivado prints one line for each file that it has read:

```
INFO: [Synth 8-3876] $readmem data file '../../Minimig_MiSTerMEGA65/rtl/fx68k/microrom.mem' is read successfully
```

If it does not find the file, it prints `[Synth 8-4445] could not open $readmem data file` and goes on, and the memory is full of zeros. In the Amiga core these files are the microcode of the CPU. Without them everything gets built, and the CPU does nothing. So count these lines after each change of a path.

For a file that VHDL opens there is no such line. A missing file stops the synthesis, but `dualport_2clk_ram` opens its file only if `ROM_PRELOAD` is `true`. The default is `false`, and then the RAM starts with zeros, whatever `ROM_FILE` says. So check the path as shown above, and look at the machine: a character set, a boot message or the first screen of the ROM proves the contents.

### The format of the file

The files are text with one word per line. For `dualport_2clk_ram` these are hexadecimal digits if `ROM_FILE_HEX` is `true`, and the digits 0 and 1 if it is `false`, which is the default. `$readmemh` takes hexadecimal words, `$readmemb` binary ones.

A binary file with 8-bit words becomes a hexadecimal one with `xxd -p -c1 rom.bin > rom.hex`.

A `.mif` file, the format of Intel, has a header (`DEPTH`, `WIDTH`, `ADDRESS_RADIX`, `DATA_RADIX`) and then lines between `BEGIN` and `END;`. A line is an address and one or more words, `0060 : 03 3E 08;`, or a range with one value for all of it, `[0080..00FF] : 00;`. Quartus brings the converter `mif2hex`, and the C64 core used it once and committed the results as `<name>.mif.hex` (`convert_mif_to_hex.sh` in `C64MEGA65: CORE/C64_MiSTerMEGA65/rtl/roms/`). Without Quartus, write a short script. To test it, convert the `.mif` files of the C64 core and compare with the committed results. The script of the C64 core only works for words of 8 bits.

Contents that belong to somebody else, like the Kickstart, the system ROM of the Amiga, do not go into the repository. The firmware loads them from the SD card: [Drives and loading](drives.md).

## The project file

Vivado knows a design by its project file, one for each board: `CORE/CORE-R3.xpr` to `CORE/CORE-R6.xpr`. A source file that is not listed there does not exist for Vivado.

### What an entry looks like

```
      <File Path="$PPRDIR/../M2M/vhdl/controllers/MiSTer/scandoubler.v">
        <FileInfo SFType="SVerilog">
          <Attr Name="UsedIn" Val="synthesis"/>
          <Attr Name="UsedIn" Val="implementation"/>
          <Attr Name="UsedIn" Val="simulation"/>
        </FileInfo>
      </File>
```

`$PPRDIR` is the folder of the project file, `CORE`. The entries of the sources stand inside of `<FileSet Name="sources_1" ...>`, those of the constraints in `constrs_1`. `SFType` is the language:

| File | `SFType` |
| --- | --- |
| VHDL | `VHDL2008`, or no `SFType` for a file that has to be [VHDL-93](#vhdl-93-or-vhdl-2008) |
| `.v` | none. With [SystemVerilog inside](#systemverilog-in-a-v-file): `SVerilog` |
| `.sv` | none |

[Porting](porting.md) has a script that adds your files to all four projects and removes the demo core. When Vivado saves a project, it sorts the entries again and writes the folder on your computer into the attribute `Path` of the element `Project` at the top. These differences mean nothing.

### The type that crashes Vivado

`SVerilog` and `VHDL2008` are the only words that may stand in `SFType`. `Verilog`, `VHDL` and `SystemVerilog` look right as well, but with one of them Vivado 2022.2 crashes while it opens the project, without an error message. It looks like a broken installation. If Vivado dies when it opens a project that you have edited, compare the file with the last version in git, and look at `SFType` first.

### Four boards

Every change of the list goes into all four files. A board that you do not build today fails weeks later, when you make a release. `python3 run_tests.py vivado-projects` compares the four lists. It also finds unknown types, files that do not exist, and VHDL entities that no listed file contains. The few files that belong to some boards only are listed in `CORE/tests/projects/boards.txt`. **Example.** Commits [`9201048`](https://github.com/sy2002/AExp/commit/92010487fd0dd9051394c1c8291ae6e6138a9d68) (the crash) and [`0ca916d`](https://github.com/sy2002/AExp/commit/0ca916da9c12c87ab6bc592d3e40c3bbe0140926) (the forgotten boards) of `AExp`.

## What needs no change

Every line that you change in the MiSTer sources is work at the next merge. These things look suspicious and are fine:

- **`casex` and `casez`** are plain Verilog.
- **`initial` blocks.** Vivado uses them as the values after power-on, for registers and for memories.
- **`$readmemh` and `$readmemb`** work. Only the path has to be changed.
- **`<= #1`**, a delay for the simulator. The synthesis ignores it.
- **`endcase;`**, a semicolon too many. Vivado prints the warning `Synth 8-9400`.
- **Logic on the falling edge** of the clock, like `chipbus_fsm` in `AExp: CORE/Minimig_MiSTerMEGA65/rtl/cpu_wrapper.v`. Vivado knows both edges and checks the half period between them. A change to the rising edge would move the logic by half a clock.
- **A register whose bits are written by several `always` blocks.** Verilog allows it for plain `always` blocks, and Vivado builds it as long as no bit has two writers. In the C64 core, each of the five bits of `icr` in `C64MEGA65: CORE/C64_MiSTerMEGA65/rtl/mos6526.v` is written by another block. The Amiga core has split such registers, for example `motor_on` in `paula_floppy.v`. You do not have to copy that.
- **Attributes and comments for Quartus**, like `// altera message_off 10306`, as long as no contents of a ROM depend on them.

These messages are harmless too. Look at each of them once, then hide them as shown at the [beginning of this chapter](#the-rule-that-saves-the-most-time) if there are many. For `Synth 8-6014` and `Synth 8-7129` the template already hides those that come from its own files:

| Message | What it says |
| --- | --- |
| `Synth 8-4747` | `shared variables must be of a protected type`. This is how a RAM with two writing ports is written in VHDL, for example `dpram_dif` in the Amiga's `bram.vhd`. The block RAM is right |
| `Synth 8-6014` | a register that nobody reads was removed |
| `Synth 8-3936` | a register is wider than needed and was made smaller |
| `Synth 8-7129` | a port is not connected. Harmless inside of Xilinx's own FIFO, a queue that leads from one clock to another. In your own code it can be a forgotten connection, so read the names |
| `Synth 8-7137` | a register has a set and a reset, and the simulation may show another priority than the hardware |
| `Synth 8-7052` | a block RAM could use an additional output register. Do not add it: a read would take one clock more |
| `Synth 8-10180` | a local variable is neither `static` nor `automatic`. Vivado takes `static`, which is what the MiSTer sources mean |
| `Synth 8-9661` | a parameter of a module has no default value |

## Checks without Vivado

A look into Vivado takes minutes, and an error in the last file shows up after all the others. Most errors of this catalog can be found in seconds before that.

**VHDL.** Four suites of the template check your VHDL and the way it is connected:

```
python3 run_tests.py core-vhdl project-vhdl vivado-projects board-tops
```

`core-vhdl` analyzes all VHDL files in `CORE/vhdl` and elaborates `MEGA65_Core`, so it finds wrong names, widths and types, and an assertion that stops the build. Add your files to `CORE/vhdl/tests/static/files.txt`. If your MiSTer core has VHDL files, add those that `main.vhd` uses as well, and declare Verilog modules as components. The suite reads all files as VHDL-2008. If a file is only right as [VHDL-93](#vhdl-93-or-vhdl-2008), leave it out of the list and declare a component for its entity, too.

`project-vhdl` reads all VHDL files of the four Vivado projects, those of the MiSTer core included, and elaborates the complete design of each board. Where VHDL uses a Verilog module, it compares the ports: their names, directions and widths. Some files of MiSTer cores are right for Vivado and not for a simulator, for example old ones that are read as VHDL-93. Write such a file into `CORE/tests/projects/unchecked.txt`, with the tool and the reason, and the suite goes on without its content. [Testing](testing.md#every-file-of-the-vivado-projects) explains the suites.

**Verilog.** The suite `project-verilog` lets Icarus Verilog read all Verilog files of the four projects:

```
python3 run_tests.py project-verilog
```

It finds wrong syntax, a name that does not exist, a module that is missing in the projects, a wrong name of a port or generic where Verilog uses a VHDL entity, and [a name used in an instance before its declaration](#a-name-used-in-an-instance-before-its-declaration). A file that Icarus cannot read although Vivado can goes into `unchecked.txt` as well. Icarus gives each parameter its default value, so it can also stop at a mistake in a part of a file that your core has switched off. In the C64 core this happens with `c1541_multi.sv`, and `unchecked.txt` is the place for such a file, too.

The suite does not see everything in this catalog. It reads each file as SystemVerilog, so it accepts what is only wrong in a `.v` file. For this, and for the original files of the MiSTer core, call Icarus yourself. Once for all files together, and once more with `-g2005` for each `.v` file that has no type in the project. In the first call, the files that contain a `package` come first:

```
iverilog -g2012 -i -Wimplicit -t null <all .v and .sv files of your core>
iverilog -g2005 -i -t null <one .v file>
```

`-t null` means that nothing gets built, `-i` accepts modules that are missing, for example the VHDL ones. This is how the errors of this catalog look there:

| Entry | Icarus Verilog says |
| --- | --- |
| [Variables in an unnamed block](#variables-in-an-unnamed-block) | `Variable declaration in unnamed block requires SystemVerilog.` (with `-g2005`) |
| [A net that is written like a register](#a-net-that-is-written-like-a-register) | `'q' is not a valid l-value for a procedural assignment.` |
| [A `reg` at the output of an instance](#a-reg-at-the-output-of-an-instance) | `Variable 'oam' cannot be driven by a continuous assignment/module.` (with `-g2005`) |
| [A wire declared inside a generate branch](#a-wire-declared-inside-a-generate-branch) | `Unable to bind wire/reg/memory` |
| [A local variable with a start value](#a-local-variable-with-a-start-value) | `Variable declaration assignments are only allowed at the module level.` (with `-g2005`) |
| [SystemVerilog in a `.v` file](#systemverilog-in-a-v-file) | `Use of SystemVerilog [size] dimension.` (a warning, with `-g2005`) |
| [A name used in an instance before its declaration](#a-name-used-in-an-instance-before-its-declaration) | `implicit definition of wire 'fd_any'.` (a warning, with `-Wimplicit`) |

Icarus also complains about things that Vivado accepts: a name that is used in an expression before its declaration (`Check for declaration after use`), and some structures of SystemVerilog, for example in the CPU `fx68k` of the Amiga core. Run it on the original MiSTer file first. What it says there is not your mistake. And one error can cause ten more behind it, so read only the first one of each file.

**What only Vivado knows:** whether an array becomes a RAM, whether it keeps the register that a constraint names, whether `$readmemh` finds its file, in which order the elements of an array cross the border of the two languages, how much space the design needs, and whether it is fast enough.

## Things that break easily

- **Never skip a `does not have driver` that you do not know.** The design gets built, and the part behind this wire is dead.
- **A new RAM has to read in the same number of clocks as the old one.** The core was written for it, and no message tells you if it differs.
- **The path of a file that Verilog opens starts at the folder of the synthesis run,** and a missing file is no error there.
- **A name in a constraint is a promise.** Rename an instance and you have to change the constraint, because Vivado only warns. The suite `build-tcl` finds a line that you have forgotten.
- **Arrays between SystemVerilog and VHDL match from the left.** Test with two drives, because one drive does not show the mistake.
- **Do not tidy up MiSTer code.** Gated clocks, the falling edge and odd options of a RAM can be there on purpose.

## How to test a change

| You changed | Do this | What it does not tell |
| --- | --- | --- |
| a VHDL file in `CORE/vhdl` | `python3 run_tests.py core-vhdl`, a second | whether a component declaration fits its Verilog module: `project-vhdl` tells that |
| a VHDL file of the MiSTer core | `python3 run_tests.py project-vhdl`, a few seconds | how Vivado builds it |
| the list of files | `python3 run_tests.py vivado-projects project-vhdl project-verilog`, a few seconds | a constraint file that is missing in all four projects |
| a Verilog file | `python3 run_tests.py project-verilog project-vhdl`, and the two `iverilog` commands above | how Vivado builds it |
| a memory | a small bench that writes and reads the same address in the same clock, compared with the original's parameters ([Testing](testing.md) shows how to write one) | whether Vivado finds a RAM in it: look at the table of block RAMs in the synthesis log |
| a constraint, or the name of an instance or a register | `python3 run_tests.py build-tcl`, about 10 seconds, then the sign-off gates after a build, or the Tcl console | a name inside of a Verilog module, before the build |
| anything in the MiSTer sources | "Open Elaborated Design" in Vivado, then a synthesis, then the warnings of the table at the beginning | how it behaves on the machine |

## Where to read next

- [Porting](porting.md): the order of the work, from the first file to the first picture.
- [Debugging](debugging.md): the bitstream runs and the screen is black.
- [Clocks and resets](clocks-and-resets.md) and [Memory](memory.md): how the template's side works.
- [Testing](testing.md): the suites, and how to write a bench.
- [Timing closure](timing-closure.md): the design is right and still misses its timing.
