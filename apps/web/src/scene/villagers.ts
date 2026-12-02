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
import type { Character, Profession, WorldState } from '@genesis/contracts';
import { HEIGHT_SCALE } from './terrain.js';

const PROFESSION_COLORS: Record<Profession, string> = {
  farmer: '#c8a14b',
  lumberjack: '#587a4a',
  miner: '#737a82',
  craftsman: '#a45f42',
  merchant: '#6f5b8a',
  builder: '#4e7390',
  healer: '#4f8b7d',
  elder: '#b9b0a0',
  child: '#c97f6a'
};

const SKIN_TONES = ['#e8c39e', '#d9a97e', '#b9835b', '#8d5a3b', '#efd0b0'];
const HAIR_COLORS = ['#3a2a20', '#5b3c26', '#8a6741', '#c9b68a', '#26211f'];
const PANTS = '#4a4038';
const SHOES = '#2e2620';
const GOLD = '#f0c56a';

interface VillagerVisual {
  id: string;
  profession: Profession;
  appearance: number;
  root: TransformNode;
  meshes: Mesh[];
  legs: TransformNode[];
  arms: TransformNode[];
  ring: Mesh;
  ringMaterial: StandardMaterial;
  hitMaterial: StandardMaterial;
  target: Vector3;
  phase: number;
  sleeping: boolean;
  working: boolean;
  lifted: boolean;
  facing: number;
}

function hash(value: number): number {
  let x = value >>> 0;
  x ^= x << 13;
  x ^= x >>> 17;
  x ^= x << 5;
  return x >>> 0;
}

export class VillagerView {
  private readonly scene: Scene;
  private readonly shadow: ShadowGenerator | null;
  private readonly visuals = new Map<string, VillagerVisual>();
  private readonly materials = new Map<string, StandardMaterial>();
  private selectedId: string | null = null;
  private hoveredId: string | null = null;
  private liftedId: string | null = null;

  constructor(scene: Scene, shadow: ShadowGenerator | null) {
    this.scene = scene;
    this.shadow = shadow;
  }

  private material(hex: string, emissive = 0): StandardMaterial {
    const key = `${hex}:${emissive}`;
    const cached = this.materials.get(key);
    if (cached) return cached;
    const material = new StandardMaterial(`vmat_${key}`, this.scene);
    material.diffuseColor = Color3.FromHexString(hex);
    material.specularColor = new Color3(0.08, 0.08, 0.08);
    material.ambientColor = new Color3(0.4, 0.4, 0.4);
    if (emissive > 0) material.emissiveColor = Color3.FromHexString(hex).scale(emissive);
    this.materials.set(key, material);
    return material;
  }

  private part(
    root: TransformNode | Mesh,
    characterId: string,
    mesh: Mesh,
    position: Vector3
  ): Mesh {
    mesh.parent = root;
    mesh.position.copyFrom(position);
    mesh.metadata = { characterId };
    return mesh;
  }

  private build(character: Character, state: WorldState): VillagerVisual {
    const tile =
      state.terrain[character.pos.y * state.width + character.pos.x] ??
      state.terrain[0];
    const ground = (tile?.height ?? 0.4) * HEIGHT_SCALE;
    const root = new TransformNode(`villager_${character.id}`, this.scene);
    const spawn =
      this.visuals.get(character.id)?.root.position.clone() ??
      new Vector3(character.pos.x + 0.5 - state.width / 2, ground, character.pos.y + 0.5 - state.height / 2);
    root.position = spawn;
    const seed = hash(character.appearanceSeed);
    const skin = this.material(SKIN_TONES[seed % SKIN_TONES.length]);
    const hair = this.material(HAIR_COLORS[(seed >>> 4) % HAIR_COLORS.length]);
    const tunic = this.material(PROFESSION_COLORS[character.profession] ?? '#a08a6a');
    const pants = this.material(PANTS);
    const shoes = this.material(SHOES);
    const meshes: Mesh[] = [];
    const legs: TransformNode[] = [];
    const arms: TransformNode[] = [];
    const childScale = (character.profession === 'child' ? 0.78 : character.age > 62 ? 0.92 : 1) * 1.18;

    const body = MeshBuilder.CreateCylinder(
      `body_${character.id}`,
      { height: 0.52, diameterTop: 0.3, diameterBottom: 0.42, tessellation: 8 },
      this.scene
    );
    this.part(root, character.id, body, new Vector3(0, 0.58, 0));
    body.material = tunic;
    meshes.push(body);
    this.shadow?.addShadowCaster(body, true);

    const head = MeshBuilder.CreateSphere(
      `head_${character.id}`,
      { diameter: 0.32, segments: 8 },
      this.scene
    );
    this.part(root, character.id, head, new Vector3(0, 0.95, 0));
    head.material = skin;
    meshes.push(head);
    this.shadow?.addShadowCaster(head, true);

    const hairMesh = MeshBuilder.CreateSphere(
      `hair_${character.id}`,
      { diameter: 0.33, segments: 8 },
      this.scene
    );
    this.part(root, character.id, hairMesh, new Vector3(0, 1.01, -0.02));
    hairMesh.scaling = new Vector3(1, 0.62, 1);
    hairMesh.material = hair;
    meshes.push(hairMesh);

    for (const side of [-1, 1]) {
      const legPivot = new TransformNode(`legPivot_${character.id}_${side}`, this.scene);
      legPivot.parent = root;
      legPivot.position = new Vector3(side * 0.11, 0.36, 0);
      const leg = MeshBuilder.CreateCylinder(
        `leg_${character.id}_${side}`,
        { height: 0.34, diameter: 0.11, tessellation: 6 },
        this.scene
      );
      this.part(legPivot, character.id, leg, new Vector3(0, -0.17, 0));
      leg.material = pants;
      meshes.push(leg);
      const shoe = MeshBuilder.CreateBox(
        `shoe_${character.id}_${side}`,
        { width: 0.13, height: 0.08, depth: 0.22 },
        this.scene
      );
      this.part(legPivot, character.id, shoe, new Vector3(0, -0.36, 0.04));
      shoe.material = shoes;
      meshes.push(shoe);
      legs.push(legPivot);

      const armPivot = new TransformNode(`armPivot_${character.id}_${side}`, this.scene);
      armPivot.parent = root;
      armPivot.position = new Vector3(side * 0.23, 0.78, 0);
      const arm = MeshBuilder.CreateCylinder(
        `arm_${character.id}_${side}`,
        { height: 0.42, diameter: 0.09, tessellation: 6 },
        this.scene
      );
      this.part(armPivot, character.id, arm, new Vector3(0, -0.2, 0));
      arm.material = tunic;
      meshes.push(arm);
      const hand = MeshBuilder.CreateSphere(
        `hand_${character.id}_${side}`,
        { diameter: 0.12, segments: 6 },
        this.scene
      );
      this.part(armPivot, character.id, hand, new Vector3(0, -0.42, 0));
      hand.material = skin;
      meshes.push(hand);
      arms.push(armPivot);
    }

    const prop = this.prop(character, root);
    if (prop) {
      prop.metadata = { characterId: character.id };
      meshes.push(prop);
    }

    const hitMaterial = new StandardMaterial(`hit_${character.id}`, this.scene);
    hitMaterial.alpha = 0.001;
    hitMaterial.disableLighting = true;
    hitMaterial.diffuseColor = Color3.Black();
    const hitbox = MeshBuilder.CreateCylinder(
      `hitbox_${character.id}`,
      { height: 1.7, diameter: 1.0, tessellation: 6 },
      this.scene
    );
    hitbox.parent = root;
    hitbox.position.y = 0.85;
    hitbox.material = hitMaterial;
    hitbox.isPickable = true;
    hitbox.metadata = { characterId: character.id };
    meshes.push(hitbox);

    const ringMaterial = new StandardMaterial(`ring_${character.id}`, this.scene);
    ringMaterial.diffuseColor = Color3.FromHexString(GOLD);
    ringMaterial.emissiveColor = Color3.FromHexString(GOLD).scale(0.9);
    ringMaterial.specularColor = Color3.Black();
    const ring = MeshBuilder.CreateTorus(
      `ring_${character.id}`,
      { diameter: 0.95, thickness: 0.055, tessellation: 24 },
      this.scene
    );
    ring.parent = root;
    ring.position.y = 0.03;
    ring.material = ringMaterial;
    ring.isPickable = false;
    ring.isVisible = false;
    ring.metadata = { characterId: character.id };

    root.scaling = new Vector3(childScale, childScale, childScale);

    return {
      id: character.id,
      profession: character.profession,
      appearance: character.appearanceSeed,
      root,
      meshes,
      legs,
      arms,
      ring,
      ringMaterial,
      hitMaterial,
      target: new Vector3(
        character.pos.x + 0.5 - state.width / 2,
        ground,
        character.pos.y + 0.5 - state.height / 2
      ),
      phase: (seed % 100) / 10,
      sleeping: false,
      working: false,
      lifted: false,
      facing: 0
    };
  }

  private prop(character: Character, root: TransformNode): Mesh | null {
    const id = character.id;
    switch (character.profession) {
      case 'farmer': {
        const hat = MeshBuilder.CreateCylinder(
          `hat_${id}`,
          { height: 0.04, diameterTop: 0.46, diameterBottom: 0.5, tessellation: 12 },
          this.scene
        );
        this.part(root, id, hat, new Vector3(0, 1.13, 0));
        hat.material = this.material('#cbb35f');
        return hat;
      }
      case 'lumberjack': {
        const handle = MeshBuilder.CreateBox(`axeHandle_${id}`, { width: 0.04, height: 0.55, depth: 0.04 }, this.scene);
        this.part(root, id, handle, new Vector3(0.28, 0.5, 0.12));
        handle.rotation.z = 0.2;
        handle.material = this.material('#6b4c30');
        const head = MeshBuilder.CreateBox(`axeHead_${id}`, { width: 0.16, height: 0.12, depth: 0.04 }, this.scene);
        head.parent = handle;
        head.position = new Vector3(0, 0.3, 0);
        head.metadata = { characterId: id };
        head.material = this.material('#8f9499');
        return handle;
      }
      case 'miner': {
        const pick = MeshBuilder.CreateBox(`pick_${id}`, { width: 0.05, height: 0.7, depth: 0.05 }, this.scene);
        this.part(root, id, pick, new Vector3(0.28, 0.45, 0.12));
        pick.rotation.z = 0.3;
        pick.material = this.material('#6b4c30');
        return pick;
      }
      case 'craftsman':
      case 'builder': {
        const hammer = MeshBuilder.CreateBox(`hammer_${id}`, { width: 0.06, height: 0.4, depth: 0.06 }, this.scene);
        this.part(root, id, hammer, new Vector3(0.3, 0.42, 0.1));
        hammer.rotation.z = 0.3;
        hammer.material = this.material('#6b4c30');
        return hammer;
      }
      case 'healer': {
        const staff = MeshBuilder.CreateCylinder(`staff_${id}`, { height: 1.1, diameter: 0.05, tessellation: 6 }, this.scene);
        this.part(root, id, staff, new Vector3(0.3, 0.55, 0));
        staff.material = this.material('#8a6741');
        return staff;
      }
      case 'merchant': {
        const satchel = MeshBuilder.CreateBox(`satchel_${id}`, { width: 0.22, height: 0.24, depth: 0.12 }, this.scene);
        this.part(root, id, satchel, new Vector3(-0.22, 0.5, 0.2));
        satchel.material = this.material('#6b4c30');
        return satchel;
      }
      case 'elder': {
        const cane = MeshBuilder.CreateCylinder(`cane_${id}`, { height: 0.9, diameter: 0.04, tessellation: 6 }, this.scene);
        this.part(root, id, cane, new Vector3(0.3, 0.45, 0.05));
        cane.material = this.material('#7b5b3b');
        return cane;
      }
      default:
        return null;
    }
  }

  sync(state: WorldState): void {
    const seen = new Set<string>();
    for (const character of state.characters) {
      seen.add(character.id);
      let visual = this.visuals.get(character.id);
      if (
        visual &&
        (visual.profession !== character.profession || visual.appearance !== character.appearanceSeed)
      ) {
        this.disposeVisual(visual);
        this.visuals.delete(character.id);
        visual = undefined;
      }
      if (!visual) {
        visual = this.build(character, state);
        this.visuals.set(character.id, visual);
      }
      const tile = state.terrain[character.pos.y * state.width + character.pos.x];
      const ground = (tile?.height ?? 0.4) * HEIGHT_SCALE;
      visual.target.set(
        character.pos.x + 0.5 - state.width / 2,
        ground + (this.liftedId === character.id ? 1.4 : 0),
        character.pos.y + 0.5 - state.height / 2
      );
      visual.sleeping = character.action?.type === 'sleep' && character.action.phase === 'acting';
      visual.working =
        character.action?.type === 'work' && character.action.phase === 'acting';
      visual.lifted = this.liftedId === character.id;
    }
    for (const [id, visual] of this.visuals) {
      if (!seen.has(id)) {
        this.disposeVisual(visual);
        this.visuals.delete(id);
      }
    }
  }

  setSelected(id: string | null): void {
    this.selectedId = id;
    for (const visual of this.visuals.values()) {
      visual.ring.isVisible = visual.id === id || visual.id === this.hoveredId;
      const color = visual.id === id ? GOLD : '#d8e6ee';
      visual.ringMaterial.diffuseColor = Color3.FromHexString(color);
      visual.ringMaterial.emissiveColor = Color3.FromHexString(color).scale(0.85);
    }
  }

  setHovered(id: string | null): void {
    this.hoveredId = id;
    this.setSelected(this.selectedId);
  }

  setLifted(id: string | null): void {
    this.liftedId = id;
  }

  animate(deltaSeconds: number, state: WorldState): void {
    const factor = 1 - Math.exp(-deltaSeconds * 10);
    for (const visual of this.visuals.values()) {
      const dx = visual.target.x - visual.root.position.x;
      const dz = visual.target.z - visual.root.position.z;
      visual.root.position = Vector3.Lerp(visual.root.position, visual.target, factor);
      const moving = Math.hypot(dx, dz) > 0.06;
      if (moving) {
        const desired = Math.atan2(dx, dz);
        let difference = desired - visual.facing;
        while (difference > Math.PI) difference -= Math.PI * 2;
        while (difference < -Math.PI) difference += Math.PI * 2;
        visual.facing += difference * Math.min(1, deltaSeconds * 8);
        visual.root.rotation.y = visual.facing;
        visual.phase += deltaSeconds * (visual.working ? 11 : 9);
      } else {
        visual.phase += deltaSeconds * 1.5;
      }
      const swing = moving ? Math.sin(visual.phase) * 0.55 : Math.sin(visual.phase * 0.7) * 0.06;
      visual.legs[0].rotation.x = swing;
      visual.legs[1].rotation.x = -swing;
      visual.arms[0].rotation.x = -swing * 0.7;
      visual.arms[1].rotation.x = swing * 0.7;
      if (visual.working) {
        visual.arms[1].rotation.x = Math.sin(visual.phase * 1.4) * 1.1;
      }
      if (visual.sleeping) {
        visual.root.rotation.z = 1.15;
        visual.root.position.y = visual.target.y + 0.08;
        visual.legs[0].rotation.x = 0;
        visual.legs[1].rotation.x = 0;
      } else {
        visual.root.rotation.z = 0;
        if (!visual.lifted) {
          visual.root.position.y =
            visual.target.y + (moving ? Math.abs(Math.sin(visual.phase)) * 0.035 : 0);
        }
      }
      if (visual.lifted) {
        visual.root.rotation.y += deltaSeconds * 0.8;
        visual.root.rotation.z = Math.sin(performance.now() / 400) * 0.1;
      }
      visual.ring.isVisible = visual.id === this.selectedId || visual.id === this.hoveredId;
    }
    void state;
  }

  rootFor(id: string): TransformNode | null {
    return this.visuals.get(id)?.root ?? null;
  }

  private disposeVisual(visual: VillagerVisual): void {
    visual.root.dispose(false);
    visual.ringMaterial.dispose();
    visual.hitMaterial.dispose();
  }

  dispose(): void {
    for (const visual of this.visuals.values()) {
      visual.root.dispose(false);
      visual.ringMaterial.dispose();
      visual.hitMaterial.dispose();
    }
    this.visuals.clear();
    for (const material of this.materials.values()) material.dispose();
    this.materials.clear();
  }
}
