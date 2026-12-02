import type { PresetId, Trait, Good } from '@genesis/contracts';

export interface PresetDefinition {
  id: PresetId;
  label: string;
  description: string;
  startingInventory: Record<Good, number>;
  startingMarketFood: number;
  startingMarketCash: number;
  startingTreasury: number;
  citizenMoneyMin: number;
  citizenMoneyMax: number;
  fertilityMultiplier: number;
  traitBias: Partial<Record<Trait, number>>;
  foodPriceMultiplier: number;
  /** Extra starting structures keyed by building type. */
  extraStructures?: Array<{ type: 'farm' | 'house' | 'storehouse'; count: number }>;
}

export const PRESETS: Record<PresetId, PresetDefinition> = {
  'new-beginnings': {
    id: 'new-beginnings',
    label: 'New Beginnings',
    description: 'A balanced valley with enough food, wood and coin to find its feet.',
    startingInventory: { food: 4, wood: 6, stone: 4, tools: 0 },
    startingMarketFood: 120,
    startingMarketCash: 5000,
    startingTreasury: 1200,
    citizenMoneyMin: 40,
    citizenMoneyMax: 120,
    fertilityMultiplier: 1,
    traitBias: {},
    foodPriceMultiplier: 1
  },
  'last-harvest': {
    id: 'last-harvest',
    label: 'Last Harvest',
    description: 'Poor soil and thin reserves. Every failed harvest is felt at the market.',
    startingInventory: { food: 1, wood: 3, stone: 2, tools: 0 },
    startingMarketFood: 40,
    startingMarketCash: 2200,
    startingTreasury: 400,
    citizenMoneyMin: 15,
    citizenMoneyMax: 60,
    fertilityMultiplier: 0.55,
    traitBias: { greed: 10, empathy: -5 },
    foodPriceMultiplier: 1.5
  },
  'golden-village': {
    id: 'golden-village',
    label: 'Golden Village',
    description: 'Rich soil, full storehouses and ambitious people with plans of their own.',
    startingInventory: { food: 8, wood: 12, stone: 8, tools: 2 },
    startingMarketFood: 260,
    startingMarketCash: 9000,
    startingTreasury: 3000,
    citizenMoneyMin: 80,
    citizenMoneyMax: 260,
    fertilityMultiplier: 1.35,
    traitBias: { ambition: 15, diligence: 10 },
    foodPriceMultiplier: 0.9,
    extraStructures: [{ type: 'storehouse', count: 1 }]
  },
  paradise: {
    id: 'paradise',
    label: 'Paradise',
    description: 'A cooperative community where generosity is the everyday norm.',
    startingInventory: { food: 8, wood: 10, stone: 6, tools: 1 },
    startingMarketFood: 200,
    startingMarketCash: 6000,
    startingTreasury: 2000,
    citizenMoneyMin: 60,
    citizenMoneyMax: 160,
    fertilityMultiplier: 1.25,
    traitBias: { empathy: 25, honesty: 15, greed: -15, aggression: -15 },
    foodPriceMultiplier: 0.95
  },
  'everyone-for-themselves': {
    id: 'everyone-for-themselves',
    label: 'Everyone for Themselves',
    description: 'Greed, ambition and thin trust. Wealth accrues; resentment follows.',
    startingInventory: { food: 3, wood: 5, stone: 3, tools: 0 },
    startingMarketFood: 90,
    startingMarketCash: 4000,
    startingTreasury: 800,
    citizenMoneyMin: 10,
    citizenMoneyMax: 200,
    fertilityMultiplier: 1,
    traitBias: { greed: 30, ambition: 20, empathy: -20, honesty: -10 },
    foodPriceMultiplier: 1.15
  }
};

export function getPreset(id: PresetId | string): PresetDefinition {
  return PRESETS[id as PresetId] ?? PRESETS['new-beginnings'];
}
