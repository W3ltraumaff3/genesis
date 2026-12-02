import {
  Color3,
  Mesh,
  MeshBuilder,
  Scene,
  ShadowGenerator,
  StandardMaterial,
  TransformNode,
  Vector3
} from '@babylonjs/core';
import type { Structure, WorldState } from '@genesis/contracts';
import { HEIGHT_SCALE } from './terrain.js';

const PLASTER = '#e6d7b8';
const TIMBER = '#4c3728';
const STONE = '#8f897d';
const ROOFS = ['#a8523c', '#93462f', '#b4623f', '#7e4434', '#8c5a3c'];
const AWNINGS = ['#b64f43', '#40707c', '#bd9848', '#6c7e4a'];
const GOLD = '#e2b45b';

interface BuildingVisual {
  node: TransformNode;
  windows: Mesh[];
  windowMaterial: StandardMaterial | null;
  spinners: TransformNode[];
  signature: string;
  structureId: string;
}

function hashString(value: string): number {
  let hash = 0;
  for (let i = 0; i < value.length; i += 1) hash = (hash * 31 + value.charCodeAt(i)) >>> 0;
  return hash;
}

export class BuildingView {
  private readonly scene: Scene;
  private readonly shadow: ShadowGenerator | null;
  private readonly visuals = new Map<string, BuildingVisual>();
  private readonly materials = new Map<string, StandardMaterial>();
  private signature = '';

  constructor(scene: Scene, shadow: ShadowGenerator | null) {
    this.scene = scene;
    this.shadow = shadow;
  }

  private material(hex: string, emissive = 0): StandardMaterial {
    const key = `${hex}:${emissive}`;
    const cached = this.materials.get(key);
    if (cached) return cached;
    const material = new StandardMaterial(`mat_${key}`, this.scene);
    material.diffuseColor = Color3.FromHexString(hex);
    material.specularColor = new Color3(0.06, 0.06, 0.06);
    material.ambientColor = new Color3(0.35, 0.35, 0.35);
    if (emissive > 0) {
      material.emissiveColor = Color3.FromHexString(hex).scale(emissive);
    }
    this.materials.set(key, material);
    return material;
  }

  private box(
    parent: TransformNode,
    structureId: string,
    name: string,
    size: { w: number; h: number; d: number },
    position: Vector3,
    material: StandardMaterial,
    castShadow = true
  ): Mesh {
    const mesh = MeshBuilder.CreateBox(name, { width: size.w, height: size.h, depth: size.d }, this.scene);
    mesh.parent = parent;
    mesh.position.copyFrom(position);
    mesh.material = material;
    mesh.metadata = { structureId };
    if (castShadow) this.shadow?.addShadowCaster(mesh, true);
    return mesh;
  }

  private cylinder(
    parent: TransformNode,
    structureId: string,
    name: string,
    options: { height: number; diameterTop?: number; diameterBottom?: number; tessellation?: number },
    position: Vector3,
    material: StandardMaterial,
    castShadow = true
  ): Mesh {
    const mesh = MeshBuilder.CreateCylinder(
      name,
      {
        height: options.height,
        diameterTop: options.diameterTop ?? options.diameterBottom ?? 1,
        diameterBottom: options.diameterBottom ?? 1,
        tessellation: options.tessellation ?? 10
      },
      this.scene
    );
    mesh.parent = parent;
    mesh.position.copyFrom(position);
    mesh.material = material;
    mesh.metadata = { structureId };
    if (castShadow) this.shadow?.addShadowCaster(mesh, true);
    return mesh;
  }

  private sphere(
    parent: TransformNode,
    structureId: string,
    name: string,
    diameter: number,
    position: Vector3,
    material: StandardMaterial
  ): Mesh {
    const mesh = MeshBuilder.CreateSphere(name, { diameter, segments: 12 }, this.scene);
    mesh.parent = parent;
    mesh.position.copyFrom(position);
    mesh.material = material;
    mesh.metadata = { structureId };
    return mesh;
  }

  sync(state: WorldState): void {
    const nextSignature = state.structures
      .map((structure) => `${structure.id}:${structure.type}:${structure.x}:${structure.y}`)
      .sort()
      .join('|');
    if (nextSignature !== this.signature) {
      this.signature = nextSignature;
      this.rebuild(state);
    }
    for (const structure of state.structures) {
      const visual = this.visuals.get(structure.id);
      if (!visual) continue;
      visual.windowMaterial?.emissiveColor.set(
        structure.lit ? 1 : 0,
        structure.lit ? 0.72 : 0,
        structure.lit ? 0.32 : 0
      );
    }
  }

  private rebuild(state: WorldState): void {
    for (const visual of this.visuals.values()) {
      visual.node.dispose(false);
      visual.windowMaterial?.dispose();
    }
    this.visuals.clear();
    for (const structure of state.structures) {
      this.visuals.set(structure.id, this.build(structure, state));
    }
  }

  private build(structure: Structure, state: WorldState): BuildingVisual {
    const centerX = structure.x + structure.w / 2;
    const centerY = structure.y + structure.h / 2;
    const tile = state.terrain[Math.floor(centerY) * state.width + Math.floor(centerX)];
    const ground = (tile?.height ?? 0.4) * HEIGHT_SCALE;
    const node = new TransformNode(`structure_${structure.id}`, this.scene);
    node.position = new Vector3(
      centerX - state.width / 2,
      ground,
      centerY - state.height / 2
    );
    const visual: BuildingVisual = {
      node,
      windows: [],
      windowMaterial: null,
      spinners: [],
      signature: '',
      structureId: structure.id
    };
    const variant = hashString(structure.id);
    const roof = this.material(ROOFS[variant % ROOFS.length]);
    const definition = structure;
    switch (structure.type) {
      case 'house':
        this.house(node, structure.id, definition.w, definition.h, roof, visual, variant);
        break;
      case 'tavern':
        this.house(node, structure.id, definition.w, definition.h, roof, visual, variant, 'tavern');
        break;
      case 'workshop':
        this.house(node, structure.id, definition.w, definition.h, roof, visual, variant, 'workshop');
        break;
      case 'storehouse':
        this.house(node, structure.id, definition.w, definition.h, roof, visual, variant, 'storehouse');
        break;
      case 'chapel':
        this.chapel(node, structure.id, definition.w, definition.h, roof, visual);
        break;
      case 'market':
        this.market(node, structure.id, definition.w, definition.h, visual, variant);
        break;
      case 'farm':
        this.farm(node, structure.id, definition.w, definition.h, state, structure);
        break;
      case 'shrine':
        this.shrine(node, structure.id, definition.w, definition.h);
        break;
      case 'well':
        this.well(node, structure.id);
        break;
      case 'mill':
        this.mill(node, structure.id, roof, visual);
        break;
      default:
        this.box(
          node,
          structure.id,
          `generic_${structure.id}`,
          { w: definition.w * 0.8, h: 1.4, d: definition.h * 0.8 },
          new Vector3(0, 0.7, 0),
          this.material(PLASTER)
        );
    }
    return visual;
  }

  private windows(
    node: TransformNode,
    structureId: string,
    positions: Vector3[],
    visual: BuildingVisual,
    vertical = false
  ): void {
    const material = new StandardMaterial(`windows_${structureId}`, this.scene);
    material.diffuseColor = new Color3(0.1, 0.08, 0.05);
    material.emissiveColor = Color3.Black();
    material.specularColor = Color3.Black();
    visual.windowMaterial = material;
    for (const position of positions) {
      const window = MeshBuilder.CreateBox(
        `window_${structureId}_${visual.windows.length}`,
        { width: vertical ? 0.34 : 0.32, height: vertical ? 0.6 : 0.34, depth: 0.06 },
        this.scene
      );
      window.parent = node;
      window.position.copyFrom(position);
      window.material = material;
      window.metadata = { structureId };
      visual.windows.push(window);
    }
  }

  private house(
    node: TransformNode,
    id: string,
    w: number,
    h: number,
    roof: StandardMaterial,
    visual: BuildingVisual,
    variant: number,
    kind: 'tavern' | 'workshop' | 'storehouse' | 'house' = 'house'
  ): void {
    const plaster = this.material(PLASTER);
    const timber = this.material(TIMBER);
    const stone = this.material(STONE);
    const width = w * 0.82;
    const depth = h * 0.82;
    const height = kind === 'workshop' ? 1.5 : 1.25;
    this.box(node, id, `foundation_${id}`, { w: w * 0.9, h: 0.22, d: h * 0.9 }, new Vector3(0, 0.11, 0), stone);
    this.box(node, id, `walls_${id}`, { w: width, h: height, d: depth }, new Vector3(0, 0.22 + height / 2, 0), plaster);
    const corner = 0.09;
    for (const [sx, sz] of [
      [-1, -1],
      [1, -1],
      [-1, 1],
      [1, 1]
    ]) {
      this.box(
        node,
        id,
        `beam_${id}_${sx}_${sz}`,
        { w: corner, h: height + 0.1, d: corner },
        new Vector3((sx * width) / 2, 0.22 + height / 2, (sz * depth) / 2),
        timber,
        false
      );
    }
    for (const z of [-depth / 2, depth / 2]) {
      this.box(
        node,
        id,
        `beamTop_${id}_${z}`,
        { w: width + 0.08, h: 0.1, d: 0.1 },
        new Vector3(0, 0.3 + height, z),
        timber,
        false
      );
    }
    this.box(
      node,
      id,
      `door_${id}`,
      { w: 0.46, h: 0.82, d: 0.08 },
      new Vector3(0, 0.63, depth / 2 + 0.02),
      timber,
      false
    );
    const roofMesh = MeshBuilder.CreateCylinder(
      `roof_${id}`,
      {
        height: height * 0.75,
        diameterTop: 0.04,
        diameterBottom: Math.max(width, depth) * 1.22,
        tessellation: 4
      },
      this.scene
    );
    roofMesh.parent = node;
    roofMesh.position.y = 0.22 + height + height * 0.36;
    roofMesh.rotation.y = Math.PI / 4;
    roofMesh.material = roof;
    roofMesh.metadata = { structureId: id };
    this.shadow?.addShadowCaster(roofMesh, true);

    this.box(
      node,
      id,
      `chimney_${id}`,
      { w: 0.22, h: 0.9, d: 0.22 },
      new Vector3(width * 0.3, 0.22 + height + 0.55, -depth * 0.25),
      stone,
      false
    );

    this.windows(
      node,
      id,
      [
        new Vector3(-width * 0.28, 0.95, depth / 2 + 0.04),
        new Vector3(width * 0.28, 0.95, depth / 2 + 0.04),
        new Vector3(width / 2 + 0.04, 0.95, 0),
        new Vector3(-width / 2 - 0.04, 0.95, 0)
      ],
      visual
    );

    if (kind === 'tavern') {
      this.box(
        node,
        id,
        `signPost_${id}`,
        { w: 0.1, h: 0.9, d: 0.1 },
        new Vector3(width * 0.55, 0.45, depth * 0.5),
        timber,
        false
      );
      const sign = this.box(
        node,
        id,
        `sign_${id}`,
        { w: 0.5, h: 0.35, d: 0.06 },
        new Vector3(width * 0.55, 0.9, depth * 0.5),
        this.material(AWNINGS[variant % AWNINGS.length])
      );
      sign.rotation.z = 0.1;
    }
    if (kind === 'workshop') {
      const forge = this.sphere(
        node,
        id,
        `forge_${id}`,
        0.36,
        new Vector3(width * 0.3, 0.42, depth * 0.42),
        this.material('#e0783b', 0.8)
      );
      forge.scaling.y = 1.4;
    }
    if (kind === 'storehouse') {
      for (let i = 0; i < 3; i += 1) {
        const barrel = this.cylinder(
          node,
          id,
          `barrel_${id}_${i}`,
          { height: 0.5, diameterTop: 0.34, diameterBottom: 0.4, tessellation: 10 },
          new Vector3(-width * 0.3 + i * 0.42, 0.47, depth * 0.5),
          this.material('#6b4c30'),
          false
        );
        barrel.scaling.x = 1;
      }
    }
  }

  private chapel(
    node: TransformNode,
    id: string,
    w: number,
    h: number,
    roof: StandardMaterial,
    visual: BuildingVisual
  ): void {
    const stone = this.material(STONE);
    const width = w * 0.7;
    const depth = h * 0.7;
    this.box(node, id, `chapelBase_${id}`, { w: width, h: 1.7, d: depth }, new Vector3(0, 0.85, 0), this.material(PLASTER));
    this.box(node, id, `chapelStone_${id}`, { w: w * 0.82, h: 0.25, d: h * 0.82 }, new Vector3(0, 0.12, 0), stone);
    const roofMesh = MeshBuilder.CreateCylinder(
      `chapelRoof_${id}`,
      { height: 1.1, diameterTop: 0.03, diameterBottom: Math.max(width, depth) * 1.3, tessellation: 4 },
      this.scene
    );
    roofMesh.parent = node;
    roofMesh.position.y = 2.25;
    roofMesh.rotation.y = Math.PI / 4;
    roofMesh.material = roof;
    roofMesh.metadata = { structureId: id };
    this.shadow?.addShadowCaster(roofMesh, true);
    this.box(node, id, `spire_${id}`, { w: 0.14, h: 1.5, d: 0.14 }, new Vector3(0, 3.2, 0), this.material(GOLD), false);
    this.windows(
      node,
      id,
      [
        new Vector3(0, 1.3, depth / 2 + 0.02),
        new Vector3(width / 2 + 0.02, 1.3, 0),
        new Vector3(-width / 2 - 0.02, 1.3, 0)
      ],
      visual,
      true
    );
  }

  private market(
    node: TransformNode,
    id: string,
    w: number,
    h: number,
    visual: BuildingVisual,
    variant: number
  ): void {
    const wood = this.material('#7b5b3b');
    const stone = this.material(STONE);
    this.box(node, id, `marketBase_${id}`, { w: w * 0.86, h: 0.12, d: h * 0.86 }, new Vector3(0, 0.06, 0), stone);
    const stalls: Array<[number, number]> = [
      [-w * 0.24, -h * 0.18],
      [w * 0.22, -h * 0.16],
      [0, h * 0.24]
    ];
    stalls.forEach(([x, z], index) => {
      this.box(node, id, `stallTable_${id}_${index}`, { w: 1.5, h: 0.16, d: 0.9 }, new Vector3(x, 0.78, z), wood);
      this.box(node, id, `stallLegA_${id}_${index}`, { w: 0.1, h: 0.7, d: 0.1 }, new Vector3(x - 0.6, 0.35, z - 0.35), wood, false);
      this.box(node, id, `stallLegB_${id}_${index}`, { w: 0.1, h: 0.7, d: 0.1 }, new Vector3(x + 0.6, 0.35, z + 0.35), wood, false);
      const awning = this.box(
        node,
        id,
        `awning_${id}_${index}`,
        { w: 1.8, h: 0.08, d: 1.2 },
        new Vector3(x, 1.7, z),
        this.material(AWNINGS[(variant + index) % AWNINGS.length]),
        false
      );
      awning.rotation.x = -0.16;
      this.box(node, id, `poleA_${id}_${index}`, { w: 0.07, h: 1.6, d: 0.07 }, new Vector3(x - 0.8, 0.8, z - 0.5), wood, false);
      this.box(node, id, `poleB_${id}_${index}`, { w: 0.07, h: 1.6, d: 0.07 }, new Vector3(x + 0.8, 0.8, z + 0.5), wood, false);
      for (let crate = 0; crate < 2; crate += 1) {
        this.box(
          node,
          id,
          `crate_${id}_${index}_${crate}`,
          { w: 0.28, h: 0.28, d: 0.28 },
          new Vector3(x + 0.45 - crate * 0.3, 0.25, z + 0.25),
          this.material('#8a6338'),
          false
        );
      }
    });
  }

  private farm(
    node: TransformNode,
    id: string,
    w: number,
    h: number,
    state: WorldState,
    structure: Structure
  ): void {
    const centerTile =
      state.terrain[
        (structure.y + Math.floor(structure.h / 2)) * state.width +
          (structure.x + Math.floor(structure.w / 2))
      ];
    const fertility = (centerTile?.fertility ?? 60) / 100;
    const soil = this.material('#6d5333');
    const cropColor = fertility > 0.7 ? '#a9a94c' : fertility > 0.4 ? '#8d9a45' : '#7d7a3c';
    const crop = this.material(cropColor);
    const plot = MeshBuilder.CreateGround(
      `plot_${id}`,
      { width: w * 0.92, height: h * 0.92 },
      this.scene
    );
    plot.parent = node;
    plot.position.y = 0.035;
    plot.material = soil;
    plot.metadata = { structureId: id };
    const rows = 5;
    for (let row = 0; row < rows; row += 1) {
      const z = -h * 0.35 + (row / (rows - 1)) * h * 0.7;
      const rowMesh = MeshBuilder.CreateBox(
        `crop_${id}_${row}`,
        { width: w * 0.78, height: 0.12, depth: 0.22 },
        this.scene
      );
      rowMesh.parent = node;
      rowMesh.position.set(0, 0.1, z);
      rowMesh.material = crop;
      rowMesh.metadata = { structureId: id };
    }
    const wood = this.material('#6b4c30');
    for (let x = -w / 2; x <= w / 2; x += w / 2) {
      for (let z = -h / 2; z <= h / 2; z += h / 2) {
        this.box(node, id, `fencePost_${id}_${x}_${z}`, { w: 0.08, h: 0.5, d: 0.08 }, new Vector3(x, 0.25, z), wood, false);
      }
    }
  }

  private shrine(node: TransformNode, id: string, w: number, h: number): void {
    const stone = this.material(STONE);
    const gold = this.material(GOLD, 0.35);
    const platform = this.cylinder(
      node,
      id,
      `shrinePlatform_${id}`,
      { height: 0.3, diameterTop: Math.max(w, h) * 0.9, diameterBottom: Math.max(w, h) * 1.05, tessellation: 8 },
      new Vector3(0, 0.15, 0),
      stone
    );
    platform.isPickable = true;
    for (const [x, z] of [
      [-0.8, -0.8],
      [0.8, -0.8],
      [-0.8, 0.8],
      [0.8, 0.8]
    ]) {
      this.cylinder(node, id, `column_${id}_${x}_${z}`, { height: 1.7, diameterTop: 0.14, diameterBottom: 0.18, tessellation: 8 }, new Vector3(x, 1.15, z), stone);
    }
    this.box(node, id, `shrineRoof_${id}`, { w: 2.3, h: 0.16, d: 2.3 }, new Vector3(0, 2.08, 0), stone);
    this.box(node, id, `shrineTop_${id}`, { w: 1.1, h: 0.1, d: 1.1 }, new Vector3(0, 2.22, 0), stone);
    const orb = this.sphere(node, id, `orb_${id}`, 0.34, new Vector3(0, 1.65, 0), gold);
    orb.isPickable = true;
  }

  private well(node: TransformNode, id: string): void {
    const stone = this.material(STONE);
    const wood = this.material('#6b4c30');
    const ring = MeshBuilder.CreateTorus(`wellRing_${id}`, { diameter: 1.25, thickness: 0.22, tessellation: 16 }, this.scene);
    ring.parent = node;
    ring.position.y = 0.35;
    ring.material = stone;
    ring.metadata = { structureId: id };
    this.shadow?.addShadowCaster(ring, true);
    this.box(node, id, `wellPostA_${id}`, { w: 0.08, h: 1.2, d: 0.08 }, new Vector3(-0.5, 0.75, 0), wood, false);
    this.box(node, id, `wellPostB_${id}`, { w: 0.08, h: 1.2, d: 0.08 }, new Vector3(0.5, 0.75, 0), wood, false);
    const roof = MeshBuilder.CreateCylinder(
      `wellRoof_${id}`,
      { height: 0.35, diameterTop: 0.03, diameterBottom: 1.4, tessellation: 4 },
      this.scene
    );
    roof.parent = node;
    roof.position.y = 1.45;
    roof.rotation.y = Math.PI / 4;
    roof.material = this.material('#8a4f39');
    roof.metadata = { structureId: id };
  }

  private mill(node: TransformNode, id: string, roof: StandardMaterial, visual: BuildingVisual): void {
    const stone = this.material(STONE);
    const wood = this.material('#7b5b3b');
    this.cylinder(node, id, `millBody_${id}`, { height: 2, diameterTop: 1.3, diameterBottom: 1.7, tessellation: 12 }, new Vector3(0, 1, 0), stone);
    const roofMesh = MeshBuilder.CreateCylinder(
      `millRoof_${id}`,
      { height: 0.8, diameterTop: 0.02, diameterBottom: 1.7, tessellation: 10 },
      this.scene
    );
    roofMesh.parent = node;
    roofMesh.position.y = 2.4;
    roofMesh.material = roof;
    roofMesh.metadata = { structureId: id };
    const spinner = new TransformNode(`millBlades_${id}`, this.scene);
    spinner.parent = node;
    spinner.position = new Vector3(0, 2.1, 0.95);
    for (let blade = 0; blade < 4; blade += 1) {
      const mesh = MeshBuilder.CreateBox(
        `millBlade_${id}_${blade}`,
        { width: 0.16, height: 1.4, depth: 0.05 },
        this.scene
      );
      mesh.parent = spinner;
      mesh.position.y = 0.6;
      mesh.rotation.z = (blade / 4) * Math.PI * 2;
      mesh.material = wood;
      mesh.metadata = { structureId: id };
    }
    visual.spinners.push(spinner);
    this.box(node, id, `millDoor_${id}`, { w: 0.5, h: 0.9, d: 0.08 }, new Vector3(0, 0.45, 0.86), wood, false);
  }

  animate(deltaSeconds: number): void {
    for (const visual of this.visuals.values()) {
      for (const spinner of visual.spinners) {
        spinner.rotation.z += deltaSeconds * 0.6;
      }
    }
  }

  dispose(): void {
    for (const visual of this.visuals.values()) {
      visual.node.dispose(false);
      visual.windowMaterial?.dispose();
    }
    this.visuals.clear();
    for (const material of this.materials.values()) material.dispose();
    this.materials.clear();
  }
}

