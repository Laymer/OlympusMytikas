Back up WTF and the addon with WoW closed. Exercise each supported client with clean and migrated settings. Restore both backups with WoW closed to roll back.

## Unrun on 11509, 16001 and 20506

- [ ] Verify login and reload with all five roots and no Lua errors.
- [ ] Open J, switch tabs, scroll and resize. Check map pins and rank marks after a namesake leaves.
- [ ] Compare member and editor actions on two clients. Replay old roles and reset to auto.
- [ ] Observe a cold shield cache, then a completed lookup. Test sharing withdrawal before queued delivery using synthetic data.
- [ ] Exercise reports and forgiveness out of order. Record timestamps and reload results.
- [ ] Seed an old synthetic KoS row missing both lists. Confirm a party kill earns one credit, including after reload. Demote a manager during sync and verify pending decisions stop.
- [ ] Enter Alterac Valley while the raid fills, open the guild window and inspect the Lua error log during the countdown. Check that stats and talents recover when the client allows access again.
- [ ] Smoke test Recruit, KoS alerts, bank access and sounds.

- [ ] Switch languages and inspect the member date and Mytikas version headers and tooltips. Toggle the minimap twice and reload.

Record build, locale, clean or upgraded settings and results in the PR. The automated startup checks cannot establish rendering, real server delivery or battleground restrictions. Use synthetic records only.

## Raid Guide

Unrun on all three interfaces. Record build, language, settings history and results.

1. With WoW closed, back up the addon and WTF, install the candidate and restart fully.
2. Check login, reload, previous settings and all fourteen tabs at minimum width.
3. Open Raid Guide and inspect the first RLE background for missing, inverted or corrupted artwork.
4. Inspect all three maps, portraits, model and initials fallbacks and unconfirmed locations. Switch between each map and a boss, then resize and reopen. In a separate test copy with WoW closed, temporarily remove only the three full-size overview files from Media/raids. Check that Media/raidmaps still supplies the correct routes under the markers after restart. Restore the complete copy with WoW closed.
5. Try boss navigation, manual phases, role emphasis and hover links at minimum and large sizes.
6. Check all eight languages, especially Korean, Russian and Ukrainian.
7. Use `/mytikas raid` inside each raid. Verify raid selection and Escape.
8. Open and navigate during combat and death. Check for protected-action errors and unwanted messages.
9. Try outdoor waypoints. Confirm directions stay readable when the client lacks waypoint support.
10. With the guild window open on Forever, run `/guildy shots raids`, review the pages, cancel with `/guildy shots stop` and check restoration. Verify the explanation on 11509 and 20506.

## Map pins

- [ ] With two test clients in one outdoor zone, check default privacy, opt in with `/mytikas track on`, move, stop sharing and verify expiry. Check zone and continent views, gamepad switching, access loss and the nearby minimap.
- [ ] With KoS enabled, add a synthetic sighting after startup. Check the pin before using `/kos pins`, improve the spot and remove it. Verify that a stale location is still available through `/kos where` after the pin expires.
