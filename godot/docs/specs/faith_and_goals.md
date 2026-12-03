# Faith, powers, petitions, goals, tiers, scenarios and rival gods (stream SIM-ECON)

Source of truth for `src/sim/{faith,powers,goals,scenarios,rivals}.gd` and `src/data/{powers,goals,scenarios}.json`.
Plan: `plans/CITY_BUILDER_PLAN.md` §4.5, §4.6, §6.5. Economy part: [`economy.md`](economy.md).

## 1. Devotion and faith pools

- `Person.devotion: Dictionary` player id -> 0..100 (how much the person believes in that god), `Person.fear` player id -> 0..100, `Person.god_resentment` player id -> 0..100. Initialised on first sight: solo/co-op every known god `faith.start_devotion + pious/4` (`temperament.pious`; co-op: split evenly), rival gods: the town founder `faith.start_devotion + pious/4`, other gods `faith.rival_start`.
- **Pools:** `World.faith_pools` player id -> float, the spendable faith of each god (solo: one pool). `SimFaith.pool(w, player)`, `SimFaith.income_per_day(w, player)` (`World.econ.faith_income`, rolling day).
- **Income:** SIM's prayer effect adds raw faith to `Town.faith` (a buffer). Every fine pass ECON drains the buffer: the raw amount is split over the gods by the devotion of the people praying right now (`yield = devotion/100 + fear/100 * faith.fear_yield`, x `faith_bonus` of a chapel they pray at), times `faith.prayer_yield` and the difficulty faith multiplier. `Town.faith_per_day` is the rolling income of the town for UI.
- **Drift (daily):** devotion +`faith.drift_served` (1.5) x (1 - devotion/100) to the person's congregation god when their faith need is above `faith.drift_need` (25) and their home (or camp) has faith coverage; -`faith.drift_neglect` with no faith coverage. Every prayer also deepens devotion (`faith.pray_devotion` per 10 praying ticks). Fear decays `faith.fear_decay`/day, resentment `faith.resentment_decay`/day.
- **Gossip (daily):** opinions about the gods spread among friends (SIM-LIFE relations with affection >= `social.friend_affection`): each god's devotion moves toward the friends' mean by `faith.gossip` (5 %) per day.
- **Congregation:** `SimFaith.congregation(w, person) -> player id` = highest devotion (ties: lower id) if >= `faith.min_congregation`, else 0.

## 2. Witnesses

`SimFaith.witness(w, town, tile, player, kind, strength)`: awake people of any town within `faith.witness_radius` tiles (and outdoors or at the target) react: `benevolent` -> devotion +6 x strength to the acting god and a memory; `fearful` -> devotion -6, fear +12, god_resentment +8 (x strength); witnesses outside the actor's congregation gain half the devotion (conversion in rival gods). Benevolent miracles also set `Town.stats.miracle_tick` (attractiveness +6 for 2 days), fearful ones `smite_tick` (-10).

## 3. Powers (commands, costs in `powers.json`)

All powers: `town` is derived from the target; the acting god pays from its pool (`not_enough_faith` otherwise). Witness reactions in brackets.

| type | fields | cost | effect |
|---|---|---|---|
| `power_hasten` | `structure` | 1 per remaining work-hour (min 1) | Missing materials are taken from the stock (`no_materials` if short), the site completes now (benevolent) |
| `power_bless_field` | `structure` (finished farm field) | 15 | +50 % yield for 2 days (`Structure.blessed_until`) (benevolent) |
| `power_rain` | `tile`, `town` | 20 | Fertility +40 within 6 tiles of fields' soil (cap 255), field fertility caches refreshed (benevolent) |
| `power_heal` | `person` | 10 | Health 100; target devotion +15 (benevolent) |
| `power_provide` | `household`, `amount` 1..50 | 2 per food | Food in the household pantry (benevolent, weak) |
| `power_inspire` | `person` | 15 | Mood +25 for a day (`mood_effects` "Inspired by the god", or an immediate happiness bump without SIM-LIFE) (benevolent, weak) |
| `power_nudge_hearts` | `person`, `other` | 20 | Suggestion: accepted with chance `0.35 + (devotion a + b)/400 + (kind a + b)/800` (stream `faith`); then +15 affection both ways (`Person.relations`). Faith is spent either way; result `accepted` |
| `power_mediate` | `feud` (id in `World.feuds`) or (`person`, `other`) | 25 | Ends the feud between their households if both households' adults trust the god (mean devotion >= `faith.mediate_trust`); else `low_trust` (no cost). Event `feud_ended`, `Town.stats.feuds_resolved` |
| `power_move_structure` | `structure`, `tile`, `rotation`? | 5 | Moves a finished building (not roads or fields) to a valid spot (placement rules; codes as `place_blueprint`) |
| `power_move_person` | `person`, `tile` | 0 | Lifts a person to a walkable tile in their town (fearful, weak) |
| `power_command` | `person`, `workplace` | 10 | Turns a job suggestion into a command: takes the job even when the slot is taken (the previous worker is released); target fear +10, god_resentment +(10 - devotion/10) |
| `power_smite` | `person` | 0 | Health -40 (floor 1), mood -20 for 2 days, target god_resentment +30 (fearful, strong) |

Codes: `not_enough_faith, no_materials, not_field, not_site, bad_amount, same_person, no_feud, low_trust, cannot_move, bad_target, no_person, no_household, no_structure` plus placement codes.

## 4. Petitions

`Town.petitions: Array[Dictionary]` `{id, kind, text, person, household, god, created, expires, state ("open"|"answered"|"fulfilled"|"expired"|"declined"), cost, power}`. At most `faith.max_petitions` open per town; new ones at 07:00 daily (stream `faith`) from real needs:

| kind | condition | text | answer |
|---|---|---|---|
| `heal` | a person with health < 50 | "Heal my mother, Ada" | `power_heal` effect |
| `hunger` | a household with an empty pantry and food < 2 days | "Our children are hungry" | `power_provide` 6 food |
| `home` | a homeless household | "We need a roof over our heads" | fulfilled by housing |
| `bigger_home` | household fills every bed | "Our family needs a bigger home" | fulfilled by moving |
| `water` | home without water coverage | "Bring water closer to our home" | fulfilled by coverage |
| `harvest` | a farm field with fertility < 0.5 | "Let our fields grow" | `power_bless_field` |
| `marriage` | a couple | "Bless the marriage of Ada and Tom" | inspire both (15) |
| `inspire` | a person with happiness < 40 | "Give me strength" | `power_inspire` |

`answer_petition {petition, decline?}`: grant pays the cost and applies the effect; decline closes it (devotion -3). Fulfilled-by-deed petitions close automatically when the condition is met before expiry. Answered or fulfilled: petitioner devotion +`faith.petition_devotion` (15), household +6, and a memory. Expired (after `faith.petition_days`): petitioner and household devotion -5, god_resentment +3.

## 5. Tiers, unlocks and milestone goals

**Tiers** (plan §4.6; SIM's `SimTowns.update_tier` checks people, food days, happiness, buildings; ECON adds `tier_extra_ok`): Town tier also needs 3 families with 3 living generations. `SimGoals.tier_progress(w, town) -> {tier, next, requirements: [{id, text, have, need, ok}]}` for the HUD; `SimGoals.unlocks(tier) -> {buildings: [...], features: [...]}` from the catalog (`tier`) and `goals.json` (`features`: hamlet: village teaser; village: market economy, festivals, trade policy; town: town hall policies). A tier-up books `Town.stats.tier_up_tick_N` (SIM) and ECON raises an event with the unlocks and the `goals.json tier_reward` faith.

**Milestone goals** (`goals.json`): `{id, text, metric, target, reward, min_tier}`. `Town.goals = {active: [ids], done: [ids], progress: {id: value}}`; 3 active at a time (first incomplete ones whose `min_tier` <= tier). Metrics: `homes_for_all`, `harvest`, `food_days`, `population`, `weddings`, `births`, `fed_days`, `household_size`, `feuds_resolved`, `water_homes` (share 0..1), `beautiful_tiles`, `petitions_answered`, `treasury`, `built`, `market_open`, `tier`. Completion pays `reward` faith to the town's gods (split by devotion share in co-op, the founder in solo/rivals).

## 6. Scenarios (`scenarios.json`, `configure_world {scenario}` at tick 0)

`World.scenario = {id, state: "running"|"won"|"lost", day_limit, text, result}`; checked daily at 06:00 and hourly for wins. Sandbox (no scenario) never ends.

| id | start | win | fail |
|---|---|---|---|
| `refugees` | wagon + 20 hungry refugees in 5 households camping, with their cart (60 food, 45 wood, 25 stone, 3 tools) | everyone housed and 3 days of food | day 14 passes |
| `old_grudge` | wagon start; the two founding households feud (`World.feuds`, heat 95, cools 4/day) and their members resent each other (`relations`) | the feud ends (mediation or cooling) and Hamlet tier is reached | day 24 passes or a founding family leaves |
| `faithless` | no shrine, faith 0, devotion 10 | a shrine and average devotion 30 | day 25 passes |

## 7. Rival gods (`World.mode == "rivals"`)

- Congregation per person (§1). `SimRivals.standings(w) -> [{player, name, devotees, towns, best_tier, faith, share}]` sorted by devotees.
- **Builders:** `SimHooks.may_work_on(w, person, structure)` is false in rival gods when the structure belongs to a god (`owner_player != 0`) other than the person's congregation; roads, markets and the town's own starting buildings (owner 0) are shared. `SimConstruction.plan_task` skips such sites.
- **Win conditions:** `World.rivals = {win: "tier"|"devotees"|"open", years, winner, reason}` (set with `configure_world {rivals_win, rivals_years}`): first god whose town reaches Town tier, or the most devotees after `years` years. `winner` stays 0 in open play.
- Powers on people work in any town (poaching believers); building commands stay limited to the god's own towns (SIM).
