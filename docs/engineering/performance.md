# Lua 5.1 CPU samples

Run lua5.1 scripts/bench.lua. Each size has 30 alternating pairs. Each call processes N records. Rank arm 2 adds a nil check at insertion and skips the count pass in memory. All other pairs repeat identical code as noise controls. Median differences are smaller than the interquartile spread. This descriptive comparison cannot establish significance. Keep the existing count pass. No client FPS inference is possible.

Roster measures Census.Compute, layout measures Grid.Rows before drawing, gear measures warm shield classification, sync measures EventRoles.Wire batching. These exclude frame drawing, cache I/O and transport. No bytes sent. Retained bytes are mean post-GC deltas and may include reclaimed memory. Sizes are synthetic because the original workload specification was unavailable.

Task | N | Calls/batch | Arm | Median ms | p95 ms | IQR ms | Retained B
---|---|---|---|---|---|---|---
rank | 40 | 50 | 1 | 1.944 | 2.631 | 0.153 | -12
rank | 40 | 50 | 2 | 1.912 | 2.445 | 0.254 | -193
gear | 40 | 50 | 1 | 0.782 | 1.022 | 0.066 | 0
gear | 40 | 50 | 2 | 0.763 | 0.823 | 0.035 | 0
roster | 40 | 50 | 1 | 0.817 | 1.323 | 0.139 | 0
roster | 40 | 50 | 2 | 0.902 | 1.346 | 0.226 | 11
sync | 40 | 50 | 1 | 1.299 | 1.700 | 0.300 | 0
sync | 40 | 50 | 2 | 1.375 | 1.755 | 0.307 | 0
layout | 40 | 50 | 1 | 0.066 | 0.124 | 0.027 | 0
layout | 40 | 50 | 2 | 0.068 | 0.162 | 0.030 | 0
rank | 500 | 4 | 1 | 2.384 | 3.053 | 0.483 | 0
rank | 500 | 4 | 2 | 2.245 | 2.884 | 0.501 | 0
gear | 500 | 4 | 1 | 0.783 | 1.097 | 0.087 | 0
gear | 500 | 4 | 2 | 0.775 | 1.207 | 0.131 | 0
roster | 500 | 4 | 1 | 0.788 | 0.916 | 0.055 | 0
roster | 500 | 4 | 2 | 0.781 | 0.836 | 0.055 | 0
sync | 500 | 4 | 1 | 1.353 | 1.709 | 0.164 | 0
sync | 500 | 4 | 2 | 1.367 | 1.743 | 0.183 | 0
layout | 500 | 4 | 1 | 0.068 | 0.098 | 0.014 | 0
layout | 500 | 4 | 2 | 0.078 | 0.107 | 0.021 | 0
rank | 1000 | 2 | 1 | 2.229 | 2.746 | 0.220 | 0
rank | 1000 | 2 | 2 | 2.199 | 2.567 | 0.271 | 0
gear | 1000 | 2 | 1 | 0.903 | 1.298 | 0.192 | 0
gear | 1000 | 2 | 2 | 0.906 | 1.470 | 0.150 | 0
roster | 1000 | 2 | 1 | 0.982 | 1.501 | 0.285 | 0
roster | 1000 | 2 | 2 | 0.959 | 1.587 | 0.275 | 0
sync | 1000 | 2 | 1 | 1.668 | 2.188 | 0.282 | 0
sync | 1000 | 2 | 2 | 1.751 | 2.201 | 0.353 | 0
layout | 1000 | 2 | 1 | 0.081 | 0.167 | 0.045 | 0
layout | 1000 | 2 | 2 | 0.070 | 0.176 | 0.031 | 0

## Raid Readiness 2.4.0

Lua 5.1.5, 15 rounds per size on 22 December 2026. Each synthetic member wears a complete reference kit with the generated slot locations, suffix statistics and enchants. The benchmark asserts that every kit resolves. The old prototype assigned most items to the head and omitted slots. Its times describe a different workload.

| Members | Old cold / warm ms | Cold ms | Allocated KiB | Warm ms | One update ms | Warm hits | Largest batch ms |
|---|---|---|---|---|---|---|---|
| 50 | 3.12 / 0.03 | 3.54 | 1,257 | 0.22 | 0.089 | 100% | 0.79 |
| 100 | 6.25 / 0.08 | 7.14 | 2,517 | 0.46 | 0.093 | 100% | 0.91 |
| 500 | 32.97 / 0.50 | 41.16 | 12,589 | 3.73 | 0.108 | 100% | 1.27 |
| 1,000 | 68.11 / 1.19 | 80.34 | 25,183 | 9.86 | 0.114 | 100% | 1.76 |

Cold resets the guild score cache, with item facts available. Allocation is the Lua heap increase with collection paused during the cold run, including temporary tables. Warm is the median time per lookup of the whole roster plus sort, averaged over ten passes per round. Each hit now compares actual item and variant values to catch in-place edits. One update averages 50 individual enchant invalidations and recomputations. Largest batch is the median of each round’s slowest timer callback, with at most ten members per batch. These CPU times exclude timer delays, rendering, real client APIs and network waits. They cannot establish game frame rates.
