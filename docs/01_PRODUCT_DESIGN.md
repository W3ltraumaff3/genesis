# 01 - Product and game design

## Vision

GENESIS is a living, beautiful god game: watch a miniature society develop, follow a single person through life, intervene with a divine hand and see consequences ripple through the world. The player's power is broad, but people have personalities, incentives, imperfect knowledge, memories and independent goals. Think Black & White's tangible deity-player relationship, WorldBox's experimentation, RimWorld's emergent stories, and Tiny Glade's atmosphere. Use these as design references only; create original assets and mechanics.

## Core loop

Observe -> inspect causes -> choose a god power or influence -> watch reaction -> discover unintended consequences -> intervene or leave it alone. No mandatory victory condition. Support calm observation, benevolent stewardship, mischievous chaos and repeatable social experiments.

Default world: 64x64 logical tiles (terrain appears continuous), one village, 30 named inhabitants, mixed professions, usable food reserves and land. Seeded starting generation. Time pause, 1x, 2x, 5x, 20x and headless fast-forward. Optional unattended mode. Single player, local-first; no accounts or multiplayer required.

## P0: one-week playable vertical slice

- Stylized 3D terrain, river/pond, trees, roads, farmland, distinctive houses, market, shrine, animated villagers; warm lighting and day/night cycle; beautiful close and wide camera views.
- Needs, traits, goals, work, movement, eating, resting, production, consumption, ownership, market trade, memories and relationships.
- Divine hand interaction: select/follow villagers; pick up and relocate safe movable objects or villagers with valid drop preview; paint resources/fertility; bless/heal; curse; trigger rain/drought/fire; edit traits, possessions, professions and relationships; spawn inhabitants and resources; place simple buildings/paths on valid terrain.
- At least one worship/fear response loop: witnessed miracles change belief, trust, fear and devotion; villagers gather at a shrine, pray or petition; player can answer or ignore prayers. These are mechanics, not merely text.
- Distinguish Influence (suggestion, may reject), Command (pressure, resistance possible), Override (direct god power). All have visible effects and provenance. No god power needs an LLM.
- Causal event feed and inspector, relationship view, resource/economic trends, action reasons, visible prayers, undo/restart by restoring snapshots (not destructive arbitrary history edits).
- Save/load, seeded restart, deterministic replay of recorded inputs, time controls.
- Ollama local/remote setup, disabled mode, bounded inference, user-controlled pause, telemetry, at least one strategic planning and player conversation use case, procedural fallbacks.
- Natural language god console: propose a small batch of typed commands, preview consequences, explicit confirm before execution. Offline command palette exposes same powers.

## Divine power catalog

| Power | MVP behavior | Consequences / limits |
|---|---|---|
| Divine hand | Grab, carry, drop entity on valid location; camera follow | Safe drop, no clipping; record intervention; witnesses react |
| Bless / heal | Restore health or boost crop yield | Expiring modifiers; gratitude and belief depend on witnesses |
| Curse | Reduce mood, luck or productivity temporarily | Fear, resentment, changing behavior; bounded duration |
| Rain / drought | Set temporary regional weather or fertility modifier | Food supply, water, reactions; visible effects |
| Fire | Ignite eligible structure/area | Damage, evacuation, recovery; rate-limited simulation events |
| Creation | Spawn food, wood, money, citizen, simple structures | Explicit sources; placement preview and capacity constraints |
| Terrain & nature brush | Plant/remove vegetation, edit fertility, paint paths | Validate traversability; full elevation/river editing P2 |
| Personality editor | Change traits, ambition, vocation, needs | Audit prior/new values; independent future choices |
| Relationship editor | Adjust directed trust/affection/fear | Distinguish direct override from persuasion |
| Divine message | Suggest or command an existing legal action/goal | Personality, devotion, fear, risk determine response |
| Society controls | Adjust taxes, public reserves, redistribution, policy where implemented | Rule changes, not scripted outcomes |
| Prayer response | Grant/deny/ignore petition, choose relevant miracle | Track response and perceived reliability |
| Natural-language console | Translate request into bounded typed proposals | No arbitrary execution; confirm, revalidate, audit |

God power economy: default sandbox offers unlimited divine intervention subject to engine safety. Optional Faith mode (P1) makes miracles cost faith earned through worship; devotion is not identical to fear. Never block testing/debug controls behind faith. An optional cooldown can be configured separately from AI cooldown. God powers should be fun without a resource grind.

## Divine reputation and autonomy

Per citizen: belief in deity, devotion, gratitude, fear, perceived benevolence and perceived reliability. These change from witnessed events, testimony and fulfilled prayers. Example: healing a sick villager generates gratitude for the recipient and variable belief changes for witnesses; destruction may raise fear while lowering affection. People need not know that every natural event was caused by the player. A private override can be recorded for the player without becoming public knowledge.

Prayer generation: unmet need + perceived chance of help + personality + cooldown. Petitions are explicit structured records (food, healing, safety, rain, fairness), expire, and are deduplicated. A shrine gives prayer a visible location. Prayer responses are deterministic simulation actions; no LLM required.

Influence: a citizen weighs the suggestion against needs, goals, loyalties, trust, cost and risk. Command adds perceived divine pressure and may produce fear or resentment if resisted. Override bypasses consent but not engine invariants. Show whether the intervention was accepted, refused or expired and why. Use stylized feedback, not just a log line.

## P1 after core stability

Mayor elections, factions and law enforcement; rumor propagation and disputed beliefs; daily newspaper and biographies (template default, optional local reasoning); birth/aging/death and inheritance; deeper weather and seasons; faith economy; society rule sliders and clone/compare experiments; more powers and animated social interactions; ambient soundscape. Implement only a small subset during the week if core gates pass.

## P2 backlog

Multiple settlements, migration, trade routes, diplomacy and wars; cultural evolution; generations and technological progression; sophisticated terraforming, rivers, biomes; player incarnation; modding API; world comparison laboratory; a trainable divine creature/companion inspired by the concept of Black & White, with original design, learning and animations. No creature system in the week-one critical path.

## Example emergent story

Drought lowers yields; merchant Edgar hoards grain; farmer Oliver resents rising prices; Martha shares her reserves. The player blesses Martha's farm, but the wealthy merchant interprets it as a threat. Oliver asks for food at the shrine. Player suggests Edgar redistribute food; he may refuse because of ambition and poor trust. Directly distributing food satisfies hunger but alters the economy. The outcome is produced by simulation rules, not a scripted plot.

## Presets

New Beginnings (balanced), Last Harvest (food scarcity), Golden Village (resource abundance and ambition), Paradise (cooperative), Everyone for Themselves (greedy), Outsider (wealthy newcomer), Tyrant (unpopular leader, P1), Merchant's Paradise (market rules, P1), Chaos Theory (random traits and disasters). Provide at least balanced/scarcity/cooperative presets in MVP.
