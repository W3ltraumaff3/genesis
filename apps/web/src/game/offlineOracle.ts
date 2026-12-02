import type { WorldState } from '@genesis/contracts';
import { computeMetrics } from '@genesis/simulation';
import type { ChronicleResult, InnerVoiceResult, OracleResult, OracleSuggestion } from './types.js';

/** Deterministic, fully offline suggestions used by the browser build. */
export function offlineOracle(state: WorldState, focus: string): OracleResult {
  const metrics = computeMetrics(state);
  const suggestions: OracleSuggestion[] = [];
  const add = (
    title: string,
    rationale: string,
    suggestedPrompt: string,
    risk: OracleSuggestion['risk'] = 'low'
  ): void => {
    if (suggestions.length >= 3) return;
    if (suggestions.some((entry) => entry.suggestedPrompt === suggestedPrompt)) return;
    suggestions.push({ title, rationale, suggestedPrompt, risk });
  };

  if (state.weather.kind === 'drought') {
    add(
      'Break the drought',
      'The fields are baking and food prices are climbing. Six hours of rain would let the farms recover.',
      'Bring gentle rain for six hours'
    );
  }
  if (metrics.marketInventory.food < 60 || metrics.averageNeeds.hunger < 65) {
    add(
      'Fill the market',
      `The market holds ${metrics.marketInventory.food} food and average hunger is ${Math.round(metrics.averageNeeds.hunger)}. A small gift would steady the village.`,
      'Create food for the market'
    );
  }
  const sickest = [...state.characters].sort((a, b) => a.needs.health - b.needs.health)[0];
  if (sickest && sickest.needs.health < 72) {
    add(
      'Tend the weakest',
      `${sickest.name} is the least healthy villager. A witnessed healing would be remembered.`,
      `Heal ${sickest.name}`
    );
  }
  const prayer = state.prayers.find((candidate) => candidate.status === 'open');
  if (prayer) {
    const name = state.characters.find((character) => character.id === prayer.characterId)?.name;
    add(
      'Answer a prayer',
      `${name ?? 'A villager'} has an open ${prayer.kind} prayer at the shrine.`,
      prayer.kind === 'rain'
        ? 'Bring rain for the fields'
        : prayer.kind === 'food'
          ? 'Create food for the market'
          : prayer.kind === 'healing' && name
            ? `Heal ${name}`
            : 'Bring clear skies and calm'
    );
  }
  add(
    'A generous season',
    'A modest gift of wood or stone gives builders and craftsmen work without changing the balance of power.',
    metrics.goods.wood < 80 ? 'Create wood for the market' : 'Create stone for the market'
  );
  add('Clear the skies', 'Fair weather lifts mood and makes travel easier.', 'Clear the skies');
  const fillers: Array<[string, string, string]> = [
    ['Call a new soul', 'Another pair of hands can change a village’s rhythm.', 'Create a new inhabitant'],
    ['Supply the builders', 'Stone lets builders repair what time has worn down.', 'Create stone for the market'],
    [
      'Inspire a heart',
      'A divine suggestion can nudge one person toward a goal; they may still refuse.',
      `Suggest that ${state.characters[0]?.name ?? 'someone'} focus on pray`
    ]
  ];
  for (const [title, rationale, prompt] of fillers) add(title, rationale, prompt);

  return {
    ok: true,
    source: 'offline',
    suggestions: suggestions.slice(0, 3).map((suggestion) => ({
      ...suggestion,
      rationale:
        focus === 'general' ? suggestion.rationale : `${suggestion.rationale} (focus: ${focus})`
    })),
    message: 'The deterministic offline advisor suggests three possible threads.',
    focus
  };
}

export function offlineChronicle(state: WorldState): ChronicleResult {
  const events = state.events.filter((event) => event.visibility !== 'hidden').slice(-6);
  const day = Math.floor(state.tick / 1440) + 1;
  const text =
    events.length === 0
      ? `Day ${day}. The valley is quiet; only the wind moves through ${state.settlementName}.`
      : `Day ${day}. ${events.map((event) => event.message).join(' ')}`;
  return {
    ok: true,
    source: 'offline',
    text,
    evidenceIds: events.map((event) => event.id),
    message: 'Written from the public event log by the offline template.'
  };
}

export function offlineInnerVoice(state: WorldState, characterId: string): InnerVoiceResult {
  const character = state.characters.find((candidate) => candidate.id === characterId);
  if (!character) return { text: 'That person is not here.', tone: 'weary', source: 'offline' };
  if (character.needs.hunger < 30) {
    return { text: 'Bread first. Then prayers.', tone: 'weary', source: 'offline' };
  }
  if (character.needs.health < 45) {
    return { text: 'My bones ache. If the god is listening, let it be soon.', tone: 'afraid', source: 'offline' };
  }
  if (character.needs.purpose < 35) {
    return { text: 'What is all this work for, if no one remembers it?', tone: 'curious', source: 'offline' };
  }
  if (character.plan?.goal === 'trade' && character.traits.greed > 60) {
    return { text: 'There is money in this valley. I only need to be patient.', tone: 'hopeful', source: 'offline' };
  }
  return { text: 'The valley endures. Tomorrow it will ask something of me again.', tone: 'warm', source: 'offline' };
}
