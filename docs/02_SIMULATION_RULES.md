# 02 - Simulation rules

## Engine

Fixed tick = one simulated minute. Normal target 5 simulated minutes per real second; rendering interpolation independent of ticks. Process deterministic systems at defined intervals: movement each tick; needs each 10 minutes; routine decisions each 15 minutes or interrupt; prices hourly; memory decay, strategic intentions, prayers and politics daily or event-driven. Use stable IDs, seeded random generator with serialized state, sorted entity iteration, integer quantities for resources and money. Resolve concurrent resource claims deterministically; reserve inventory and release on cancellation.

Tick order: validate/apply scheduled commands -> time -> environment -> needs -> action queues -> action selection -> movement -> completion/transactions -> social events -> memories/relationships -> prayer/devotion -> publish events and invariant checks. External AI results become scheduled commands; no asynchronous mutation.

## Characters

Identity (name, age, appearance seed, home, profession), skills (farming, crafting, trading, leadership), inventory, wealth, home/workplace, current position, action, goals, needs (hunger, energy, health, safety, happiness, social connection, purpose). Traits in 0..100: greed, ambition, empathy, honesty, aggression, courage, loyalty, curiosity, sociability, diligence. Derived generosity and preferences may be computed from traits; avoid duplicate inconsistent values. Personality affects action weights, not just flavor text.

Action candidates: eat, sleep, work, travel, gather, sell, buy, help, socialize, pray, flee, repair, seek treatment, obey/resist divine suggestion. Preconditions and effects are explicit. Score normalized factors: need urgency + personality fit + goal contribution + social incentive + memory influence - cost - risk. Apply feasibility before scoring, urgency override for survival, action commitment/hysteresis and cooldowns to avoid oscillation. Deterministic tie break. Store top alternatives and component scores for inspector. Movement uses A* over passable logical tiles; invalidate affected paths when terrain changes, avoid recalculating every frame, recover from unreachable goals.

## Economy

Core goods food, wood, stone, tools; money as integer minor units. Farmer produces food, lumberjack wood, miner stone/ore (ore optional), craftsman tools, merchant distributes goods, builder builds, healer provides care, mayor optional. Recipes consume defined inputs and produce defined outputs. Basic market inventory, reserve, seller and buyer ownership; cap prices and track stock/demand moving averages. Market adjusts hourly, trades atomically, zero-sum money transfers except explicitly recorded mint/burn and tax transfers. Prevent negative inventory/money (unless explicit credit mechanic later). Starter resources must permit normal survival without intervention. Track every source/sink, including god-created resources, crop loss, spoilage, construction and consumption. Economic failure from severe scenarios is valid; failure due to scheduler bugs is not.

## Society and memory

Directed relationship dimensions: affection, trust, respect, fear, resentment, each bounded; separate public reputation. Significant events create memories with ID, event ID, subject, type, emotional impact, importance, timestamp, confidence and source (direct/witness/rumor). Active memory cap 50/person, retain high-value memories, archive historical events. Decay recency and salience but preserve important experiences. Retrieve by subject, event type, importance and recency; no vector DB for MVP.

A character sees only nearby events, their own interactions and information shared by others. World/player inspector may see full state, NPC reasoning may not. Rumor (P1): propagate a structured proposition, source and confidence based on trust; dedupe, limit spread, never silently turn rumor into fact. Relationships update through observed actions (help, fair trade, refusal, theft, betrayal, divine treatment). Use visible cause links. Social interactions occur when agents are near, eligible and not busy.

## Durable planning

Strategic intentions are typed, time-limited goals and bounded modifiers. Example merchant: accumulate wealth, save 0.8, negotiate 0.7, keep reserves, seek relationship with mayor; expires after five simulated days or major invalidating event. Engine chooses feasible actions and continues without LLM. Plan changes cannot override immediate needs or constraints. Procedural planning supplies defaults. LLM picks whitelisted goals and bounded modifiers; no arbitrary rules or text interpreted as executable logic.

## Governance (P1)

Mayor, treasury, elections, taxes, food reserve, redistribution and policy rules. Vote based on reputation, relationships, personal interests and policy preference. Factions emerge from common grievances and goals. Optional policy choices: public food reserves, price controls, welfare, tax rate, justice enforcement. Record decision evidence and rules; no claim that results predict real-world society. Implement minimal policy controls only where underlying mechanics exist.

## Divinity

Prayer, belief, devotion, fear, perceived benevolence and reliability are independent state variables. See product design. Witnessing events, testimony and direct experiences modify these via bounded deterministic deltas, affected by personality and prior belief. Do not equate fear with devotion. Separate public miracles and hidden overrides. God interactions and economic transfers produce typed events. Divine hand drops validate occupancy/passability; no arbitrary teleport into obstacles. Direct trait/relationship edits validate range and target existence. All UI operations execute through command layer.

## Event history and persistence

Significant event: {id, tick, type, participants, location, causeEventIds, visibility, importance, payload}. Causes must reference earlier events and form an acyclic graph. Use genuine recorded causes, not generated retrospective stories. Feed filters by importance; inspect cause graph with human-readable deterministic templates. Record command source, changes and reason. For long runs, rotate/archive event logs rather than unbounded memory. Snapshot includes world state, version, PRNG, clock, command ordering, active plans and scheduled commands. Restore rejects incompatible versions gracefully or applies explicit migration. Replay uses accepted commands with tick and order including recorded AI results; live AI itself is not deterministic.
