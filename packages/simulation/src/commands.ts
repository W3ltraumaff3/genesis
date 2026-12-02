import type {
  Command,
  CommandIssue,
  CommandPreview,
  GameEvent,
  Position,
  Structure,
  TerrainKind,
  WorldState
} from '@genesis/contracts';
import { MAX_CITIZENS, TICKS_PER_DAY, TICKS_PER_HOUR } from '@genesis/contracts';
import { STRUCTURE_DEFINITIONS } from '@genesis/content';
import { createCharacter } from './characterFactory.js';
import { emitEvent, rememberEvent } from './events.js';
import { reactToMiracle, respondToPrayer } from './divinity.js';
import { igniteTile } from './environment.js';
import { Rng } from './rng.js';
import { clamp, findWalkableNear, isPassable, structureAccessPoint, tileAt } from './stateUtils.js';
import { placeStructureAt } from './worldgen.js';

export interface ApplyResult {
  ok: boolean;
  state: WorldState;
  issues: CommandIssue[];
  events: GameEvent[];
  message: string;
}

function issue(index: number, command: Command, code: string, message: string): CommandIssue {
  return { commandId: command.commandId, index, code, message: message.slice(0, 200) };
}

function inBounds(state: WorldState, pos: Position): boolean {
  return pos.x >= 0 && pos.y >= 0 && pos.x < state.width && pos.y < state.height;
}

function canWalk(state: WorldState, pos: Position): boolean {
  return inBounds(state, pos) && isPassable(state, pos.x, pos.y);
}

function charactersInArea(
  state: WorldState,
  x: number,
  y: number,
  w: number,
  h: number
): boolean {
  return state.characters.some(
    (character) =>
      character.pos.x >= x &&
      character.pos.x < x + w &&
      character.pos.y >= y &&
      character.pos.y < y + h
  );
}

function footprintTiles(structure: Structure): Position[] {
  const tiles: Position[] = [];
  for (let dy = 0; dy < structure.h; dy += 1) {
    for (let dx = 0; dx < structure.w; dx += 1) {
      tiles.push({ x: structure.x + dx, y: structure.y + dy });
    }
  }
  return tiles;
}

function assignHome(state: WorldState, characterId: string): string | null {
  const houses = state.structures.filter((structure) => structure.type === 'house');
  if (houses.length === 0) return null;
  const counts = new Map<string, number>();
  for (const character of state.characters) {
    if (character.homeId) counts.set(character.homeId, (counts.get(character.homeId) ?? 0) + 1);
  }
  houses.sort(
    (a, b) => (counts.get(a.id) ?? 0) - (counts.get(b.id) ?? 0) || (a.id < b.id ? -1 : 1)
  );
  const home = houses[0];
  const character = state.characters.find((candidate) => candidate.id === characterId);
  if (character) character.homeId = home.id;
  return home.id;
}

function assignWorkplaceFor(state: WorldState, characterId: string): string | null {
  const character = state.characters.find((candidate) => candidate.id === characterId);
  if (!character) return null;
  if (character.profession === 'child') return null;
  const counts = new Map<string, number>();
  for (const candidate of state.characters) {
    if (candidate.workplaceId) {
      counts.set(candidate.workplaceId, (counts.get(candidate.workplaceId) ?? 0) + 1);
    }
  }
  const candidates = state.structures
    .filter((structure) => STRUCTURE_DEFINITIONS[structure.type].workplaces.includes(character.profession))
    .filter(
      (structure) =>
        (counts.get(structure.id) ?? 0) < STRUCTURE_DEFINITIONS[structure.type].maxWorkers
    )
    .sort(
      (a, b) =>
        (counts.get(a.id) ?? 0) - (counts.get(b.id) ?? 0) || (a.id < b.id ? -1 : 1)
    );
  const workplace = candidates[0] ?? null;
  character.workplaceId = workplace?.id ?? null;
  return character.workplaceId;
}

function emitHiddenEdit(
  state: WorldState,
  command: Command,
  type: string,
  message: string,
  payload: Record<string, string | number | boolean | null>
): GameEvent {
  return emitEvent(state, {
    type,
    message,
    importance: 2,
    visibility: 'hidden',
    payload: { ...payload, commandId: command.commandId }
  });
}

function applyMoveEntity(
  state: WorldState,
  command: Extract<Command, { type: 'moveEntity' }>,
  index: number,
  rng: Rng
): CommandIssue | null {
  if (!inBounds(state, command.to)) {
    return issue(index, command, 'out-of-bounds', 'Destination is outside the world.');
  }
  if (command.entityKind === 'character') {
    const character = state.characters.find((candidate) => candidate.id === command.entityId);
    if (!character) {
      return issue(index, command, 'missing-character', 'That person does not exist.');
    }
    if (!canWalk(state, command.to)) {
      return issue(index, command, 'invalid-drop', 'A person cannot be dropped there.');
    }
    character.pos = { ...command.to };
    character.prevPos = { ...command.to };
    character.action = null;
    character.nextDecisionTick = state.tick + 2;
    const event = emitEvent(state, {
      type: 'divine:hand-move',
      message: `A divine hand lifts ${character.name} across the village.`,
      participants: [character.id],
      location: character.pos,
      importance: 3,
      visibility: 'public',
      payload: { commandId: command.commandId }
    });
    rememberEvent(state, event, character, 10, 'direct');
    reactToMiracle(state, event, 'awe', 25, 10);
    void rng;
    return null;
  }

  const structure = state.structures.find((candidate) => candidate.id === command.entityId);
  if (!structure) {
    return issue(index, command, 'missing-structure', 'That building does not exist.');
  }
  const definition = STRUCTURE_DEFINITIONS[structure.type];
  const newTiles: Position[] = [];
  for (let dy = 0; dy < structure.h; dy += 1) {
    for (let dx = 0; dx < structure.w; dx += 1) {
      newTiles.push({ x: command.to.x + dx, y: command.to.y + dy });
    }
  }
  for (const tilePos of newTiles) {
    if (!inBounds(state, tilePos)) {
      return issue(index, command, 'out-of-bounds', 'The building would leave the world.');
    }
    const tile = tileAt(state, tilePos.x, tilePos.y);
    if (!tile || tile.kind === 'water' || tile.kind === 'rock') {
      return issue(index, command, 'invalid-drop', 'The building cannot stand there.');
    }
    if (tile.structureId && tile.structureId !== structure.id) {
      return issue(index, command, 'occupied', 'Another building occupies that land.');
    }
  }
  if (charactersInArea(state, command.to.x, command.to.y, structure.w, structure.h)) {
    return issue(index, command, 'occupied-by-people', 'People are standing in the way.');
  }
  for (const tilePos of footprintTiles(structure)) {
    const tile = tileAt(state, tilePos.x, tilePos.y);
    if (!tile || tile.structureId !== structure.id) continue;
    tile.structureId = null;
    tile.passable = true;
    if (structure.type === 'farm') tile.kind = 'grass';
  }
  structure.x = command.to.x;
  structure.y = command.to.y;
  for (const tilePos of newTiles) {
    const tile = tileAt(state, tilePos.x, tilePos.y);
    if (!tile) continue;
    tile.structureId = structure.id;
    tile.passable = definition.passable;
    if (definition.passable) {
      tile.kind = 'farm';
      tile.fertility = Math.max(tile.fertility, 70);
    }
  }
  state.terrainVersion += 1;
  const event = emitEvent(state, {
    type: 'divine:hand-move',
    message: `A divine hand relocates the ${structure.name.toLowerCase()}.`,
    location: command.to,
    importance: 4,
    visibility: 'public',
    payload: { structureId: structure.id, commandId: command.commandId }
  });
  reactToMiracle(state, event, 'awe', 40, 16);
  return null;
}

function applySpawnResource(
  state: WorldState,
  command: Extract<Command, { type: 'spawnResource' }>,
  index: number
): CommandIssue | null {
  if (!inBounds(state, command.at)) {
    return issue(index, command, 'out-of-bounds', 'The gift would fall outside the world.');
  }
  state.market.inventory[command.good] += command.amount;
  const key = `divine:${command.good}`;
  state.ledger.sources[key] = (state.ledger.sources[key] ?? 0) + command.amount;
  const event = emitEvent(state, {
    type: 'divine:created-resource',
    message: `The heavens provide ${command.amount} ${command.good}.`,
    location: command.at,
    importance: 3,
    visibility: 'public',
    payload: { good: command.good, amount: command.amount, commandId: command.commandId }
  });
  reactToMiracle(state, event, 'benevolent', 25, 12);
  return null;
}

function applySpawnCitizen(
  state: WorldState,
  command: Extract<Command, { type: 'spawnCitizen' }>,
  index: number,
  rng: Rng
): CommandIssue | null {
  if (state.characters.length >= MAX_CITIZENS) {
    return issue(index, command, 'population-cap', 'The world cannot hold another soul.');
  }
  if (!inBounds(state, command.at)) {
    return issue(index, command, 'out-of-bounds', 'The new soul would appear outside the world.');
  }
  if (!canWalk(state, command.at)) {
    return issue(index, command, 'invalid-drop', 'A new soul cannot appear there.');
  }
  const character = createCharacter(state, rng, {
    pos: command.at,
    name: command.name,
    profession: command.profession,
    moneyRange: [30, 60]
  });
  state.characters.push(character);
  const divineMoney = state.ledger.sources['divine:money'] ?? 0;
  state.ledger.sources['divine:money'] = divineMoney + character.money;
  for (const good of ['food', 'wood', 'stone', 'tools'] as const) {
    const amount = character.inventory[good];
    if (amount <= 0) continue;
    const key = `divine:${good}`;
    state.ledger.sources[key] = (state.ledger.sources[key] ?? 0) + amount;
  }
  assignHome(state, character.id);
  assignWorkplaceFor(state, character.id);
  const event = emitEvent(state, {
    type: 'divine:created-citizen',
    message: `${character.name} appears in a shimmer of light.`,
    participants: [character.id],
    location: character.pos,
    importance: 4,
    visibility: 'public',
    payload: { commandId: command.commandId, profession: character.profession }
  });
  rememberEvent(state, event, character, 30, 'direct');
  reactToMiracle(state, event, 'awe', 45, 14, character.id);
  return null;
}

function applyPlaceStructure(
  state: WorldState,
  command: Extract<Command, { type: 'placeStructure' }>,
  index: number
): CommandIssue | null {
  if (!inBounds(state, command.at)) {
    return issue(index, command, 'out-of-bounds', 'The site is outside the world.');
  }
  const definition = STRUCTURE_DEFINITIONS[command.structureType];
  if (charactersInArea(state, command.at.x, command.at.y, definition.w, definition.h)) {
    return issue(index, command, 'occupied-by-people', 'People are standing in the way.');
  }
  const structure = placeStructureAt(state, command.structureType, command.at.x, command.at.y);
  if (!structure) {
    return issue(
      index,
      command,
      'invalid-site',
      'The building does not fit there (water, rock, road or another building).'
    );
  }
  const event = emitEvent(state, {
    type: 'divine:placed-structure',
    message: `A new ${structure.name.toLowerCase()} rises from the earth.`,
    location: command.at,
    importance: 3,
    visibility: 'public',
    payload: {
      structureId: structure.id,
      structureType: structure.type,
      commandId: command.commandId
    }
  });
  reactToMiracle(state, event, 'awe', 30, 14);
  return null;
}

function paintedTile(
  state: WorldState,
  pos: Position,
  kind: TerrainKind
): boolean {
  const tile = tileAt(state, pos.x, pos.y);
  if (!tile || tile.kind === 'water' || tile.structureId) return false;
  tile.kind = kind;
  tile.passable = kind !== 'rock';
  if (kind === 'road') {
    tile.height = 0.42;
    tile.fertility = 0;
  } else if (kind === 'forest') {
    tile.fertility = Math.max(tile.fertility, 65);
  } else if (kind === 'farm') {
    tile.fertility = Math.max(tile.fertility, 60);
  } else if (kind === 'rock') {
    tile.fertility = 0;
  }
  return true;
}

function forTilesInRadius(
  state: WorldState,
  center: Position,
  radius: number,
  callback: (pos: Position) => boolean
): number {
  let changed = 0;
  for (let dy = -radius; dy <= radius; dy += 1) {
    for (let dx = -radius; dx <= radius; dx += 1) {
      if (dx * dx + dy * dy > radius * radius) continue;
      const pos = { x: center.x + dx, y: center.y + dy };
      if (!inBounds(state, pos)) continue;
      if (callback(pos)) changed += 1;
    }
  }
  return changed;
}

function applyPaintTerrain(
  state: WorldState,
  command: Extract<Command, { type: 'paintTerrain' }>,
  index: number
): CommandIssue | null {
  if (!inBounds(state, command.at)) {
    return issue(index, command, 'out-of-bounds', 'The brush is outside the world.');
  }
  const changed = forTilesInRadius(state, command.at, command.radius, (pos) =>
    paintedTile(state, pos, command.terrainKind)
  );
  if (changed === 0) {
    return issue(index, command, 'no-tiles', 'No eligible land under the brush.');
  }
  state.terrainVersion += 1;
  emitEvent(state, {
    type: 'divine:painted-terrain',
    message: `The land shifts to ${command.terrainKind} beneath the divine brush.`,
    location: command.at,
    importance: 2,
    visibility: 'public',
    payload: { changed, kind: command.terrainKind, commandId: command.commandId }
  });
  return null;
}

function applyPaintFertility(
  state: WorldState,
  command: Extract<Command, { type: 'paintFertility' }>,
  index: number
): CommandIssue | null {
  if (!inBounds(state, command.at)) {
    return issue(index, command, 'out-of-bounds', 'The brush is outside the world.');
  }
  let changed = 0;
  forTilesInRadius(state, command.at, command.radius, (pos) => {
    const tile = tileAt(state, pos.x, pos.y);
    if (!tile || tile.kind === 'water' || tile.kind === 'road') return false;
    tile.fertility = command.fertility;
    changed += 1;
    return false;
  });
  if (changed === 0) {
    return issue(index, command, 'no-tiles', 'No soil under the brush.');
  }
  state.terrainVersion += 1;
  emitEvent(state, {
    type: 'divine:painted-fertility',
    message: `The soil grows ${command.fertility >= 70 ? 'rich' : command.fertility <= 30 ? 'barren' : 'changed'}.`,
    location: command.at,
    importance: 2,
    visibility: 'public',
    payload: { changed, fertility: command.fertility, commandId: command.commandId }
  });
  return null;
}

function applyWeather(
  state: WorldState,
  command: Extract<Command, { type: 'setWeather' }>,
  index: number
): CommandIssue | null {
  if (command.durationMinutes < 1) {
    return issue(index, command, 'invalid-duration', 'Weather needs a duration.');
  }
  state.weather = {
    kind: command.weatherKind,
    untilTick: state.tick + command.durationMinutes,
    intensity: command.weatherKind === 'clear' ? 0.3 : 0.75
  };
  const event = emitEvent(state, {
    type: 'divine:weather',
    message:
      command.weatherKind === 'rain'
        ? 'Rain answers the divine will.'
        : command.weatherKind === 'drought'
          ? 'A dry wind withers the fields.'
          : 'The weather settles.',
    importance: 3,
    visibility: 'public',
    payload: { kind: command.weatherKind, commandId: command.commandId }
  });
  reactToMiracle(
    state,
    event,
    command.weatherKind === 'drought' ? 'fearful' : 'benevolent',
    35,
    20
  );
  return null;
}

function applyBless(
  state: WorldState,
  command: Extract<Command, { type: 'bless' }>,
  index: number
): CommandIssue | null {
  const target = state.characters.find((character) => character.id === command.targetId);
  if (!target) return issue(index, command, 'missing-character', 'That person does not exist.');
  let message = '';
  if (command.blessing === 'heal') {
    target.needs.health = clamp(target.needs.health + 45, 0, 100);
    state.effects.push({
      id: `effect_${state.nextEffectSeq}`,
      kind: 'blessing',
      modifier: 'health',
      magnitude: 30,
      targetId: target.id,
      targetPos: null,
      untilTick: state.tick + TICKS_PER_DAY,
      grantedByPrayerId: null
    });
    state.nextEffectSeq += 1;
    message = `${target.name} is bathed in healing light.`;
  } else if (command.blessing === 'mood') {
    target.needs.happiness = clamp(target.needs.happiness + 25, 0, 100);
    state.effects.push({
      id: `effect_${state.nextEffectSeq}`,
      kind: 'blessing',
      modifier: 'mood',
      magnitude: 30,
      targetId: target.id,
      targetPos: null,
      untilTick: state.tick + TICKS_PER_DAY,
      grantedByPrayerId: null
    });
    state.nextEffectSeq += 1;
    message = `${target.name} feels a warm, steady presence.`;
  } else {
    const farm =
      state.structures.find((structure) => structure.id === target.workplaceId && structure.type === 'farm') ??
      state.structures
        .filter((structure) => structure.type === 'farm')
        .sort((a, b) => {
          const da = Math.abs(a.x - target.pos.x) + Math.abs(a.y - target.pos.y);
          const db = Math.abs(b.x - target.pos.x) + Math.abs(b.y - target.pos.y);
          return da - db || (a.id < b.id ? -1 : 1);
        })[0];
    if (!farm) return issue(index, command, 'no-farm', 'There is no field to bless nearby.');
    state.effects.push({
      id: `effect_${state.nextEffectSeq}`,
      kind: 'blessing',
      modifier: 'yield',
      magnitude: 35,
      targetId: target.id,
      targetPos: { x: farm.x, y: farm.y },
      untilTick: state.tick + TICKS_PER_DAY * 2,
      grantedByPrayerId: null
    });
    state.nextEffectSeq += 1;
    message = `${target.name}'s fields promise a generous harvest.`;
  }
  const event = emitEvent(state, {
    type: 'divine:blessing',
    message,
    participants: [target.id],
    location: target.pos,
    importance: 4,
    visibility: 'public',
    payload: { blessing: command.blessing, commandId: command.commandId }
  });
  reactToMiracle(state, event, 'benevolent', 50, 14, target.id);
  return null;
}

function applyCurse(
  state: WorldState,
  command: Extract<Command, { type: 'curse' }>,
  index: number
): CommandIssue | null {
  const target = state.characters.find((character) => character.id === command.targetId);
  if (!target) return issue(index, command, 'missing-character', 'That person does not exist.');
  state.effects.push({
    id: `effect_${state.nextEffectSeq}`,
    kind: 'curse',
    modifier: command.curse,
    magnitude: 30,
    targetId: target.id,
    targetPos: null,
    untilTick: state.tick + command.durationMinutes,
    grantedByPrayerId: null
  });
  state.nextEffectSeq += 1;
  if (command.curse === 'mood') {
    target.needs.happiness = clamp(target.needs.happiness - 18, 0, 100);
  }
  const event = emitEvent(state, {
    type: 'divine:curse',
    message: `${target.name} is touched by a shadow${command.curse === 'mood' ? ' of despair' : ''}.`,
    participants: [target.id],
    location: target.pos,
    importance: 4,
    visibility: 'public',
    payload: { curse: command.curse, durationMinutes: command.durationMinutes, commandId: command.commandId }
  });
  reactToMiracle(state, event, 'fearful', 55, 14, target.id);
  return null;
}

function applySetTrait(
  state: WorldState,
  command: Extract<Command, { type: 'setTrait' }>,
  index: number
): CommandIssue | null {
  const target = state.characters.find((character) => character.id === command.targetId);
  if (!target) return issue(index, command, 'missing-character', 'That person does not exist.');
  const prior = target.traits[command.trait];
  target.traits[command.trait] = command.value;
  emitHiddenEdit(state, command, 'divine:edited-trait', `An unseen hand reshapes ${target.name}'s ${command.trait}.`, {
    targetId: target.id,
    trait: command.trait,
    prior,
    value: command.value
  });
  return null;
}

function applySetRelationship(
  state: WorldState,
  command: Extract<Command, { type: 'setRelationship' }>,
  index: number
): CommandIssue | null {
  const from = state.characters.find((character) => character.id === command.fromId);
  const to = state.characters.find((character) => character.id === command.toId);
  if (!from || !to) return issue(index, command, 'missing-character', 'One of those people does not exist.');
  if (from.id === to.id) return issue(index, command, 'self-relationship', 'A person cannot relate to themselves.');
  const relationship = from.relationships[to.id] ?? {
    affection: 0,
    trust: 0,
    respect: 0,
    fear: 0,
    resentment: 0
  };
  const prior = relationship[command.dimension];
  relationship[command.dimension] = command.value;
  from.relationships[to.id] = relationship;
  emitHiddenEdit(
    state,
    command,
    'divine:edited-relationship',
    `An unseen hand changes how ${from.name} feels toward ${to.name}.`,
    {
      fromId: from.id,
      toId: to.id,
      dimension: command.dimension,
      prior,
      value: command.value
    }
  );
  return null;
}

function applySetProfession(
  state: WorldState,
  command: Extract<Command, { type: 'setProfession' }>,
  index: number
): CommandIssue | null {
  const target = state.characters.find((character) => character.id === command.targetId);
  if (!target) return issue(index, command, 'missing-character', 'That person does not exist.');
  const prior = target.profession;
  target.profession = command.profession;
  target.workplaceId = null;
  assignWorkplaceFor(state, target.id);
  emitHiddenEdit(state, command, 'divine:edited-profession', `${target.name} takes up a new calling.`, {
    targetId: target.id,
    prior,
    value: command.profession
  });
  return null;
}

function applyGiveItem(
  state: WorldState,
  command: Extract<Command, { type: 'giveItem' }>,
  index: number
): CommandIssue | null {
  const target = state.characters.find((character) => character.id === command.targetId);
  if (!target) return issue(index, command, 'missing-character', 'That person does not exist.');
  target.inventory[command.good] += command.amount;
  const key = `divine:${command.good}`;
  state.ledger.sources[key] = (state.ledger.sources[key] ?? 0) + command.amount;
  emitHiddenEdit(state, command, 'divine:gifted-item', `${target.name} finds a gift.`, {
    targetId: target.id,
    good: command.good,
    amount: command.amount
  });
  return null;
}

function applyStartFire(
  state: WorldState,
  command: Extract<Command, { type: 'startFire' }>,
  index: number
): CommandIssue | null {
  if (!inBounds(state, command.at)) {
    return issue(index, command, 'out-of-bounds', 'The flame is outside the world.');
  }
  let ignited = 0;
  forTilesInRadius(state, command.at, command.radius, (pos) => {
    if (igniteTile(state, pos.x, pos.y)) {
      ignited += 1;
      return true;
    }
    return false;
  });
  if (ignited === 0) {
    return issue(index, command, 'not-flammable', 'Nothing flammable is under the flame.');
  }
  const event = emitEvent(state, {
    type: 'divine:fire',
    message: `Divine fire ignites ${ignited} spot${ignited === 1 ? '' : 's'} in the village.`,
    location: command.at,
    importance: 4,
    visibility: 'public',
    payload: { ignited, commandId: command.commandId }
  });
  reactToMiracle(state, event, 'fearful', 70, 20);
  return null;
}

function applySuggestion(
  state: WorldState,
  command: Extract<Command, { type: 'suggestGoal' | 'divineCommand' }>,
  index: number
): CommandIssue | null {
  const target = state.characters.find((character) => character.id === command.targetId);
  if (!target) return issue(index, command, 'missing-character', 'That person does not exist.');
  target.pendingSuggestion = {
    goal: command.goal,
    mode: command.type === 'divineCommand' ? 'command' : 'influence',
    issuedBy: 'player',
    issuedTick: state.tick
  };
  emitEvent(state, {
    type: command.type === 'divineCommand' ? 'divine:command' : 'divine:suggestion',
    message:
      command.type === 'divineCommand'
        ? `${target.name} feels a heavy divine command: ${command.goal}.`
        : `${target.name} senses a gentle divine suggestion: ${command.goal}.`,
    participants: [target.id],
    location: target.pos,
    importance: 3,
    visibility: 'witnessed',
    payload: { goal: command.goal, mode: target.pendingSuggestion.mode, commandId: command.commandId }
  });
  return null;
}

function applyRespondPrayer(
  state: WorldState,
  command: Extract<Command, { type: 'respondPrayer' }>,
  index: number,
  rng: Rng
): CommandIssue | null {
  const prayer = state.prayers.find((candidate) => candidate.id === command.prayerId);
  if (!prayer) return issue(index, command, 'missing-prayer', 'That prayer does not exist.');
  if (prayer.status !== 'open') return issue(index, command, 'prayer-closed', 'That prayer is no longer open.');
  const result = respondToPrayer(state, prayer, command.response, rng);
  if (!result.event && command.response === 'grant') {
    return issue(index, command, 'prayer-failed', result.message);
  }
  return null;
}

function applySetPlan(
  state: WorldState,
  command: Extract<Command, { type: 'setPlan' }>,
  index: number
): CommandIssue | null {
  const target = state.characters.find((character) => character.id === command.targetId);
  if (!target) return issue(index, command, 'missing-character', 'That person does not exist.');
  target.plan = {
    goal: command.goal,
    weight: command.weight,
    createdTick: state.tick,
    expiresTick: state.tick + command.durationDays * TICKS_PER_DAY,
    source: command.source === 'ai' ? 'ai' : 'player',
    rationale: command.rationale
  };
  emitEvent(state, {
    type: command.source === 'ai' ? 'ai:strategy' : 'divine:plan',
    message:
      command.source === 'ai'
        ? `${target.name} settles on a new strategy: ${command.goal}.`
        : `${target.name} receives a new intention: ${command.goal}.`,
    participants: [target.id],
    location: target.pos,
    importance: 2,
    visibility: 'hidden',
    payload: {
      goal: command.goal,
      weight: command.weight,
      rationale: command.rationale,
      commandId: command.commandId
    }
  });
  return null;
}

function applySetPolicy(
  state: WorldState,
  command: Extract<Command, { type: 'setPolicy' }>,
  index: number
): CommandIssue | null {  if (command.taxRatePercent === undefined && command.publicFoodReserve === undefined) {
    return issue(index, command, 'empty-policy', 'Choose at least one policy setting.');
  }
  if (command.taxRatePercent !== undefined) state.policy.taxRatePercent = command.taxRatePercent;
  if (command.publicFoodReserve !== undefined) state.policy.publicFoodReserve = command.publicFoodReserve;
  emitEvent(state, {
    type: 'policy:changed',
    message: `The village charter changes (tax ${state.policy.taxRatePercent}%).`,
    importance: 2,
    visibility: 'public',
    payload: { taxRatePercent: state.policy.taxRatePercent, commandId: command.commandId }
  });
  return null;
}

function applyOne(
  state: WorldState,
  command: Command,
  index: number,
  rng: Rng
): CommandIssue | null {
  switch (command.type) {
    case 'moveEntity':
      return applyMoveEntity(state, command, index, rng);
    case 'spawnResource':
      return applySpawnResource(state, command, index);
    case 'spawnCitizen':
      return applySpawnCitizen(state, command, index, rng);
    case 'placeStructure':
      return applyPlaceStructure(state, command, index);
    case 'paintTerrain':
      return applyPaintTerrain(state, command, index);
    case 'paintFertility':
      return applyPaintFertility(state, command, index);
    case 'setWeather':
      return applyWeather(state, command, index);
    case 'bless':
      return applyBless(state, command, index);
    case 'curse':
      return applyCurse(state, command, index);
    case 'setTrait':
      return applySetTrait(state, command, index);
    case 'setRelationship':
      return applySetRelationship(state, command, index);
    case 'setProfession':
      return applySetProfession(state, command, index);
    case 'giveItem':
      return applyGiveItem(state, command, index);
    case 'startFire':
      return applyStartFire(state, command, index);
    case 'suggestGoal':
    case 'divineCommand':
      return applySuggestion(state, command, index);
    case 'respondPrayer':
      return applyRespondPrayer(state, command, index, rng);
    case 'setPolicy':
      return applySetPolicy(state, command, index);
    case 'setPlan':
      return applySetPlan(state, command, index);
    default:
      return issue(index, command, 'unknown-command', 'Unknown command type.');
  }
}

/**
 * Validate and apply a batch atomically. On any failure the original state is
 * returned untouched. On success a new state is returned with a higher revision.
 */
export function applyCommands(original: WorldState, commands: Command[]): ApplyResult {
  if (commands.length === 0) {
    return { ok: false, state: original, issues: [], events: [], message: 'No commands supplied.' };
  }
  const working = structuredClone(original);
  const rng = new Rng(working.rngState);
  const firstEventId = working.nextEventId;
  for (let index = 0; index < commands.length; index += 1) {
    const problem = applyOne(working, commands[index], index, rng);
    if (problem) {
      return {
        ok: false,
        state: original,
        issues: [problem],
        events: [],
        message: problem.message
      };
    }
    working.revision += 1;
  }
  working.rngState = rng.state;
  const events = working.events.filter((event) => event.id >= firstEventId);
  return {
    ok: true,
    state: working,
    issues: [],
    events,
    message: `${commands.length} command${commands.length === 1 ? '' : 's'} applied.`
  };
}

export function previewCommands(original: WorldState, commands: Command[]): CommandPreview {
  const result = applyCommands(original, commands);
  if (!result.ok) {
    return {
      ok: false,
      revision: original.revision,
      issues: result.issues,
      affectedCharacters: 0,
      affectedStructures: 0,
      affectedTiles: 0,
      summary: result.message
    };
  }
  const charactersBefore = new Map(original.characters.map((character) => [character.id, JSON.stringify(character)]));
  let affectedCharacters = 0;
  for (const character of result.state.characters) {
    if (charactersBefore.get(character.id) !== JSON.stringify(character)) affectedCharacters += 1;
  }
  const structuresBefore = new Map(original.structures.map((structure) => [structure.id, JSON.stringify(structure)]));
  let affectedStructures = 0;
  for (const structure of result.state.structures) {
    if (structuresBefore.get(structure.id) !== JSON.stringify(structure)) affectedStructures += 1;
  }
  if (result.state.structures.length !== original.structures.length) {
    affectedStructures += Math.abs(result.state.structures.length - original.structures.length);
  }
  let affectedTiles = 0;
  for (let i = 0; i < original.terrain.length && i < result.state.terrain.length; i += 1) {
    const a = original.terrain[i];
    const b = result.state.terrain[i];
    if (
      a.kind !== b.kind ||
      a.fertility !== b.fertility ||
      a.passable !== b.passable ||
      a.structureId !== b.structureId ||
      a.height !== b.height
    ) {
      affectedTiles += 1;
    }
  }
  affectedTiles += Math.max(0, result.state.fires.length - original.fires.length);
  const types = Array.from(new Set(commands.map((command) => command.type))).join(', ');
  return {
    ok: true,
    revision: original.revision,
    issues: [],
    affectedCharacters,
    affectedStructures,
    affectedTiles,
    summary: `${types}: ${affectedCharacters} people, ${affectedStructures} buildings, ${affectedTiles} tiles.`
  };
}

/** Exposed so the server can describe a drop target before committing. */
export function isValidDropPosition(state: WorldState, pos: Position): boolean {
  return canWalk(state, pos);
}

export function nearestFreeTileNear(state: WorldState, pos: Position): Position | null {
  return findWalkableNear(state, pos, 8);
}

export function marketAccess(state: WorldState): Position | null {
  const market = state.structures.find((structure) => structure.type === 'market');
  return market ? structureAccessPoint(state, market) : null;
}

/** Kept for callers that want a tick duration for a command preview. */
export const PREVIEW_TICK_WINDOW = TICKS_PER_HOUR;
export const PREVIEW_DAY_WINDOW = TICKS_PER_DAY;
