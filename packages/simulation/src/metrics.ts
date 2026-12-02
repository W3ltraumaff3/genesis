import type { Good, Need, StructureType, WorldState } from '@genesis/contracts';
import { GOODS, NEEDS } from '@genesis/contracts';
import { dayOfTick, hourOfTick, totalMoneyInWorld } from './stateUtils.js';

export interface WorldMetrics {
  tick: number;
  day: number;
  hour: number;
  population: number;
  structureCount: number;
  averageNeeds: Record<Need, number>;
  averageHappiness: number;
  averageBelief: number;
  averageFear: number;
  averageDevotion: number;
  totalMoney: number;
  marketCash: number;
  treasury: number;
  averageCitizenMoney: number;
  goods: Record<Good, number>;
  marketInventory: Record<Good, number>;
  marketPrices: Record<Good, number>;
  openPrayers: number;
  totalPrayersSeen: number;
  fires: number;
  weather: string;
  structuresByType: Partial<Record<StructureType, number>>;
  events: number;
  ledgerSources: Record<string, number>;
  ledgerSinks: Record<string, number>;
}

function average(values: number[]): number {
  if (values.length === 0) return 0;
  return values.reduce((sum, value) => sum + value, 0) / values.length;
}

function round(value: number): number {
  return Math.round(value * 100) / 100;
}

export function computeMetrics(state: WorldState): WorldMetrics {
  const averageNeeds = {} as Record<Need, number>;
  for (const need of NEEDS) {
    averageNeeds[need] = round(average(state.characters.map((character) => character.needs[need])));
  }
  const goods = {} as Record<Good, number>;
  for (const good of GOODS) {
    goods[good] = state.characters.reduce((sum, character) => sum + character.inventory[good], 0);
  }
  const structuresByType: Partial<Record<StructureType, number>> = {};
  for (const structure of state.structures) {
    structuresByType[structure.type] = (structuresByType[structure.type] ?? 0) + 1;
  }
  return {
    tick: state.tick,
    day: dayOfTick(state.tick),
    hour: hourOfTick(state.tick),
    population: state.characters.length,
    structureCount: state.structures.length,
    averageNeeds,
    averageHappiness: averageNeeds.happiness,
    averageBelief: round(average(state.characters.map((character) => character.divine.belief))),
    averageFear: round(average(state.characters.map((character) => character.divine.fear))),
    averageDevotion: round(average(state.characters.map((character) => character.divine.devotion))),
    totalMoney: totalMoneyInWorld(state),
    marketCash: state.market.cash,
    treasury: state.treasury.money,
    averageCitizenMoney: round(average(state.characters.map((character) => character.money))),
    goods,
    marketInventory: { ...state.market.inventory },
    marketPrices: { ...state.market.prices },
    openPrayers: state.prayers.filter((prayer) => prayer.status === 'open').length,
    totalPrayersSeen: state.prayers.length,
    fires: state.fires.length,
    weather: state.weather.kind,
    structuresByType,
    events: state.events.length,
    ledgerSources: { ...state.ledger.sources },
    ledgerSinks: { ...state.ledger.sinks }
  };
}

export function metricsToRow(metrics: WorldMetrics): Record<string, string | number> {
  return {
    day: metrics.day,
    hour: metrics.hour,
    population: metrics.population,
    hunger: metrics.averageNeeds.hunger,
    energy: metrics.averageNeeds.energy,
    health: metrics.averageNeeds.health,
    safety: metrics.averageNeeds.safety,
    happiness: metrics.averageHappiness,
    social: metrics.averageNeeds.social,
    purpose: metrics.averageNeeds.purpose,
    belief: metrics.averageBelief,
    fear: metrics.averageFear,
    food: metrics.goods.food,
    marketFood: metrics.marketInventory.food,
    foodPrice: metrics.marketPrices.food,
    wood: metrics.goods.wood,
    stone: metrics.goods.stone,
    tools: metrics.goods.tools,
    money: metrics.totalMoney,
    marketCash: metrics.marketCash,
    treasury: metrics.treasury
  };
}
