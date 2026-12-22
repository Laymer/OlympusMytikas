# Raid readiness calibration

These scripts produce `Mytikas/Guild/Core/RaidProfiles.lua` and `tests/raid-readiness-data.lua`. They are not part of the addon package, and the addon never runs a simulation. The method and its limits are in [docs/engineering/raid-readiness.md](../../docs/engineering/raid-readiness.md).

You need Python 3.10 or later (standard library only) and [wowsims/forever](https://github.com/wowsims/forever): its source at the commit named in `generate.py` and the `wowsimcli` program of the matching release. Check the program against the SHA-256 published with the release. In the commands, `REPO` is the source folder and `CLI` the program.

## Rebuild the data

```sh
cd tools/raid-readiness
python3 -I generate.py REPO CLI
```

The same inputs give the same bytes. It stops with a message when reference kits are too close together, a pre-raid kit holds raid items, or the survivability limit cuts a published kit. `--report` prints the figures and writes nothing.

## Recalibrate after a balance change

1. Update the simulator, then `COMMIT` and `DATE` in `generate.py`, and raise `REVISION`.
2. Check `profiles.json`: weights, hit caps and kits are taken from the simulator's `ui/specs` folder.
3. Measure again. The simulator uses every core, so run one command at a time.

   ```sh
   python3 -I sets.py REPO
   python3 -I measure.py REPO CLI hit
   python3 -I measure.py REPO CLI weights
   python3 -I measure.py REPO CLI effects
   ```

   Add profile names, such as `MAGE_FIRE`, to measure only those.
4. Rebuild the data, run `lua5.1 tests/raid-readiness.lua`, then validate.

## Validate

```sh
python3 -I validate.py REPO CLI HOLDOUT.json
```

`HOLDOUT.json` holds gear lists by authors other than wowsims. It is not in the repository, because the lists belong to their authors. The format is at the top of `validate.py`. The thresholds were set before the first run. On a full run, copy the `failed` list from `validation.json` into `profiles.json` by setting `"failed": true` on those profiles only. Generate again to include Low confidence in the addon. The offline Python suite verifies that the flags match. Keep the full validation file for release checks. Partial runs overwrite it.

The simulator check uses the displayed whole score after survival limits. Raw points, threat and survival are reported separately. Sensitivity holds the generated anchors fixed when varying each weight. The validator rejects stale calibration reports and excludes unavailable or illegal external lists. The private input never enters the addon. Do not adjust its weights to make it pass.

## Files

| File | Content |
|---|---|
| `profiles.json` | The 28 profiles: weights, caps, kits, simulator settings |
| `measured.json` | Results of `measure.py` |
| `sets.json` | Set bonuses that are plain stats |
| `calibration.json` | Figures behind each reference point |
| `validation.json` | Results of `validate.py` |
| `readiness.py` | The formula. `tests/raid-readiness.lua` checks that the Lua version agrees |

## Fault checks

From the repository root, run `python3 tools/raid-readiness/faults.py .` with Lua 5.1 on PATH. The runner checks unmodified suites first, then injects each fault in its own temporary copy and requires the registered behavior assertion. See the [parity runbook](../../docs/engineering/parity.md).
