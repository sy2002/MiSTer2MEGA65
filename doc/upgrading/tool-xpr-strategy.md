# Implementation strategy with physical optimization after routing

- Kind: tool
- Area: build
- Size: S

## What you get

The four Vivado projects implement the design with the strategy `Performance_ExplorePostRoutePhysOpt`. Vivado then works harder on the placement and the routing, and it optimizes the timing once more after the routing. The design gets more timing margin, and the build takes longer than with the Vivado defaults.

The last step also writes the checkpoint `mega65_r?_postroute_physopt.dcp`. The re-roll of a board that misses timing (`tool-timing-reroll.md`) cannot work without it.

## Who needs it

Every core whose projects still use "Vivado Implementation Defaults". A core that is almost full or that misses timing by a little needs it most.

## Does your core have it?

```
grep -c Performance_ExplorePostRoutePhysOpt CORE/CORE-R*.xpr
```

The answer is 1 for each project that has it, and 0 for each project that does not.

## Files

- `CORE/CORE-R3.xpr`, `CORE/CORE-R4.xpr`, `CORE/CORE-R5.xpr`, `CORE/CORE-R6.xpr`

## How to take it over

In Vivado: open the project, select the run `impl_1`, and choose the strategy `Performance_ExplorePostRoutePhysOpt` in its properties. Do this for all four projects.

Without Vivado: in the run `impl_1` of each `.xpr`, take over the attribute `Description`, the block from `<Strategy` to `</Strategy>` and the line `<ReportStrategy` from the project of the template. Leave the attribute `Dir` and the line `<GeneratedRun` as they are, Vivado writes them when it runs.

## Test

The command above. The effect on the timing shows only in a Vivado build.

## Origin

AExp (`80f8663`), gbc4mega65 and C64MEGA65 (`8595d66d`, `e5168cd5`) use this strategy in all projects.
