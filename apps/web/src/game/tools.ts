export type ToolId =
  | 'inspect'
  | 'hand'
  | 'spawnFood'
  | 'spawnWood'
  | 'spawnStone'
  | 'spawnCitizen'
  | 'placeHouse'
  | 'placeFarm'
  | 'placeMarket'
  | 'placeShrine'
  | 'forest'
  | 'field'
  | 'road'
  | 'fertility'
  | 'bless'
  | 'curse'
  | 'rain'
  | 'drought'
  | 'clear'
  | 'fire'
  | 'trait'
  | 'relation'
  | 'message';

export type IconName =
  | 'cursor'
  | 'hand'
  | 'food'
  | 'wood'
  | 'stone'
  | 'soul'
  | 'house'
  | 'farm'
  | 'market'
  | 'shrine'
  | 'tree'
  | 'road'
  | 'fertility'
  | 'bless'
  | 'curse'
  | 'rain'
  | 'drought'
  | 'sun'
  | 'fire'
  | 'mind'
  | 'heart'
  | 'message'
  | 'prayer'
  | 'settings'
  | 'save'
  | 'help'
  | 'pause'
  | 'play'
  | 'speed'
  | 'close'
  | 'trash'
  | 'check'
  | 'warning'
  | 'spark'
  | 'chevron';

export type ToolGroup = 'hand' | 'creation' | 'nature' | 'miracles' | 'mind';

export interface ToolDefinition {
  id: ToolId;
  label: string;
  group: ToolGroup;
  icon: IconName;
  description: string;
  radius?: number;
  requiresCharacter?: boolean;
  destructive?: boolean;
}

export const TOOL_GROUP_LABELS: Record<ToolGroup, string> = {
  hand: 'Hand',
  creation: 'Creation',
  nature: 'Nature',
  miracles: 'Miracles',
  mind: 'Mind'
};

export const TOOLS: Record<ToolId, ToolDefinition> = {
  inspect: {
    id: 'inspect',
    label: 'Observe',
    group: 'hand',
    icon: 'cursor',
    description: 'Select a person or building to inspect their needs, reasons and history.'
  },
  hand: {
    id: 'hand',
    label: 'Divine Hand',
    group: 'hand',
    icon: 'hand',
    description: 'Lift a person or building, then click a valid place to set it down.'
  },
  spawnFood: {
    id: 'spawnFood',
    label: 'Bread',
    group: 'creation',
    icon: 'food',
    description: 'Create 40 food in the market. Witnesses see a small miracle.',
    radius: 0
  },
  spawnWood: {
    id: 'spawnWood',
    label: 'Timber',
    group: 'creation',
    icon: 'wood',
    description: 'Create 40 wood in the market.',
    radius: 0
  },
  spawnStone: {
    id: 'spawnStone',
    label: 'Stone',
    group: 'creation',
    icon: 'stone',
    description: 'Create 40 stone in the market.',
    radius: 0
  },
  spawnCitizen: {
    id: 'spawnCitizen',
    label: 'New Soul',
    group: 'creation',
    icon: 'soul',
    description: 'Call a new inhabitant into the village on a walkable tile.',
    radius: 0
  },
  placeHouse: {
    id: 'placeHouse',
    label: 'Cottage',
    group: 'creation',
    icon: 'house',
    description: 'Place a small cottage on clear, flat land.',
    radius: 0
  },
  placeFarm: {
    id: 'placeFarm',
    label: 'Field',
    group: 'creation',
    icon: 'farm',
    description: 'Place a farm field. Farmers work it for food.',
    radius: 0
  },
  placeMarket: {
    id: 'placeMarket',
    label: 'Market',
    group: 'creation',
    icon: 'market',
    description: 'Place a market where goods and coin change hands.',
    radius: 0
  },
  placeShrine: {
    id: 'placeShrine',
    label: 'Shrine',
    group: 'creation',
    icon: 'shrine',
    description: 'Place a shrine. Prayers gather here.',
    radius: 0
  },
  forest: {
    id: 'forest',
    label: 'Grove',
    group: 'nature',
    icon: 'tree',
    description: 'Paint a small grove of trees.',
    radius: 2
  },
  field: {
    id: 'field',
    label: 'Field',
    group: 'nature',
    icon: 'farm',
    description: 'Paint fertile farmland onto the ground.',
    radius: 2
  },
  road: {
    id: 'road',
    label: 'Path',
    group: 'nature',
    icon: 'road',
    description: 'Paint a road. Roads are faster to walk.',
    radius: 1
  },
  fertility: {
    id: 'fertility',
    label: 'Fertility',
    group: 'nature',
    icon: 'fertility',
    description: 'Paint rich soil onto the fields.',
    radius: 2
  },
  bless: {
    id: 'bless',
    label: 'Bless',
    group: 'miracles',
    icon: 'bless',
    description: 'Heal a selected person. Witnesses gain belief and gratitude.',
    requiresCharacter: true
  },
  curse: {
    id: 'curse',
    label: 'Curse',
    group: 'miracles',
    icon: 'curse',
    description: 'Darken a person’s mood for six hours. Fear rises; affection falls.',
    requiresCharacter: true,
    destructive: true
  },
  rain: {
    id: 'rain',
    label: 'Rain',
    group: 'miracles',
    icon: 'rain',
    description: 'Bring six hours of rain. Crops recover; fires die.',
    radius: 0
  },
  drought: {
    id: 'drought',
    label: 'Drought',
    group: 'miracles',
    icon: 'drought',
    description: 'Bake the fields for a day. Food grows scarce.',
    radius: 0,
    destructive: true
  },
  clear: {
    id: 'clear',
    label: 'Clear Skies',
    group: 'miracles',
    icon: 'sun',
    description: 'Return the weather to calm.',
    radius: 0
  },
  fire: {
    id: 'fire',
    label: 'Divine Fire',
    group: 'miracles',
    icon: 'fire',
    description: 'Ignite the ground. Buildings burn and people flee.',
    radius: 1,
    destructive: true
  },
  trait: {
    id: 'trait',
    label: 'Shape Mind',
    group: 'mind',
    icon: 'mind',
    description: 'Edit a selected person’s traits. This is a hidden override.',
    requiresCharacter: true
  },
  relation: {
    id: 'relation',
    label: 'Bind Hearts',
    group: 'mind',
    icon: 'heart',
    description: 'Edit how one person feels about another. Hidden by default.',
    requiresCharacter: true
  },
  message: {
    id: 'message',
    label: 'Divine Voice',
    group: 'mind',
    icon: 'message',
    description: 'Suggest or command a goal. Influences can be refused.',
    requiresCharacter: true
  }
};

export const TOOL_LIST: ToolDefinition[] = Object.values(TOOLS);

export function toolById(id: string): ToolDefinition {
  return TOOLS[id as ToolId] ?? TOOLS.inspect;
}
