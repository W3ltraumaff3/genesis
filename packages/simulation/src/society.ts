import type { Character, WorldState } from '@genesis/contracts';
import { adjustRelationship, emitEvent } from './events.js';
import type { Rng } from './rng.js';
import { clamp } from './stateUtils.js';

export function socialize(state: WorldState, a: Character, b: Character, rng: Rng): void {
  a.needs.social = clamp(a.needs.social + 18, 0, 100);
  b.needs.social = clamp(b.needs.social + 18, 0, 100);
  a.needs.happiness = clamp(a.needs.happiness + 5, 0, 100);
  b.needs.happiness = clamp(b.needs.happiness + 5, 0, 100);
  a.needs.purpose = clamp(a.needs.purpose + 2, 0, 100);
  b.needs.purpose = clamp(b.needs.purpose + 2, 0, 100);
  adjustRelationship(a, b, {
    affection: 2 + a.traits.empathy / 50,
    trust: 1 + a.traits.honesty / 100
  });
  adjustRelationship(b, a, {
    affection: 2 + b.traits.empathy / 50,
    trust: 1 + b.traits.honesty / 100
  });
  if (rng.chance(0.18)) {
    const event = emitEvent(state, {
      type: 'social:conversation',
      message: `${a.name} and ${b.name} share a quiet conversation.`,
      participants: [a.id, b.id],
      location: a.pos,
      importance: 2,
      visibility: 'witnessed',
      payload: { subject: b.name }
    });
    if (event.importance >= 3) return;
  }
}

export function shareFood(state: WorldState, giver: Character, receiver: Character): boolean {
  if (giver.inventory.food < 1) return false;
  giver.inventory.food -= 1;
  receiver.inventory.food += 1;
  giver.needs.happiness = clamp(giver.needs.happiness + 4, 0, 100);
  giver.needs.purpose = clamp(giver.needs.purpose + 3, 0, 100);
  receiver.needs.happiness = clamp(receiver.needs.happiness + 6, 0, 100);
  adjustRelationship(receiver, giver, { affection: 8, trust: 6, respect: 4 });
  adjustRelationship(giver, receiver, { affection: 3, trust: 2 });
  const event = emitEvent(state, {
    type: 'social:shared-food',
    message: `${giver.name} shares food with ${receiver.name}.`,
    participants: [giver.id, receiver.id],
    location: giver.pos,
    importance: 3,
    visibility: 'public',
    payload: { giver: giver.name, receiver: receiver.name }
  });
  void event;
  return true;
}

export function treatPatient(state: WorldState, healer: Character, patient: Character): void {
  const before = patient.needs.health;
  patient.needs.health = clamp(patient.needs.health + 18, 0, 100);
  healer.needs.purpose = clamp(healer.needs.purpose + 6, 0, 100);
  adjustRelationship(patient, healer, { affection: 5, trust: 8, respect: 4 });
  adjustRelationship(healer, patient, { affection: 2, trust: 2 });
  if (before < 35) {
    emitEvent(state, {
      type: 'social:healed',
      message: `${healer.name} tends to ${patient.name}'s wounds.`,
      participants: [healer.id, patient.id],
      location: patient.pos,
      importance: 3,
      visibility: 'public',
      payload: { healer: healer.name, patient: patient.name }
    });
  }
}

export function societyDailyTick(state: WorldState): void {
  for (const character of state.characters) {
    for (const memory of character.memories) {
      if (state.tick - memory.tick > 1440) {
        memory.impact *= 0.97;
      }
    }
    for (const relationship of Object.values(character.relationships)) {
      relationship.fear = Math.max(0, relationship.fear - 0.25);
      relationship.resentment = Math.max(0, relationship.resentment - 0.3);
      relationship.affection = Math.max(0, relationship.affection - 0.05);
      relationship.trust = Math.max(0, relationship.trust - 0.03);
    }
    character.divine.gratitude = Math.max(0, character.divine.gratitude - 0.8);
    character.divine.fear = Math.max(0, character.divine.fear - 0.5);
    if (character.plan && character.plan.expiresTick <= state.tick) {
      character.plan = null;
    }
  }
}
