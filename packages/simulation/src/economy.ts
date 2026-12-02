import type { Character, Good, Structure, WorldState } from '@genesis/contracts';
import { DEFAULT_GOOD_PRICES, TICKS_PER_DAY, TICKS_PER_HOUR } from '@genesis/contracts';
import { PRODUCTION_RATES } from '@genesis/content';
import { emitEvent } from './events.js';
import { clamp, sortedCharacters } from './stateUtils.js';

export function recordSource(state: WorldState, key: string, amount: number): void {
  state.ledger.sources[key] = (state.ledger.sources[key] ?? 0) + amount;
}

export function recordSink(state: WorldState, key: string, amount: number): void {
  state.ledger.sinks[key] = (state.ledger.sinks[key] ?? 0) + amount;
}

export function marketBuy(
  state: WorldState,
  character: Character,
  good: Good,
  requested: number
): { bought: number; spent: number } {
  const price = state.market.prices[good];
  const affordable = Math.floor(character.money / price);
  const bought = clamp(Math.min(requested, affordable, state.market.inventory[good]), 0, 10_000);
  if (bought <= 0) return { bought: 0, spent: 0 };
  const spent = bought * price;
  character.money -= spent;
  state.market.cash += spent;
  character.inventory[good] += bought;
  state.market.inventory[good] -= bought;
  return { bought, spent };
}

export function marketSell(
  state: WorldState,
  character: Character,
  good: Good,
  requested: number
): { sold: number; earned: number } {
  const price = state.market.prices[good];
  const affordable = Math.floor(state.market.cash / price);
  const sold = clamp(Math.min(requested, character.inventory[good], affordable), 0, 10_000);
  if (sold <= 0) return { sold: 0, earned: 0 };
  const earned = sold * price;
  character.money += earned;
  state.market.cash -= earned;
  character.inventory[good] -= sold;
  state.market.inventory[good] += sold;
  return { sold, earned };
}

const TARGET_STOCK: Record<Good, number> = { food: 150, wood: 90, stone: 60, tools: 18 };

export function updateMarket(state: WorldState): void {
  for (const good of Object.keys(TARGET_STOCK) as Good[]) {
    const stock = state.market.inventory[good];
    const scarcity = clamp(Math.sqrt(TARGET_STOCK[good] / Math.max(1, stock)), 0.45, 2.6);
    const target = clamp(Math.round(DEFAULT_GOOD_PRICES[good] * scarcity), 1, 300);
    state.market.prices[good] = clamp(
      Math.round(state.market.prices[good] * 0.65 + target * 0.35),
      1,
      300
    );
  }
  state.market.lastUpdateTick = state.tick;
  if (state.tick % (TICKS_PER_HOUR * 6) === 0) {
    state.market.history.push({
      tick: state.tick,
      foodPrice: state.market.prices.food,
      foodStock: state.market.inventory.food,
      cash: state.market.cash
    });
    if (state.market.history.length > 72) state.market.history.shift();
  }
}

export function workMultiplier(state: WorldState, character: Character, structure: Structure | null): number {
  let factor = 0.65 + character.traits.diligence / 260 + character.needs.energy / 500;
  for (const effect of state.effects) {
    if (effect.untilTick <= state.tick) continue;
    if (effect.targetId !== character.id) continue;
    if (effect.modifier === 'productivity') factor += effect.magnitude / 100;
    if (effect.modifier === 'yield') factor += effect.magnitude / 150;
    if (effect.kind === 'curse') factor -= effect.magnitude / 120;
    if (effect.kind === 'blessing') factor += effect.magnitude / 200;
  }
  if (state.weather.kind === 'drought') factor *= 0.55;
  if (state.weather.kind === 'rain') factor *= 1.12;
  if (structure) {
    factor *= 0.75 + structure.condition / 200;
    if (structure.type === 'farm') {
      const centerX = structure.x + Math.floor(structure.w / 2);
      const centerY = structure.y + Math.floor(structure.h / 2);
      const tile = state.terrain[centerY * state.width + centerX];
      if (tile) factor *= 0.55 + tile.fertility / 140;
    }
  }
  return clamp(factor, 0.15, 2.2);
}

/** Produce one hour of work output into the character's inventory. */
export function produceHourOfWork(
  state: WorldState,
  character: Character,
  structure: Structure | null
): { good: Good | null; amount: number } {
  const rate = PRODUCTION_RATES[character.profession];
  if (!rate.good) return { good: null, amount: 0 };
  const multiplier = workMultiplier(state, character, structure);
  let amount = Math.max(1, Math.round(rate.perWorkHour * multiplier));
  if (rate.consumes) {
    for (const [good, perUnit] of Object.entries(rate.consumes) as Array<[Good, number]>) {
      if (perUnit <= 0) continue;
      const possible = Math.floor(character.inventory[good] / perUnit);
      amount = Math.min(amount, possible);
    }
    if (amount <= 0) return { good: rate.good, amount: 0 };
    for (const [good, perUnit] of Object.entries(rate.consumes) as Array<[Good, number]>) {
      character.inventory[good] -= amount * perUnit;
      recordSink(state, `production-input:${good}`, amount * perUnit);
    }
  }
  character.inventory[rate.good] += amount;
  recordSource(state, `production:${rate.good}`, amount);
  return { good: rate.good, amount };
}

export function collectTaxes(state: WorldState): void {
  const rate = state.policy.taxRatePercent;
  if (rate <= 0) return;
  let collected = 0;
  for (const character of sortedCharacters(state)) {
    if (character.money <= 80) continue;
    const tax = Math.floor((character.money * rate) / 100);
    if (tax <= 0) continue;
    character.money -= tax;
    state.treasury.money += tax;
    state.treasury.taxesCollected += tax;
    collected += tax;
  }
  if (collected > 0) {
    emitEvent(state, {
      type: 'policy:tax',
      message: `The village collects ${collected} coins in taxes.`,
      importance: 1,
      visibility: 'public',
      payload: { collected, rate }
    });
  }
}

export function payWages(state: WorldState): void {
  let paid = 0;
  let unpaid = 0;
  for (const character of sortedCharacters(state)) {
    const rate = PRODUCTION_RATES[character.profession].wagePerWorkHour;
    if (rate <= 0) continue;
    const due = rate * 8;
    if (state.treasury.money >= due) {
      state.treasury.money -= due;
      character.money += due;
      paid += due;
    } else {
      unpaid += 1;
    }
  }
  if (unpaid > 0) {
    emitEvent(state, {
      type: 'economy:wages-unpaid',
      message: `The treasury cannot pay ${unpaid} public workers this evening.`,
      importance: 2,
      visibility: 'public',
      payload: { unpaid, paid }
    });
  }
}

export function consumeFood(state: WorldState, character: Character, amount = 1): boolean {
  if (character.inventory.food < amount) return false;
  character.inventory.food -= amount;
  recordSink(state, 'consumption:food', amount);
  return true;
}

/**
 * Travelling traders buy surplus from a cash-poor market. This is an explicit
 * money mint and goods sink, logged in the ledger rather than hidden.
 */
export function externalTradeTick(state: WorldState): void {
  if (state.market.cash >= 1200) return;
  let traded = 0;
  for (const good of Object.keys(TARGET_STOCK) as Good[]) {
    const surplus = state.market.inventory[good] - Math.floor(TARGET_STOCK[good] * 1.1);
    if (surplus <= 0) continue;
    const amount = Math.min(surplus, 30);
    const value = amount * Math.max(1, Math.round(state.market.prices[good] * 0.7));
    state.market.inventory[good] -= amount;
    state.market.cash += value;
    recordSink(state, `trade:export:${good}`, amount);
    recordSource(state, 'trade:export-money', value);
    traded += value;
  }
  if (traded > 0) {
    emitEvent(state, {
      type: 'economy:external-trade',
      message: `Travelling traders carry off surplus goods for ${traded} coins.`,
      importance: 1,
      visibility: 'public',
      payload: { traded }
    });
  }
}

export function dailyEconomyTick(state: WorldState): void {
  if (state.tick % TICKS_PER_DAY === 0) {
    collectTaxes(state);
  }
  if (state.tick % TICKS_PER_DAY === TICKS_PER_HOUR * 18) {
    payWages(state);
  }
  if (state.tick % TICKS_PER_HOUR === 0) {
    updateMarket(state);
  }
  if (state.tick % TICKS_PER_DAY === TICKS_PER_HOUR * 12) {
    externalTradeTick(state);
  }
}
