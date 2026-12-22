# Raid readiness

The Raid Readiness tab compares a member's stored gear with reference gear for The Barrow Deeps (level 60, 10 players) and shows a score from 0 to 100. It measures equipment only. It does not measure skill, talents beyond hit and defense, consumables or the chance of a kill, and nothing in Mytikas uses it to leave anyone out.

**Use the score as a starting point for a gear discussion.** Revision 2 places 25 of the 28 profiles at Low confidence after validation. No live-client test or comparison with raid outcomes has been performed. Healer weights are estimates. See [Validation](#validation).

## Formula

For one spec (28 profiles in `Guild/Core/RaidProfiles.lua`):

```
points = sum(weight × stat)
       + hit weight × min(hit, room) + small weight × max(0, hit − room)
       + expertise weight × min(expertise, 65)
       + weapon weights × weapon damage per second
       + measured value of item and enchant effects
gear   = points on the line through (0, 0), (A1, 25), (A2, 50), (A3, 75), (A4, 100), kept within 0 to 100
score  = the lower of gear and limit
```

`room` is the spec's hit cap less its hit talents. No weight is negative, so more of a stat never lowers the score.

| Reference point | Score | Where it comes from |
|---|---|---|
| A1, fresh 60 | 25 | Median of sampled kits: open-world, quest and auction gear, best of 2 finds per slot |
| A2, dungeon | 50 | Median of sampled kits: level 60 dungeon gear, best of 4 finds per slot |
| A3, pre-raid | 75 | Published pre-raid kits of the simulator; for specs without one, the generator's best kit, scaled by how far such kits are from published ones |
| A4, raid | 100 | The same for raid kits |

The number of finds is an assumption. Sampling stops when the standard error of the median is below 1%.

**Limit.** For tanks it is `75 × T / T0`, at most 100. T is health divided by the mean damage of one reference boss swing (5,200 before armor, level 63) through miss, dodge, parry, block, crit and crushing blow. T0 is the T of the weakest pre-raid tank kit. For everyone else the limit is 100 at the lowest health among the spec's reference kits and falls to 50 with no Stamina on gear. High damage therefore cannot hide missing health.

**Labels** are set on the unrounded score. The display uses `floor(score + 0.05)` to allow half a tenth for anchor precision.

| Score | Label |
|---|---|
| below 37.5 | Fresh 60 |
| from 37.5 | Dungeon geared |
| from 62.5 | Prepared |
| from 87.5 | Raid geared |

The cuts lie halfway between reference points. A label says which reference kit is closest. Prepared needs no raid loot.

## What is not known

- An unknown slot gives a range. The low end counts it as empty. The high end fills it from whichever reference kit helps most. The list sorts by the low end. If no compatible reference covers the missing slots, the tab shows the known minimum and **Incomplete**. All bars and tank figures count unknown slots as empty. Hit, health and survival gaps are suppressed while any slot is unknown.
- A label appears only when both ends have the same one. Otherwise the tab says Incomplete.
- There is no score when the known slots carry less than half of the pre-raid kit's value.
- Only the own character can show an empty slot, because a stored record does not say why a slot is missing.
- Items and enchants with unmeasured effects are listed as "not scored". Suggestions protect these slots, including an off hand lost to a two-hander. New gear starts unenchanted. Each step uses the actual result of the preceding steps. The model conservatively protects partially understood set bonuses and excludes random variants, faction-specific and profession-gated items from suggestions.
- Resistances are shown and never scored.

**Confidence** (high, medium, low) always comes with its reasons and never changes the score. It drops for unknown slots, gear data older than 7 or 30 days, assumed talents, several matching specs, unscored effects, and by the origin of the weights:

| Weights | Specs | At most |
|---|---|---|
| Published with the simulator | Warrior, Retribution, Hunter, Rogue, Shadow, Elemental, Enhancement, Druid except Restoration | High |
| Own simulator runs | Mage, Warlock, Protection Paladin | Medium |
| Estimate | All healers | Low |

A failed validation check overrides those ceilings and sets Low confidence. The value of hit comes from own simulator runs on both sides of the cap for every spec with a simulation.

## Units

The client returns ratings. At level 60, 1% needs 10 hit, 14 crit, 10 haste, 10 expertise, 12 dodge, 15 parry or 5 block rating. One defense rating is one defense skill, worth 0.04% each to miss, dodge, parry, block and against crits. One Stamina above 20 is 15 health.

## Worked examples

A Human Protection Warrior with a shield and 5/5 Anticipation, in the simulator's balanced pre-raid kit with enchants:

```
stats        908.6   Stamina 194 × 1.15, armor (6132 + 80) × 0.07, Strength 137 × 0.62, block value 96 × 0.74 and others
hit           85.3   80 of the 83 rating count in full (× 1.066), 3 at × 0.019
expertise     67.0   31 × 2.16
weapon        60.5   43.5 damage per second × 1.39
effects       14.5
points      1136.0   between the pre-raid kit (1086.8) and the raid kit (1402.2)
gear          78.9   75 + 25 × (1136.0 − 1086.8) / (1402.2 − 1086.8)
survives      3.95   6269 health / 1587 mean damage of one swing (6520 armor, 338 defense)
limit          100   75 × 3.95 / 2.78 is more than 100
score           78   Prepared
```

| The same Warrior | Gear | Swings survived | Limit | Score | Label |
|---|---|---|---|---|---|
| balanced kit | 78.9 | 3.95 | 100 | 78 | Prepared |
| without Anticipation | 78.9 | 3.83 | 100 | 78 | Prepared |
| without enchants | 69.3 | 3.40 | 91.9 | 69 | Prepared |
| offensive kit | 68.0 | 2.78 | 75.0 | 68 | Prepared |
| balanced kit without the shield | 49.2 | 2.55 | 68.9 | 49 | Dungeon geared |

Threat and survival have their own bars, in percent of the average pre-raid kit. The balanced kit reaches 93% threat and 117% survival, the offensive kit 107% and 83%.

A Fire Mage in the pre-raid kit scores 75. With one trinket slot unknown the tab shows 73-75 and still says Prepared, because both ends have that label.

## Validation

Revision 2 uses the pinned simulator, a fixed seed and 2,000 iterations per mixed kit. [validation.json](../../tools/raid-readiness/validation.json) contains the results. The validator checks the generated anchors and survival references before scoring. A tied prediction earns half credit. The table reports mean pairwise agreement across profiles. DPS is the target for damage specs and TPS for tanks.

| Check | Original requirement | Revision 2 |
|---|---|---|
| Independent pre-raid lists | 50 to 87.5 | 16 of 16, from 61.8 to 79.3 |
| Raid list versus the same author's pre-raid list | Higher score | 4 of 5. Bear falls from 76.6 to 68.7 under its survival limit |
| Displayed score, 552 legal mixed kits | Beat item level per profile | 21 of 23. Mean 95.7% versus 90.8% |
| Raw damage or threat points | Report separately | 23 of 23. Mean 96.8% |
| Protection Warrior threat | Beat item level | Threat 97.1%, displayed score 86.4%, item level 87.3% |
| Protection Warrior survival against damage spikes | Beat item level | Survival 91.7%, displayed score 95.1%, item level 88.4% |
| Protection Warrior mitigation against damage taken per second | Report separately | 93.5% versus 88.0% |
| Each weight varied by ±25% | At most 10% of labels move | 4 of 28 passed. Worst 26.3% for Discipline Priest |

**What failed.** Protection Warrior and Bear displayed scores fell behind item level for threat. Bear also failed the paired list check. With the shipped anchors fixed, only Bear, Marksmanship Hunter, Survival Hunter and Assassination Rogue passed the weight test. Each profile was tested on 50 fresh and dungeon samples, all reference kits and 24 further mixed kits. Among mixed kits alone the worst change was 58.3%. Varying the number of finds by one moved up to 11.8% of labels. We retained the original thresholds and marked every profile with a failure Low confidence.

**Coverage.** Three lists had unknown items and one exceeded a unique-equipped category limit. They were excluded before scoring. Pre-raid lists sharing more than half their items with a reference kit were excluded from the independent check. The remaining independent lists covered tanks and healers only. We added the best compatible enchants available to the model. Without them the scores ranged from 50.5 to 70.1. The paired comparison includes overlapping lists. Agreement with the simulator is partly expected because it supplied most weights.

**Equipment checks.** Calibration, effect comparisons and validation check the actual weapons, off hand, class, armor, level, slot, suffix, enchant and unique limits. Invalid mixed draws are retried. The simulator grants Dire Bear Form's multiplier to both base and bonus equipment armor. Unmodified armor is added separately. The Rogue builds assume three ranks of Precision in Combat and Assassination and two in Subtlety. Enhancement samples use a two-hander. Published set bonuses are counted once per threshold. Conditional and proc values remain uncertain.

The lists were read on 22 December 2026 from [timesaver.gg](https://timesaver.gg/tools/wow-forever/bis/warrior/protection), [wowtbc.gg](https://wowtbc.gg/) and [method.gg](https://www.method.gg/wow-forever). They are not in the repository, because their terms do not clearly allow it.

## Data

The item database, reference builds and simulation inputs come from [wowsims/forever at 40c1345](https://github.com/wowsims/forever/tree/40c1345bec8195c7db6418c3bfef1a6fa12beafc) under the MIT license. The package includes `Guild/WOWSIMS-LICENSE.txt`. The tab displays the model date. See the [rebuild instructions](../../tools/raid-readiness/README.md) for recalibration after balance changes.

## Runtime

Nothing runs until the tab is opened. The members in view are scored at once and the rest ten at a time, 0.1 seconds apart. Scoring pauses in combat and stops when the tab closes. Results stay in memory, one per member, and are worked out again after that member's gear, talents or role changes. The guild list uses item data the client already has. Only the member being looked at can have items loaded. The feature sends no message and inspects nobody. A role picked by hand is stored in `guild.raidRoles` on this computer and never sent. Anonymous mode clears the search and hides the roster. See [performance.md](performance.md) for offline timings.

## Limits

- The following are assumptions in the formula — the label cuts, the finds per slot, the boss swing, 90% uptime of the block ability, the health limit for damage and healing specs, the share of healer mana.
- Health, armor and avoidance use a typical race. Buffs, consumables and most talents are left out for everyone alike.
- Weapon speed is not in the client's item data, so only damage per second counts.
- For Protection Paladins the survival reference is low, because one of the two published pre-raid kits is offensive. The limit rarely applies to them.
- The Upgrades page uses older weights of its own and can disagree with the next steps shown here.
- The translations were not reviewed by native speakers.

## To check in the client

Nobody has run this version in the game. Back up `WTF` first ([client.md](client.md)).

- [ ] The tab opens from the guild window without a Lua error and shows your own character.
- [ ] For a tank, the health, armor and defense under "Why this score" are close to the character sheet without buffs.
- [ ] `/dump C_Item.GetItemStats(link)` for an enchanted and an unenchanted copy of one item: does the enchant change the numbers? The addon asks without the enchant, but the API response needs confirmation.
- [ ] The same for an item with bonus armor and for a shield: are bonus armor and block value included?
- [ ] After a login with an empty item cache, members move from "Loading" to a score within about two minutes, without stutter.
- [ ] Scroll, filter, sort, resize the window to its smallest size, switch through all languages. Text stays inside its columns.
- [ ] Pick another role, reload, and see that it is kept. "By talents" removes it.
- [ ] Enter combat while the list is scoring: it pauses and goes on afterwards.
- [ ] A Classic Era client says the feature is not available.
