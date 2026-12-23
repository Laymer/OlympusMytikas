# Regression verification

From the repository root, run `./scripts/check.sh` and `./scripts/qa.sh BASE HEAD` after committing. Use the latest organization main SHA for BASE and check out the candidate as HEAD. Record both SHAs, suite counts, detected faults and client gaps. See [tool installation](../../CONTRIBUTING.md#check-a-change).

- Run `./scripts/replay.sh BASE HEAD` to isolate replay. It checks out tracked files with temporary indexes because exported archives omit tests. It runs the original tests and fixtures on both revisions, then the candidate tests on the candidate. For older releases try `./scripts/replay.sh v2.3.12 v2.4.0` and `./scripts/replay.sh v2.4.0 HEAD`. The latter loads the tested runtime into the historical readiness fixture before its client stubs.
- Register each runnable Lua file under tests in `scripts/lua-suites.txt` without its extension. Only `raid-readiness-data.lua` is data. Each suite must reach its end and exercise at least as many distinct assertion lines as the baseline. This is a coverage floor. Review replacement assertions for equivalent behavior. Each Python test module must run at least one unittest. Preserve suite names and test IDs when moving checks, using the original entry points to exercise equivalent coverage.
- Run `python3 tools/raid-readiness/faults.py .` to isolate fault injection. Register one unique source replacement and the expected assertion message for each changed behavior. The 148 cases (45 readiness, 16 maintenance, 65 Raid Guide and 22 pin probes) run in separate disposable trees after their unmodified suites pass. A missed edit, parser failure, unrelated error or surviving fault fails the job.
- Run `./scripts/qa.sh BASE HEAD compatibility` for startup, bindings, saved roots, TOC order, raw locale tables, transport and recovery tests. Keep unknown gear unknown and recheck permissions at mutation and dispatch. Complete the [client checklist](client.md) separately.

## Main branch enforcement

Keep the push event and filename of `shared-window.yml` for the website synchronizer. Require the GitHub Actions check **Mytikas PR QA** only after it has passed on a PR. Its six dependencies must all succeed, even for documentation changes. The active main ruleset requires an up-to-date PR and resolved threads with zero approvals, no bypass actors, no deletion and no force pushes. Verify missing, failed and behind states using a temporary PR and close it without merging.

## Guide changes

`tests/raid-guide.lua` runs in both behavior and compatibility jobs. It loads the real TOC in the simulated clients. The fault harness copies Mytikas and tests, plus the shared map fixture for pin tests. The guide suite reads shipped data and textures there. Compiler checks, RLE decoding, glyph and rectangle measurements and contact sheet coverage run separately in `tests/test_raid_guide.py`. See [Raid Guide](raid-guide.md) for visual review.

## Repeated map simulations

Run `docker compose -f compose.maps.yml run --rm maps` from the checkout. The local Compose executable may also be named `docker-compose`. The network-disabled container copies read-only source into temporary storage. Eight workers run 1,000 distinct seeds. Each seed runs the Raid Guide, guild pin and KoS pin suites in fresh Lua processes. A passing run exits successfully with one PASS line for each seed. To reproduce a single guide scenario, run `MYTIKAS_MAP_SEED=42 lua5.1 scripts/run-suite.lua tests/raid-guide.lua` with that seed.

Every scenario visits all three raid maps on 16001. The seed varies window dimensions, language, raid order, selected bosses and texture failures. Pin tests use the bundled libraries with synthetic positions. The UI fixture cannot confirm in-game texture decoding, actual frame composition or real guild message delivery.
