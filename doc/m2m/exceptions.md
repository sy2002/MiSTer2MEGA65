How to update NAME-OF-YOUR-PROJECT
==================================

The following changes have been made to the MiSTer core and to QNICE.
As soon as you update one of these modules, make sure you are applying the
changes described here.

This document is just an example document of a vanilla MiSTer2MEGA65 copy.
Make sure you edit it properly so that it fits your project.

Also make sure that you write this a bit like a "how-to" document.

MiSTer core THE-CORE-YOU-ARE-PORTING
------------------------------------

Here is an example of what typical changes that you would document here look
like. Don't forget to remove this filler text.

### Replaced MiSTer specific RAMs

Replace all "dpram" with "dualport_2clk_ram". When updating to a new MiSTer
core version, this replacement can be done via search/replace because both
RAMs are pin compatible. Replace all `dpram` occurrences in the following
files in the folder `rtl` with `dualport_2clk_ram`:

* `gb.v`
* `sprites.v`

MiSTer2MEGA65
-------------

Changes to files in the folder `M2M` are not described here. They have a list of
their own: `M2M/TEMPLATE.md` has one row for each change, next to the version of
the template that this core started from.

QNICE
-----

QNICE is the git submodule `M2M/QNICE`, a repository of its own. If your core
uses a fork of it, describe here what you changed in the fork and why.

The template has its own versions of some QNICE files: three files of the
Monitor in `M2M/rom/monitor/` and two VHDL files in `M2M/vhdl/QNICE/`. They
belong to the template, so they are not described here. If your core changes one
of them, the change gets a row in `M2M/TEMPLATE.md`, like every other change of
a file in `M2M`.
