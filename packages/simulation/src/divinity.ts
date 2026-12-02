import type { Character, GameEvent, Goal, Prayer, PrayerKind, WorldState } from '@genesis/contracts';
import { MAX_PRAYERS, TICKS_PER_DAY } from '@genesis/contracts';
import {
  addMemory,
  adjustDivine,
  emitEvent,
  rememberEvent,
  witnessesOf
} from './events.js';
import type { Rng } from './rng.js';
import { clamp, isNight, sortedCharacters } from './stateUtils.js';

export type MiracleTone = 'benevolent' | 'fearful' | 'awe';

/**
 * Apply witnessed divine reputation changes. Hidden interventions call this
 * only for the direct recipient (or not at all). Fear and devotion remain
 * independent variables.
 */
export function reactToMiracle(
  state: WorldState,
  event: GameEvent,
  tone: MiracleTone,
  magnitude: number,
  radiusTiles = 14,
  recipientId: string | null = null
): void {
  const intensity = clamp(magnitude, 0, 100);
  const witnesses = witnessesOf(state, event.location, radiusTiles);
  for (const witness of witnesses) {
    if (witness.id !== recipientId) {
      if (tone === 'benevolent') {
        adjustDivine(witness, {
          belief: 1.5 + intensity / 30,
          benevolence: 1 + intensity / 60,
          gratitude: 1 + witness.traits.empathy / 100,
          fear: -0.5
        });
      } else if (tone === 'fearful') {
        adjustDivine(witness, {
          fear: 3 + intensity / 12 - witness.traits.courage / 30,
          benevolence: -1 - intensity / 50,
          belief: 0.8
        });
      } else {
        adjustDivine(witness, {
          belief: 2 + intensity / 40,
          devotion: 1,
          fear: 1,
          benevolence: 0.5
        });
      }
    }
    rememberEvent(state, event, witness, tone === 'fearful' ? -intensity : intensity, 'witness');
  }
  if (recipientId) {
    const recipient = state.characters.find((character) => character.id === recipientId);
    if (recipient) {
      if (tone === 'benevolent') {
        adjustDivine(recipient, {
          gratitude: 15 + intensity / 5,
          belief: 5 + intensity / 20,
          devotion: 3,
          benevolence: 3,
          reliability: 2
        });
      } else if (tone === 'fearful') {
        adjustDivine(recipient, {
          fear: 12 + intensity / 8,
          benevolence: -5,
          gratitude: -5
        });
      }
      rememberEvent(state, event, recipient, tone === 'fearful' ? -intensity : intensity, 'direct');
    }
  }
}

function prayerKindFor(character: Character, state: WorldState): PrayerKind | null {
  if (character.needs.hunger < 30) return 'food';
  if (character.needs.health < 55) return 'healing';
  if (character.needs.safety < 35) return 'safety';
  if (state.weather.kind === 'drought' && character.profession === 'farmer') return 'rain';
  if (character.money < 15 && character.needs.hunger < 50) return 'fairness';
  return null;
}

const PRAYER_REASONS: Record<PrayerKind, string> = {
  food: 'My children are hungry. Please, a little bread.',
  healing: 'I am sick and afraid. Let your light find me.',
  safety: 'The fire and fear are too close. Protect us.',
  rain: 'The fields are dust. Send rain, merciful one.',
  fairness: 'Some have so much while I have nothing. See me.'
};

export function createPrayer(
  state: WorldState,
  character: Character,
  kind: PrayerKind,
  rng: Rng
): Prayer | null {
  if (state.prayers.length >= MAX_PRAYERS) {
    const resolved = state.prayers
      .filter((prayer) => prayer.status !== 'open')
      .sort((a, b) => a.createdTick - b.createdTick)[0];
    if (resolved) state.prayers.splice(state.prayers.indexOf(resolved), 1);
    else return null;
  }
  const existing = state.prayers.find(
    (prayer) =>
      prayer.characterId === character.id &&
      prayer.status === 'open' &&
      prayer.createdTick + TICKS_PER_DAY * 2 > state.tick
  );
  if (existing) return null;
  const recent = state.prayers.find(
    (prayer) => prayer.characterId === character.id && prayer.createdTick + TICKS_PER_DAY * 2 > state.tick
  );
  if (recent) return null;
  const shrine = state.structures.find((structure) => structure.type === 'shrine');
  if (!shrine) return null;
  const perceivedChance =
    0.18 +
    character.divine.belief / 320 +
    character.divine.reliability / 420 +
    (100 - character.needs.safety) / 900;
  if (!rng.chance(clamp(perceivedChance, 0.05, 0.75))) {
    // The character considered praying but did not commit this time.
    return null;
  }
  const prayer: Prayer = {
    id: `prayer_${state.nextPrayerSeq}`,
    characterId: character.id,
    kind,
    status: 'open',
    createdTick: state.tick,
    expiresTick: state.tick + TICKS_PER_DAY * 2,
    resolvedTick: null,
    reason: PRAYER_REASONS[kind]
  };
  state.nextPrayerSeq += 1;
  state.prayers.push(prayer);
  const event = emitEvent(state, {
    type: 'prayer:raised',
    message: `${character.name} prays at the shrine: ${PRAYER_REASONS[kind]}`,
    participants: [character.id],
    location: { x: shrine.x + 1, y: shrine.y + 1 },
    importance: 3,
    visibility: 'public',
    payload: { prayerId: prayer.id, kind }
  });
  addMemory(state, character, {
    event,
    subjectId: character.id,
    impact: 10,
    importance: 2,
    source: 'direct'
  });
  return prayer;
}

export function prayerTick(state: WorldState, rng: Rng): void {
  const hour = Math.floor((state.tick % TICKS_PER_DAY) / 60);
  for (const character of sortedCharacters(state)) {
    const kind = prayerKindFor(character, state);
    if (!kind) continue;
    // Prayers arise in the morning and at dusk, not every minute.
    if (hour === 8 || hour === 19) {
      createPrayer(state, character, kind, rng);
    }
  }
  for (const prayer of state.prayers) {
    if (prayer.status === 'open' && prayer.expiresTick <= state.tick) {
      prayer.status = 'expired';
      prayer.resolvedTick = state.tick;
      const character = state.characters.find((candidate) => candidate.id === prayer.characterId);
      if (character) {
        adjustDivine(character, { belief: -1, reliability: -1.5 });
        emitEvent(state, {
          type: 'prayer:expired',
          message: `${character.name}'s prayer fades unanswered.`,
          participants: [character.id],
          importance: 2,
          visibility: 'public',
          payload: { prayerId: prayer.id, kind: prayer.kind }
        });
      }
    }
  }
  // Drop very old resolved prayers so the list stays focused.
  for (let i = state.prayers.length - 1; i >= 0; i -= 1) {
    const prayer = state.prayers[i];
    if (
      prayer.status !== 'open' &&
      prayer.resolvedTick !== null &&
      prayer.resolvedTick + TICKS_PER_DAY * 2 < state.tick
    ) {
      state.prayers.splice(i, 1);
    }
  }
}

export type PrayerResponse = 'grant' | 'deny' | 'ignore';

export function respondToPrayer(
  state: WorldState,
  prayer: Prayer,
  response: PrayerResponse,
  _rng: Rng
): { event: GameEvent | null; message: string } {
  if (prayer.status !== 'open') {
    return { event: null, message: 'Prayer is no longer open.' };
  }
  const character = state.characters.find((candidate) => candidate.id === prayer.characterId);
  if (!character) {
    prayer.status = 'expired';
    prayer.resolvedTick = state.tick;
    return { event: null, message: 'The petitioner is gone.' };
  }
  const shrine = state.structures.find((structure) => structure.type === 'shrine');
  const location = shrine ? { x: shrine.x + 1, y: shrine.y + 1 } : character.pos;
  prayer.resolvedTick = state.tick;

  if (response === 'grant') {
    prayer.status = 'granted';
    switch (prayer.kind) {
      case 'food': {
        character.inventory.food += 4;
        state.market.inventory.food += 6;
        state.ledger.sources['divine:food'] = (state.ledger.sources['divine:food'] ?? 0) + 10;
        break;
      }
      case 'healing': {
        character.needs.health = clamp(character.needs.health + 40, 0, 100);
        state.effects.push({
          id: `effect_${state.nextEffectSeq}`,
          kind: 'healing',
          modifier: 'health',
          magnitude: 30,
          targetId: character.id,
          targetPos: null,
          untilTick: state.tick + TICKS_PER_DAY,
          grantedByPrayerId: prayer.id
        });
        state.nextEffectSeq += 1;
        break;
      }
      case 'rain': {
        state.weather = { kind: 'rain', untilTick: state.tick + 6 * 60, intensity: 0.7 };
        break;
      }
      case 'safety': {
        state.fires = state.fires.filter(
          (fire) => Math.hypot(fire.x - character.pos.x, fire.y - character.pos.y) > 6
        );
        state.effects = state.effects.filter(
          (effect) => !(effect.targetId === character.id && effect.kind === 'curse')
        );
        break;
      }
      case 'fairness': {
        const richest = sortedCharacters(state)
          .filter((candidate) => candidate.id !== character.id && candidate.money > character.money + 20)
          .sort((a, b) => b.money - a.money)[0];
        if (richest) {
          const transfer = clamp(Math.floor((richest.money - character.money) / 4), 1, 60);
          richest.money -= transfer;
          character.money += transfer;
          adjustDivine(richest, { benevolence: -1 });
        }
        break;
      }
    }
    adjustDivine(character, {
      gratitude: 12,
      belief: 3,
      reliability: 4,
      devotion: 2
    });
    const event = emitEvent(state, {
      type: 'prayer:granted',
      message: `The divine answers ${character.name}'s prayer for ${prayer.kind}.`,
      participants: [character.id],
      location,
      importance: 4,
      visibility: 'public',
      payload: { prayerId: prayer.id, kind: prayer.kind }
    });
    reactToMiracle(state, event, 'benevolent', 40, 12, character.id);
    return { event, message: 'The prayer is answered.' };
  }

  if (response === 'deny') {
    prayer.status = 'denied';
    adjustDivine(character, { belief: -2, reliability: -3, gratitude: -2, fear: 1 });
    const event = emitEvent(state, {
      type: 'prayer:denied',
      message: `${character.name}'s prayer goes unanswered by choice.`,
      participants: [character.id],
      location,
      importance: 3,
      visibility: 'public',
      payload: { prayerId: prayer.id, kind: prayer.kind }
    });
    return { event, message: 'The prayer is denied.' };
  }

  prayer.status = 'expired';
  adjustDivine(character, { belief: -1, reliability: -1 });
  return { event: null, message: 'The prayer is ignored.' };
}

export interface SuggestionResult {
  accepted: boolean;
  reason: string;
  event: GameEvent;
}

export function resolveSuggestion(
  state: WorldState,
  character: Character,
  goal: Goal,
  mode: 'influence' | 'command',
  rng: Rng
): SuggestionResult {
  let willingness =
    0.12 +
    character.divine.belief / 260 +
    character.divine.devotion / 320 +
    character.traits.loyalty / 600 +
    character.traits.empathy / 900 -
    character.traits.ambition / 700 -
    character.traits.aggression / 600;
  if (mode === 'command') {
    willingness += 0.12 + character.divine.fear / 420;
  }
  if (goal === 'work' && character.plan?.goal === 'work') willingness += 0.1;
  if (goal === 'pray' && character.divine.belief > 60) willingness += 0.1;
  willingness = clamp(willingness, 0.05, 0.92);
  const accepted = rng.chance(willingness);
  if (accepted) {
    character.plan = {
      goal,
      weight: mode === 'command' ? 1.7 : 1.2,
      createdTick: state.tick,
      expiresTick: state.tick + TICKS_PER_DAY * 3,
      source: 'player'
    };
    adjustDivine(character, {
      belief: 1.5,
      gratitude: mode === 'command' ? 0 : 2,
      fear: mode === 'command' ? 1 : 0
    });
  } else {
    character.plan = null;
    adjustDivine(character, {
      belief: -1,
      fear: mode === 'command' ? 4 : 1
    });
  }
  const relationship = character.relationships['divine:player'];
  if (relationship) {
    relationship.resentment = clamp(relationship.resentment + (accepted ? 0 : mode === 'command' ? 8 : 4), 0, 100);
  } else {
    character.relationships['divine:player'] = {
      affection: 0,
      trust: character.divine.belief,
      respect: character.divine.reliability,
      fear: character.divine.fear,
      resentment: accepted ? 0 : mode === 'command' ? 8 : 4
    };
  }
  const event = emitEvent(state, {
    type: accepted ? 'divine:suggestion-accepted' : 'divine:suggestion-refused',
    message: accepted
      ? `${character.name} accepts the divine ${mode} to ${goal}.`
      : `${character.name} resists the divine ${mode} to ${goal}.`,
    participants: [character.id],
    location: character.pos,
    importance: 3,
    visibility: 'witnessed',
    payload: { goal, mode, accepted, willingness: Math.round(willingness * 100) / 100 }
  });
  rememberEvent(state, event, character, accepted ? 15 : mode === 'command' ? -20 : -10, 'direct');
  return { accepted, reason: accepted ? 'accepted' : 'refused', event };
}

export function prayAction(state: WorldState, character: Character, rng: Rng): void {
  character.needs.purpose = clamp(character.needs.purpose + 16, 0, 100);
  adjustDivine(character, { belief: 0.6, devotion: 0.8 });
  if (isNight(state.tick)) {
    character.needs.energy = clamp(character.needs.energy + 2, 0, 100);
  }
  const kind = prayerKindFor(character, state);
  if (kind) createPrayer(state, character, kind, rng);
}
