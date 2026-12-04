# Faith, powers, petitions, goals, stages, scenarios and rival gods (stream SIM-ECON)

Source of truth for `src/sim/{faith,powers,goals,scenarios,rivals}.gd` and `src/data/{powers,goals,scenarios}.json`.
Plan: `plans/CITY_BUILDER_PLAN.md` §4.5, §4.6, §6.5. Economy part: [`economy.md`](economy.md).

## 1. Devotion and faith pools

- `Person.devotion: Dictionary` player id -> 0..100 (how much the person believes in that god), `Person.fear` player id -> 0..100, `Person.god_resentment` player id -> 0..100. Initialised on first sight: solo/co-op every known god `faith.start_devotion + pious/4` (`temperament.pious`; co-op: split evenly), rival gods: the town founder `faith.start_devotion + pious/4`, other gods `faith.rival_start`.
- **Pools:** `World.faith_pools` player id -> float, the spendable faith of each god (solo: one pool), soft-capped (§1b). `SimFaith.pool(w, player)`.
- **Prayer income (what the HUD shows as "Faith +N/day"):** `SimFaith.prayer_income_per_day(w, god) -> float` reads **`World.faith_income[god]`** (synced to clients, so the HUD works everywhere; rolling sum of the last 24 hourly buckets, updated hourly). It counts **only faith raised by prayer**, after the crowd, reservoir and difficulty factors. Excluded: goal and tier rewards (`SimFaith.add_reward`, paid in full to the pool and booked cumulatively in host-only `World.econ.faith_rewards[god]`), spending and fading, and anything put straight into a town's prayer buffer `Town.faith` other than by praying (QA tools, tests): SIM's prayer effect books what it adds in `Town.econ.prayed`, and the fine pass counts only that share of the drained buffer as income. `SimFaith.income_per_day` is the older name of the same value; `Town.faith_per_day` is the town's prayer income on the same rule.
- **Income:** SIM's prayer effect adds raw faith to `Town.faith` (a buffer). Every fine pass ECON drains the buffer: the raw amount is split over the gods by the devotion of the people praying right now (`yield = devotion/100 + fear/100 * faith.fear_yield`, x `faith_bonus` of a chapel they pray at), times `faith.prayer_yield` and the difficulty faith multiplier. `Town.faith_per_day` is the rolling income of the town for UI.
- **Drift (daily):** devotion +`faith.drift_served` (1.5) x (1 - devotion/100) to the person's congregation god when their faith need is above `faith.drift_need` (25) and their home (or camp) has faith coverage; -`faith.drift_neglect` with no faith coverage. Every prayer also deepens devotion (`faith.pray_devotion` per 10 praying ticks). Fear decays `faith.fear_decay`/day, resentment `faith.resentment_decay`/day.
- **Gossip (daily):** opinions about the gods spread among friends (SIM-LIFE relations with affection >= `social.friend_affection`): each god's devotion moves toward the friends' mean by `faith.gossip` (5 %) per day.
- **Congregation:** `SimFaith.congregation(w, person) -> player id` = highest devotion (ties: lower id) if >= `faith.min_congregation`, else 0.

## 1b. The reservoir: a soft cap on faith

Without limits, pools grow forever (SIM's 200-day soak reached ~41 000 per god), so late-game powers stop being decisions. Each god's pool has a **soft cap** (`World.faith_caps`, synced, recomputed hourly; `SimFaith.cap(w, god)`), set by `powers.json reservoir`:

`cap = base (100) + per_devotee (4) x devotees + per_holy (40) x holy weight`

- **Devotees:** every living person counts `clamp(devotion / 50, 0, 1)` for each god (a believer at 50+ counts fully, a doubter at 25 half), in every town: poaching believers raises a rival god's cap.
- **Holy weight:** finished shrine 1, chapel 3, +2 when consecrated, a holy site (consecrated garden or fountain) 4. In rival gods a town's holy places count for its founder; in solo and co-op for every god.
- **Crowds:** a town's prayer income is multiplied by `crowd_factor = min(1, (30 / residents)^0.5)`: full up to 30 people, then it grows with the square root of the population (80 people 0.61, 150 people 0.45). Many small towns or devout believers pay off more than sheer size.
- **Diminishing income:** new prayer faith is multiplied by `income_factor`: 1.0 while the pool is below 60 % of the cap, falling linearly to 0.25 at the cap and 0.1 above it (`SimFaith.income_factor`). Goal and tier rewards are paid in full.
- **Fading:** every hour 1 % of the part of the pool above 80 % of the cap fades (`SimFaith.fade`, total in `World.econ.faith_faded`). A hoard melts to around the cap within days; unspent faith is wasted faith.
- **Early game unchanged:** a 6-person camp with a shrine has a cap of ~160 and rarely holds more than 60-100, so it earns in full. A 60-person village with a shrine sits near 380, a 150-person town with a consecrated chapel and shrine near 1 000.

## 2. Witnesses

`SimFaith.witness(w, tile, player, kind, strength, memory_text)`: awake people of any town within `faith.witness_radius` tiles (and outdoors or at the target) react: `benevolent` -> devotion +6 x strength to the acting god and a memory; `fearful` -> devotion -6, fear +12, god_resentment +8 (x strength); witnesses outside the actor's congregation gain half the devotion (conversion in rival gods). Benevolent miracles also set `Town.stats.miracle_tick` (attractiveness +6 for 2 days), fearful ones `smite_tick` (-10).

## 3. Powers (commands, costs in `powers.json`)

All powers: `town` is derived from the target; the acting god pays from its pool (`not_enough_faith` otherwise). Witness reactions in brackets.

| type | fields | cost | effect |
|---|---|---|---|
| `power_hasten` | `structure` | 1 per remaining work-hour (min 1) | Missing materials are taken from the stock (`no_materials` if short), the site completes now (benevolent) |
| `power_bless_field` | `structure` (finished farm field) | 15 | +50 % yield for 2 days (`Structure.blessed_until`) (benevolent) |
| `power_rain` | `tile` | 20 | Fertility +40 on dry land within 6 tiles (cap 255), terrain revision bumped, field fertility caches refreshed (benevolent) |
| `power_heal` | `person` | 10 | Health 100; target devotion +15 (benevolent) |
| `power_provide` | `household`, `amount` 1..50 | 2 per food | Food in the household pantry (benevolent, weak) |
| `power_inspire` | `person` | 15 | Mood +25 for a day (`mood_effects` "Inspired by the god"), devotion +5 (benevolent, weak) |
| `power_nudge_hearts` | `person`, `other` | 20 | Suggestion: accepted with chance `0.35 + (devotion a + b)/400 + (kind a + b)/800` (stream `faith`); then +15 affection both ways (`Person.relations`). Faith is spent either way; result `accepted` |
| `power_mediate` | `feud` (id in `World.feuds`) or (`person`, `other`) | 25 | Ends the feud between their households if both households' adults trust the god (mean devotion >= `faith.mediate_trust`); else `low_trust` (no cost). Event `feud_ended`, `Town.stats.feuds_resolved` |
| `power_move_structure` | `structure`, `tile`, `rotation`? | 5 | Moves a finished building (not roads or fields) to a valid spot (placement rules; codes as `place_blueprint`) |
| `power_move_person` | `person`, `tile` | 0 | Lifts a person to a walkable tile in their town (fearful, weak) |
| `power_command` | `person`, `workplace` | 10 | Turns a job suggestion into a command: takes the job even when the slot is taken (the previous worker is released); target fear +10, god_resentment +(10 - devotion/10) |
| `power_smite` | `person` | 0 | Health -40 (floor 1), mood -20 for 2 days, target god_resentment +30 (fearful, strong) |

Codes: `not_enough_faith, no_materials, not_field, not_site, bad_amount, same_person, no_feud, low_trust, cannot_move, bad_target, no_person, no_household, no_structure` plus placement codes.

**Costs grow with the town where it makes sense:** `power_bless_field`, `power_rain` and `power_mediate` cost x1 / x1 / x1.25 / x1.4 / x1.5 / x1.75 at Camp / Hamlet / Village / Market town / Town / City (later stages up to x2.75; `powers.json tier_cost`, flag `tier_scale`; the target's town). Landmark bonuses may lower every miracle's price (`power_cost` effect). Bless the town and consecrate need a village (stage 3, `min_tier` 2); gardens and fountains become holy sites at the town stage (5, `holy_site_tier` 4). Powers on one person (heal, inspire, nudge, smite, command) keep their price; hasten already scales with the work left.

### 3b. Late-game sinks (big works)

| type | fields | cost | needs | effect |
|---|---|---|---|---|
| `power_bless_town` | `town` | 6 per resident (min 80) | Village | A blessed season: every finished field +50 % for 3 days, everyone "A blessed season" +8 mood for 3 days, devotion +2 (benevolent at the centre). Not again while it lasts (`already_blessed`; `Town.stats.blessed_until`) |
| `power_consecrate` | `structure` | shrine 120, chapel 250, holy site 400 | Village (shrine, chapel), Town (holy site) | `Structure.consecrated`: prayers there count double, holy weight +2; a garden or fountain becomes a **holy site** with faith coverage radius 12 and +10 beauty. Residents' devotion +8. Once per structure (`already_consecrated`, `not_holy`); in rival gods only in the god's own towns |
| `power_convert` | `town` (a rival's) | 12 per resident (min 100) | rival gods | A sermon: people within 14 tiles of the centre gain +10 devotion to the preacher and lose 5 to their current god. Cooldown 2 days per town and god (`too_soon`, `own_town`, `not_rivals`) |

SimAutoPlayer spends a pool above 70 % of its cap on these (consecrate, bless the town, holy site, sermons in rival gods).

### 3c. Faith balance (validated with the bots)

- **Before the reservoir:** SIM's 200-day soak (4 rival towns) reached ~41 000 faith per god.
- **After** (`tools/balance_soak.gd -- days=200`, 4 rival gods, ~630 people): pool / cap / income per day per god at day 20: 27-168 / ~250 / ~20; day 60: 67-459 / 550-950 / 90-186; day 100: 180-620 / 900-1 400 / 190-280; day 200: 240-1 800 / 1 400-2 800 / 280-350. A big work costs 3-6 days of income (bless a 150-person town 900, a sermon there 1 800, consecrations 120-400), small miracles (10-25) stay cheap. 840 powers used over 200 days; the god whose sermons won believers has the largest cap.
- **Rival gods** (`tools/balance_rivals.gd -- gods=3 years=20 days=120`): pools 150-1 100 at day 120, devotee shares 29-37 %, still contested.
- **Early game unchanged:** `balance_econ` Normal greedy (60 days): 6 -> 59 people, Village, 2 000 faith earned and 1 900 spent (before: 6 -> 63, 1 770 / 1 710); pools stay under 60 % of the cap until the Village tier.

## 4. Petitions (prayers to answer)

`Town.petitions: Array[Dictionary]` `{id, kind, text, person, household, god, created, expires, state ("open"|"answered"|"fulfilled"|"expired"|"declined"), cost, power, urgency, data}`. `data` names the people and places the prayer is about (`target` person or field, `other` suggested partner, `feud`, `workplace`, `lost`). At most `faith.max_petitions` (3) are open per town, so the list stays readable. New ones come once a day at the town's petition hour (stream `faith`, chance `faith.petition_chance + population/60`; `SimFaith.petition_hour`: 08:00-17:00, from the town id and the day, so prayers and their expiry two days later do not all land in one morning hour; 07:00 on the day an old save is loaded on and on a new world's first day): of the candidates without an open prayer of the same kind for the same household (`partner`, `work`, `grief`: the same person), the **most urgent** wins (`ailife.json petitions.urgency`), a random one among equals. Candidates from real state (`SimFaith.candidates` plus `SimPetitions.candidates`):

| kind | condition | text (template) | urgency | answered by (`power`) |
|---|---|---|---|---|
| `heal` | a person with health < 50 | "Heal Ada, please" | 5 | `power_heal` on `data.target` |
| `hunger` | a household with an empty pantry and food < 2 days | "Our family is hungry" | 5 | `power_provide` to the household |
| `home` | a homeless household | "We need a roof over our heads" | 4 | fulfilled by housing |
| `grief` | partner, parent or child died in the last `petitions.grief_days` (3) days | "Comfort me, I miss Tom" | 4 | `power_inspire` (or `power_heal`) on the mourner |
| `feud` | the household is in a feud with heat >= `petitions.feud_heat` (25); its eldest adult prays | "End the quarrel between us and the Smiths" | 3 | `power_mediate` of `data.feud` |
| `inspire` | a person with happiness < 40 | "Give me strength, I am losing heart" | 3 | `power_inspire` |
| `work` | an adult who can work without a job (not a builder), or whose life goal is `trade` / `open_shop`, and a finished workplace in town (`data.workplace`: the goal's target, else free slots first, nearest) | "Give me honest work at the bakery" | 3 | `power_command` of the petitioner |
| `harvest` | a farm field with fertility < 0.5 | "Let our field grow" | 2 | `power_bless_field` |
| `partner` | an adult free to court (`SimSocial.can_court`) without a courtship under way, social need < 70 or older than 24, and someone in town they could marry (`data.other`: best mutual affection, then id) | "Send me someone to share my life with" | 2 | `power_nudge_hearts` with the petitioner |
| `water` | home without water coverage | "Bring water closer to our home" | 2 | fulfilled by coverage |
| `bigger_home` | household fills every bed (`SimHomes.beds`: level and joined lots count) | "Our family needs a bigger home" | 2 | fulfilled by more beds: upgrading the home (`Structure.level`), joining it with a neighbour, or moving; the Prayers row says "their home can be upgraded now" when `SimHomes.upgrade_fail` is empty |
| `child` | a married couple in one household, the mother of fertile age, room for a baby (`SimLife.birth_chance` > 0), fewer than 3 children | "Bless us with a child" | 1 | `power_inspire` on either partner; both also get "Hoping for a child" (+8 mood, 2 days), which raises the birth chance |
| `marriage` | a couple | "Bless the marriage of Ada and Tom" | 1 | `power_inspire` on either |

**Answering with a miracle.** Every successful power command that matches an open prayer (its `power` and the person, household, field or feud in `data`) answers it (`SimPetitions.on_power`, called at the end of `SimPowers.execute`; a command carrying the prayer's id as `petition` answers that prayer first). The normal power rules and prices apply: the player still casts it, and nudge hearts answers the prayer whether or not the pair takes the hint. `answer_petition {petition, decline?}` stays for the old grant kinds (heal, hunger, harvest, marriage, inspire: pays the cost and applies the effect; other miracle kinds answer `use_miracle`, building kinds `needs_deed`) and declines any kind (devotion -3). Fulfilled-by-deed prayers close automatically when the condition is met before expiry.

**Pacing.** A miracle that answers a prayer closes it at once. A prayer fulfilled by life (a house built, a wedding) is closed in its own hour slot (`(hour + id) % SimPetitions.THANKS_EVERY == 0`, every 2 hours; it cannot expire while waiting), so one big moment does not pile its thanks and the town goals they complete into a single minute.

**Reactions.** Answered or fulfilled: petitioner devotion +`faith.petition_devotion` (15), household +6, mood "Prayer answered" +10 for a day, the memory "The god answered my prayer for a partner" (the kind's words, `SimPetitions.WHAT`), and the event `petition_answered` "Ada thanks the god: <thanks>" with `data {petition, kind, state, thanks}` (a template per kind; the AI may re-word it for display, ai.md §12.1). Expired (after `faith.petition_days`): petitioner and household devotion -5, god_resentment +3, the petitioner's mood "Prayer unanswered" -4 for a day and the memory "The god did not answer my prayer for ...", event `petition_expired` with `data {petition, kind, state, sigh}`.

### 4a. Prayer themes and voices (owner, 0.3.0 playtest)

Owner: prayers felt repetitive ("I want to work at place X" is boring; grief was the moving part). Every prayer must feel individual: sometimes silly, sometimes eerie, sometimes moving, always fitting the person and the age the town lives in. Some worries change with the eras, some stay the same (love, loss, children, sickness, money).

- **Kind stays the contract.** The kinds and their answers (the table above) do not change; a theme only colours *why* and *how* they ask.
- **Themes** (`src/data/prayers.json`, data only): per kind a list of themes `{id, eras: [...] or "all", topic, tones: [...], weight}`; `topic` is one plain sentence for the model ("their goat ate the wedding bread", "the new factory whistle wakes the baby"), `eras` from `SimCatalog.ERAS` (medieval, early_modern, industrial, electric, modern). At least 8 themes per kind, a third of them for any era.
- **Tones:** `silly`, `eerie`, `moving`, `plain`, `bitter`, `hopeful`. Grief, heal and hunger never get `silly`.
- **Picking** (`SimPetitions.pick_theme(w, town, kind, person, rng)`, when the prayer is made): themes of the town's era and "all", weighted, never the theme this person used last (`Person.last_prayer_theme`), and not one of the town's last 3 themes of that kind (`Town.econ["prayer_themes"]`). The pick goes into `data.theme` and `data.tone`; the seeded `petitions` stream keeps it deterministic.
- **Templates** (`prayers.json` `lines`): per kind and theme 3+ open lines and per kind 6+ thanks and 6+ sighs per tone family, with slots `{name}`, `{lost}`, `{other}`, `{family}`, `{place}`, `{child}`, `{job}`, `{age}`; `pe.text` is the filled open line, `SimPetitions.thanks/sigh` pick from the kind's lines (seeded by petition id). Slots without a value pick another line.
- **Twist** (owner: "a combination of everything that might matter, with a modifier that's more or less random"): `prayers.json` `twists`: 40+ short modifiers of how this person prays `{id, eras, tones, text}` ("they haggle with the god like at the market", "they whisper so the neighbours can't hear", "they pray in a clumsy rhyme", "they confess something small on the side", "they are angry at the god first", "a child keeps interrupting"). One is picked per prayer (seeded, fitting era and tone) into `data.twist` (the text). Templates ignore it; the AI prompt always gets it on top of the theme, tone, era and the person's life.
- **Everything that bothers people** (owner: "not just at the god: their own state, everything humans could be bothered by. WHY GOD, WHY ME, WHY LET CHILDREN STARVE, and the player thinks 'give me a break, I built too many X'; but also 'my girlfriend broke up with me, help me through this', where you think 'yeah, you've got issues, man'. The whole shebang."): themes may carry a `needs` condition on the person's real state (`SimPetitions.person_state(w, p)`: a courtship that ended or a rejected proposal, a dream given up, children moved out, widowed, old age, an empty purse, a feud, sick, lonely (low social need, no friends), bored (low fun), no home, recently moved, a new baby, just married, envy of a richer neighbour); a theme whose `needs` holds is preferred (x3 weight). `inspire` (losing heart, happiness < 40) carries most of these. Tone `dramatic` (an over-the-top lament: "WHY, god, WHY me?") joins the tones (never for grief of a child; allowed for petty troubles).
- **Dark humour, rarely** (owner: "dark stuff sometimes: envy, greed, murder even, not too dark, funny dark; just a small portion or it gets boring"): tone `dark` for envy, greed, petty revenge and mock-murderous wishes played for laughs ("Lord, grant me patience with my neighbour. Or a shovel and an alibi."). About 1 prayer in 15 (`dark_share` 0.07 in `prayers.json`, applied after the theme pick: a theme that allows `dark` takes it with that chance). Never with grief, heal or hunger, never graphic, never children as victims, never self-harm, never real-world groups; always clearly a joke.
- **The town in the prayer** (owner: "if something is scarce, give the god a hard time; wonder why wood lies around everywhere while people starve; a lot of stone but no steel: has the god dozed off in god time and missed that people moved on to a new age?"): `SimPetitions.town_notes(w, town) -> Array[Dictionary]` derives observations from the town's real state with thresholds in `prayers.json` `town_notes` (`{id, when, text, lines}`): shortages (food under 3 days, a material the open sites wait for), gluts (a material far above need, e.g. wood > 1000 while food < 3 days), imbalances, falling behind the age (the era's material (bricks town, steel industrial city, concrete metropolis) at 0 while an older one piles up), homeless families, many unemployed, recent deaths, fires, an empty treasury. With `town_note_chance` (0.35, 0.7 when a note is severe) one note goes into the prayer: `data.town` (its plain text, e.g. "wood piles up everywhere while families go hungry") and `pe.text` may use one of the note's own lines (slots as above plus `{plenty}`, `{scarce}`). The AI prompt gets `data.town` and a short picture of the town and may tease, needle or blame the god about it in the prayer's tone.
- **Fewer work prayers:** `work` only for adults without a job for a whole day, or with the `trade` / `open_shop` goal, and at most one open `work` prayer per town.
- **Grief** keeps its weight: a death in the family is the most moving prayer; grief themes name the one lost, how they died (age, sickness, accident), and what is missed.

## 5. Stages, landmarks and milestone goals

**Ten stages** (plans/PROGRESSION_PLAN.md §2; `Town.tier` is the stage index, ids in `SimCatalog.TIER_IDS`: camp, hamlet, village, market_town, town, city, industrial_city, electric_city, metropolis, megacity). Requirements and the rules are SIM's (simulation.md §14); the generations rule is **no longer a gate**. `SimGoals.tier_progress(w, town) -> {tier, next, top, requirements: [{id, kind, text, have, need, ok}]}` for the HUD (`next` -1 at the highest stage of this version, `balance.json stages_open` = 6); `SimGoals.unlocks(stage) -> {buildings, techs, features}` (buildings of later updates are left out). A stage-up books `Town.stats.tier_up_tick_N` and ECON raises a `tier_up` event "Willowbrook is now a market town! Unlocked: ... (+N faith)" with `data {tier, stage, era, unlocks}` and the `goals.json tier_reward[stage]` faith (0, 20, 30, 45, 60, 80, 100, 120, 150, 200).

**Landmarks** (one per stage, `landmarks.json`; building data in `buildings.json` with `landmark: true` and `phases`): stage N's landmark is a requirement of stage N+1. When it is finished (event `landmark_done`) the town chooses **one of three permanent bonuses** (economy / people / faith) with `choose_landmark_bonus {town, landmark, bonus}`: any god who may act in the town (in co-op the first one to choose); the first choice is free, a change later costs `change_cost` (300) faith from the acting god's pool (`not_enough_faith`). `Town.landmark_bonus` (landmark -> bonus) is saved and synced; the bonus effects add to `SimProgress.effect` (simulation.md §14).

| Stage | Landmark | Economy | People | Faith |
|---|---|---|---|---|
| 1 | Founders' Totem | +15 % wood and stone | +4 happiness | +15 % prayer faith |
| 2 | Stone Circle | +15 % food | festivals half price, +50 % joy | faith coverage +30 % reach |
| 3 | Bell Tower | +8 % output everywhere | +30 % births | +20 % prayer faith |
| 4 | Clock Tower | +25 % rent and tax income | workers tire 20 % slower | miracles -10 % |
| 5 | Cathedral | +10 attractiveness, traders pay 10 % more | 30 % less sickness and early death | +30 % prayer faith |
| 6 | Observatory | +30 % knowledge | skills grow 50 % faster | miracles -15 % |
| 7 | Crystal Palace | traders pay 25 % more | +5 happiness | +25 % prayer faith |
| 8 | Radio Tower | services reach 20 % further | +4 happiness | radio sermons (below) |
| 9 | Grand Opera | +20 % rent and tax income | +15 attractiveness | +20 % prayer faith, miracles -10 % |
| 10 | Sky Spire (the Great Work, simulation.md §16f) | +20 % output everywhere | +8 happiness | +50 % prayer faith |

**Radio sermons** (`sermon_global`): every home of the town counts as served by a shrine for the daily devotion drift (the radio reaches everyone), and in rival gods a sermon (`power_convert`) by that town's god reaches everyone in the target town (no 14-tile radius) and the rival god's other towns at half strength.

**Milestone goals** (`goals.json`): `{id, text, metric, target, reward, min_tier}` (`min_tier` is the stage index). `Town.goals = {active: [ids], done: [ids], progress: {id: value}}`; 3 active at a time (first incomplete ones whose `min_tier` <= stage). Metrics: `homes_for_all`, `harvest`, `food_days`, `population`, `weddings`, `births`, `fed_days`, `household_size`, `feuds_resolved`, `water_homes` (share 0..1), `beautiful_tiles`, `petitions_answered`, `treasury`, `built`, `market_open`, `tier`, `generations` (families with 3 living generations: the old Town gate is now the milestones "A family with 3 living generations" and "Three families with 3 living generations"), `techs`, `home_upgrades`, `joined_homes`, `tenants` (tenants living in the town), `powered_homes` (share 0..1 with power), `rail_tiles`, `great_work` (Great Work phases finished). Stage 7-10 milestones: first tenants, 100 / 500 tenants, a powered town, a railway, phases of the Great Work. Completion pays `reward` faith to the town's gods (split by devotion share in co-op, the founder in solo/rivals).

## 6. Scenarios (`scenarios.json`, `configure_world {scenario}` at tick 0)

`World.scenario = {id, state: "running"|"won"|"lost", day_limit, text, result}`; checked daily with ECON's late rules (12:49, simulation.md §2) and hourly for wins. Sandbox (no scenario) never ends.

| id | start | win | fail |
|---|---|---|---|
| `refugees` | wagon + 20 hungry refugees in 5 households camping, with their cart (60 food, 45 wood, 25 stone, 3 tools) | everyone housed and 3 days of food | day 14 passes |
| `old_grudge` | wagon start; the two founding households feud (`World.feuds`, heat 95, cools 4/day) and their members resent each other (`relations`) | the feud ends (mediation or cooling) and the hamlet stage is reached | day 24 passes or a founding family leaves |
| `faithless` | no shrine, faith 0, devotion 10 | a shrine and average devotion 30 | day 25 passes |

## 7. Rival gods (`World.mode == "rivals"`)

- Congregation per person (§1). `SimRivals.standings(w) -> [{player, name, devotees, towns, best_tier, faith, share}]` sorted by devotees.
- **Builders:** `SimHooks.may_work_on(w, person, structure)` is false in rival gods when the structure belongs to a god (`owner_player != 0`) other than the person's congregation; roads, markets and the town's own starting buildings (owner 0) are shared. `SimConstruction.plan_task` skips such sites.
- **Win conditions:** `World.rivals = {win: "tier"|"devotees"|"open", years, winner, reason}` (set with `configure_world {rivals_win, rivals_years}`): first god whose town reaches the town stage (stage 5), or the most devotees after `years` years. `winner` stays 0 in open play.
- Powers on people work in any town (poaching believers); building commands stay limited to the god's own towns (SIM).

## 8. Life goals (ambitions, stream AILIFE)

`src/sim/life_goals.gd` (`SimLifeGoals`), values in `src/data/ailife.json goals`. Every adult or elder may hold one ambition: `Person.life_goal = {id, target, base, since, until, by ("sim"|"ai")}` (empty = none), `Person.goal_offer = {options: [{id, target, score}], until}` while a choice is pending, `Person.goal_history` (the last 6 `{id, state, tick}`). All three are saved and synced.

**Offers.** At 08:00 of each town's hourly pass, up to `offers_per_day` (3) residents without a goal or offer get an offer (adults and elders, not leaving, `cooldown_days` (2) after their last goal ended; ascending id from a day-dependent offset so everyone gets a turn). The offer is the whitelist of ambitions that fit their state right now, each with a SIM utility `score`:

| id | offered when | target | nudge while held | fulfilled when |
|---|---|---|---|---|
| `marry` | `SimSocial.can_court` | crush (`SimSocial.crush_of`) or 0 | +`court_bonus` (0.6) affection per hour of contact with another single | married |
| `child` | married, partner alive in the same household, mother of fertile age, fewer than 3 children | partner | birth chance x `birth_factor` (1.3) | a child of theirs is born after `since` |
| `trade` | can work, not a builder; unemployed, or another kind of workplace in town | a workplace (free slot first) | at 08:00 with `switch_chance` (0.35) they take the target's free slot, unless they are the last worker of their workplace (0.3.0 pacing: two elders left a camp's only woodcutter for the fields and the camp ran out of wood) | they work at a workplace of another type than `base` (any, when they had none) |
| `own_home` | household camping, or an adult of 20+ living with their parents | 0 | - | their household has a home and no parent of theirs lives in it |
| `make_peace` | household in a feud | feud id | that feud cools `peace_cooling` (3) extra per day | the feud ended |
| `open_shop` | the market runs (`SimEconomy.market_on`: a finished market, market-town stage, with a merchant) and a market or tavern has a merchant job, not a merchant yet | that building | as `trade` | profession `merchant` |
| `move_town` | eldest adult of the household, another town connected by road (`SimTrade.connected`; rival towns only if open to trade) with free beds for the household | town id | at 08:00 with `move_chance` (0.25) the household moves there (`SimTrade.relocate`, event `moved_town`) | living in another town than `base` |
| `town_stage` | a next stage is open (`SimGoals.tier_progress(w, town).next >= 0`) | town id | - (the hint names the first unmet stage requirement, e.g. "needs founders' totem to become a hamlet") | the town's tier (`Town.tier`, stage index) is above `base` |

Scores: a base per id (`ailife.json goals.scores`) plus temperament (sociable for marry, kind for child and make_peace, diligent for trade, curious for move_town and open_shop) and situation (a crush, being unemployed or camping weigh more). After `offer_hours` (4) without a valid `choose_life_goal`, the SIM takes the best score (ties: list order). `choose_life_goal {person, goal}` (player 0 only, `system_only` otherwise; codes `no_person`, `no_offer`, `not_offered`) takes an offered id: the host's AI picks this way (ai.md §12.2). Either way a memory "I dream of marrying" follows and the event `goal_set` (quiet: chronicle only).

**Resolution (hourly).** Fulfilled (announced in the person's own hour slot, `SimLifeGoals.resolves_at`: `(hour + id) % 3 == 0`, so a wedding or birth that fulfils several dreams does not pile up its cards): event `goal_fulfilled` "Ada's dream came true: she is married" (a partner who dreamed the same marry/child dream shares the one event: "... Ben dreamed it too."), memory "My dream came true: ...", mood "A dream come true" +12 for 48 h, devotion +3 to their congregation. Given up after `days` (8) or when it became impossible (partner died, feud households gone, target town gone, too old to court): event `goal_given_up`, memory "I gave up on ...", mood "Gave up a dream" -5 for 24 h. Both are written to `goal_history`. The `trade` and `open_shop` goals also make a `work` prayer candidate, so a villager who wants another job may pray for it.

Tests: `tests/godot/test_sim_life_goals.gd` (whitelist per state, utility fallback at the deadline, `choose_life_goal` validation, fulfilment and give-up, nudges, determinism and save/load) and `tests/godot/test_sim_petitions.gd` (every new prayer kind from real state, urgency pick and cap, answers by matching powers, reactions, expiry).

## 9. The end goal: the valley complete

Finishing the stage-10 Great Work (`sky_spire`, plan PROGRESSION_PLAN §5) completes the valley through `SimHistory.valley_complete(w, town)` (simulation.md §15): once per world, an event `valley_complete`, the final statistics snapshot (years, peak population, generations, landmarks, miracles, faith, per player) in `World.history.done`. In solo the player has won; in co-op the whole valley has (one shared ending, every town's chapter in one book); in rival gods the ending is shared too and the statistics name each god's devotees, faith and miracles (the rival win conditions of §7 are unchanged). Play continues afterwards; nothing is locked.
