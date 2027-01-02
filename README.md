MiSTer2MEGA65
=============

MiSTer2MEGA65 is a template to simplify porting MiSTer cores to the MEGA65.

- **You start a new core:** let your coding agent read [doc/starting-a-core.md](doc/starting-a-core.md). It leads both of you from the untouched template to a core that runs on the MEGA65.
- **You have a core already:** [UPGRADING.md](UPGRADING.md) shows what this version has for it, and how to take over single changes.

![Title Image](doc/wiki/assets/MiSTer2MEGA65-Title.png)

Learn more by
[watching this YouTube video](https://youtu.be/9Ib7z64z9N4)
and get started by reading the
[MiSTer2MEGA65 Wiki](https://github.com/sy2002/MiSTer2MEGA65/wiki).

Starter prompts
---------------

The template is written for work with a coding agent, and [AGENTS.md](AGENTS.md) is the guide that the agent reads. So a short prompt is enough to start. Replace what stands in angle brackets.

**You start a new core.** Press "Use this template" at the top of this page: it creates your own repository from the template. Clone that repository to your computer, start your coding agent in its folder and enter:

```
I want to bring <machine> to the MEGA65 with this template. Read AGENTS.md and doc/starting-a-core.md and lead me through it.
```

**You continue the port in a later session.** The agent keeps the state of the port in the file `PORT.md`. Enter:

```
Read AGENTS.md and PORT.md and continue the port where it stops. Tell me first what is proven, what is open and what you need from me.
```

**You have a core already.** Start your coding agent in the repository of your core and enter:

```
Clone https://github.com/sy2002/MiSTer2MEGA65 next to this repository, read its UPGRADING.md and follow it for this core.
```

The agent finds out which fixes and features your core lacks and gives you one table. It changes nothing before you have picked.

**You change the template itself,** for example in a fork that you maintain. Enter:

```
We are working on the template itself, not on a core. Read AGENTS.md. Then: <what you want to change>.
```

TL;DR
-----

[Starting a new core](doc/starting-a-core.md) is the long version of these three steps.

1. Scroll up and press the "Use this template" button to start a new
   MiSTer2MEGA65 project. Then fork the MiSTer core you want to port
   and make it a Git submodule of your newly created project.

2. Wrap the MiSTer core inside `CORE/vhdl/main.vhd` while
   adjusting the clocks in `CORE/vhdl/clk.vhd`. Provide RAMs, ROMs and other
   devices in `CORE/vhdl/mega65.vhd` and wire everything correctly.

3. Configure your core's behavior, including how the start screen looks like,
   what ROMs should be loaded (and where to), the abilities of the
   <kbd>Help</kbd> menu and more in `CORE/vhdl/config.vhd` and in
   `CORE/vhdl/globals.vhd`.

**DONE** your core is ported to MEGA65! :-)

*Obviously, this is a shameless exaggeration of how easy it is to work with
MiSTer2MEGA65, but you get the gist of it.*

Getting started, detailed documentation and support
---------------------------------------------------

If you work with a coding agent, begin with the guided start, [doc/starting-a-core.md](doc/starting-a-core.md).

1. You might want to start your journey
  [here](https://github.com/sy2002/MiSTer2MEGA65/wiki/1.-What-is-MiSTer2MEGA65)
  and then follow the reading track that is pointed out in the
  respective chapters.

2. Run through this tutorial: https://files.mega65.org?ar=898d573b-d30d-4438-8893-09455bd16400

3. Choose the MiSTer core you want to port here: https://mister-devel.github.io/MkDocs_MiSTer/

4. Use [The Ultimate MiSTer2MEGA65 Porting Guide](https://github.com/sy2002/MiSTer2MEGA65/wiki/The-Ultimate-MiSTer2MEGA65-Porting-Guide) to do the actual work. The guide contains all steps "From Zero to Hero".

Status of the template
----------------------

**The MiSTer2MEGA (M2M) template is stable and ready for being used.**
The reference implementation of the M2M template is the
[Commodore 64 for MEGA65](https://github.com/MJoergen/C64MEGA65).
Additionally there is already a decent amount of cores that are based on the M2M template.
Head to the [Alternate MEGA65 cores](https://cores.mega65.org) website to learn more.

[The Ultimate MiSTer2MEGA65 Porting Guide](https://github.com/sy2002/MiSTer2MEGA65/wiki/The-Ultimate-MiSTer2MEGA65-Porting-Guide)
is very comprehensive - if you miss something or have questions, contact us on Discord.

The [Commodore 64 for MEGA65](https://github.com/MJoergen/C64MEGA65) is the reference implementation
of the M2M template and [The Ultimate MiSTer2MEGA65 Porting Guide](https://github.com/sy2002/MiSTer2MEGA65/wiki/The-Ultimate-MiSTer2MEGA65-Porting-Guide) uses it heavily to provide you with examples. Don't hesitate to take code snippets from the
[Commodore 64 for MEGA65](https://github.com/MJoergen/C64MEGA65) for your own projects.
And join the
[friendly MEGA65 community on Discord](https://discord.com/channels/719326990221574164/1177364456896999485).
