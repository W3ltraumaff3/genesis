import {
  ArcRotateCamera,
  Color3,
  Engine,
  GlowLayer,
  Mesh,
  MeshBuilder,
  PointerEventTypes,
  Scene,
  StandardMaterial,
  TransformNode,
  Vector3
} from '@babylonjs/core';
import type { Command, GraphicsConfig, Position } from '@genesis/contracts';
import { previewCommands } from '@genesis/simulation';
import type { GameStore } from '../game/store.js';
import { commandsForTool } from '../game/toolActions.js';
import { toolById } from '../game/tools.js';
import { TerrainView } from './terrain.js';
import { BuildingView } from './buildings.js';
import { VillagerView } from './villagers.js';
import { EnvironmentView, FireView, VegetationView } from './environment.js';

export interface PickResult {
  pos: Position;
  point: Vector3;
  characterId: string | null;
  structureId: string | null;
}

function uid(): string {
  const cryptoApi = globalThis.crypto;
  if (cryptoApi && typeof cryptoApi.randomUUID === 'function') {
    return `ui_${cryptoApi.randomUUID()}`;
  }
  return `ui_${Date.now().toString(36)}_${Math.floor(Math.random() * 1e9).toString(36)}`;
}

function clamp(value: number, min: number, max: number): number {
  return value < min ? min : value > max ? max : value;
}

export class SceneManager {
  private readonly engine: Engine;
  readonly scene: Scene;
  readonly camera: ArcRotateCamera;
  private readonly terrain: TerrainView;
  private readonly buildings: BuildingView;
  private readonly villagers: VillagerView;
  private readonly environment: EnvironmentView;
  private readonly fires: FireView;
  private readonly vegetation: VegetationView;
  private readonly glow: GlowLayer;
  private readonly store: GameStore;
  private readonly handRoot: TransformNode;
  private readonly handRing: Mesh;
  private readonly brushRing: Mesh;
  private readonly dropRing: Mesh;
  private readonly structureRing: Mesh;
  private hover: PickResult | null = null;
  private grabbed: { kind: 'character' | 'structure'; id: string } | null = null;
  private focusTarget: Vector3 | null = null;
  private graphics: GraphicsConfig;
  private frameTime = performance.now();
  private lastRender = 0;
  private fpsTimer = 0;
  private disposed = false;
  private readonly keyHandler: (event: KeyboardEvent) => void;
  private readonly resizeHandler: () => void;
  private readonly contextHandler: (event: Event) => void;

  constructor(canvas: HTMLCanvasElement, store: GameStore) {
    this.store = store;
    this.graphics = store.getSnapshot().graphics;
    this.engine = new Engine(
      canvas,
      true,
      {
        preserveDrawingBuffer: true,
        stencil: true,
        antialias: true,
        adaptToDeviceRatio: true,
        powerPreference: 'high-performance'
      },
      true
    );
    this.engine.setHardwareScalingLevel(1 / this.graphics.resolutionScale);
    this.scene = new Scene(this.engine);
    this.scene.useRightHandedSystem = false;

    this.camera = new ArcRotateCamera(
      'camera',
      -Math.PI / 2,
      1.02,
      40,
      new Vector3(0, 1.6, 0),
      this.scene
    );
    this.camera.lowerBetaLimit = 0.3;
    this.camera.upperBetaLimit = 1.42;
    this.camera.lowerRadiusLimit = 7;
    this.camera.upperRadiusLimit = 120;
    this.camera.wheelPrecision = 18;
    this.camera.panningSensibility = 80;
    this.camera.inertia = 0.72;
    this.camera.minZ = 0.1;
    this.camera.maxZ = 320;
    this.camera.attachControl(canvas, true);
    const pointers = (this.camera.inputs.attached as Record<string, unknown>)['pointers'] as
      | { buttons: number[] }
      | undefined;
    if (pointers) pointers.buttons = [1, 2];

    const state = store.getSnapshot().state;
    this.environment = new EnvironmentView(this.scene, this.graphics);
    this.terrain = new TerrainView(this.scene, state);
    this.buildings = new BuildingView(this.scene, this.environment.shadowsEnabled ? this.environment.shadow : null);
    this.villagers = new VillagerView(this.scene, this.environment.shadowsEnabled ? this.environment.shadow : null);
    this.fires = new FireView(this.scene);
    this.vegetation = new VegetationView(this.scene);
    this.glow = new GlowLayer('glow', this.scene, { blurKernelSize: 32 });
    this.glow.intensity = 0.4;

    this.handRoot = this.createHand();
    this.handRing = this.createRing('handRing', 1.1, '#f0c56a', 0.55);
    this.brushRing = this.createRing('brushRing', 1, '#f0c56a', 0.8);
    this.dropRing = this.createRing('dropRing', 1.1, '#8fe08a', 0.8);
    this.structureRing = this.createRing('structureRing', 1, '#f0c56a', 0.9);

    this.scene.onPointerObservable.add((info) => {
      if (info.type === PointerEventTypes.POINTERMOVE) {
        this.onPointerMove();
      } else if (info.type === PointerEventTypes.POINTERDOWN) {
        const event = info.event as PointerEvent;
        if (event.button === 0) this.onPointerDown();
      }
    });

    this.keyHandler = (event) => this.onKeyDown(event);
    window.addEventListener('keydown', this.keyHandler);
    this.resizeHandler = () => this.engine.resize();
    window.addEventListener('resize', this.resizeHandler);
    this.contextHandler = (event) => event.preventDefault();
    canvas.addEventListener('contextmenu', this.contextHandler);

    this.engine.runRenderLoop(() => this.frame());
    store.registerScene({
      setQuality: (graphics) => this.setQuality(graphics),
      focus: (pos) => this.focus(pos),
      cancelHand: () => this.cancelHand()
    });
  }

  private createRing(name: string, diameter: number, color: string, alpha: number): Mesh {
    const material = new StandardMaterial(`${name}Material`, this.scene);
    material.disableLighting = true;
    material.emissiveColor = Color3.FromHexString(color);
    material.alpha = alpha;
    const ring = MeshBuilder.CreateTorus(
      name,
      { diameter, thickness: 0.07, tessellation: 32 },
      this.scene
    );
    ring.material = material;
    ring.isPickable = false;
    ring.isVisible = false;
    return ring;
  }

  private createHand(): TransformNode {
    const root = new TransformNode('divineHand', this.scene);
    const material = new StandardMaterial('handMaterial', this.scene);
    material.disableLighting = true;
    material.diffuseColor = Color3.FromHexString('#e8bd63');
    material.emissiveColor = Color3.FromHexString('#d8a344').scale(0.75);
    material.specularColor = new Color3(0.9, 0.8, 0.5);
    material.alpha = 0.94;

    const palm = MeshBuilder.CreateBox('palm', { width: 0.72, height: 0.2, depth: 0.55 }, this.scene);
    palm.parent = root;
    palm.material = material;
    for (let finger = 0; finger < 4; finger += 1) {
      const mesh = MeshBuilder.CreateCylinder(
        `finger_${finger}`,
        { height: 0.62 - Math.abs(finger - 1.5) * 0.07, diameterTop: 0.08, diameterBottom: 0.1, tessellation: 8 },
        this.scene
      );
      mesh.parent = root;
      mesh.position = new Vector3(-0.26 + finger * 0.175, -0.02, 0.45);
      mesh.rotation.x = Math.PI / 2.55;
      mesh.material = material;
    }
    const thumb = MeshBuilder.CreateCylinder(
      'thumb',
      { height: 0.42, diameterTop: 0.09, diameterBottom: 0.11, tessellation: 8 },
      this.scene
    );
    thumb.parent = root;
    thumb.position = new Vector3(-0.45, -0.02, 0.06);
    thumb.rotation.z = 1.1;
    thumb.rotation.x = Math.PI / 2.4;
    thumb.material = material;
    root.setEnabled(false);
    return root;
  }

  setQuality(graphics: GraphicsConfig): void {
    this.graphics = graphics;
    this.engine.setHardwareScalingLevel(1 / graphics.resolutionScale);
    this.environment.setQuality(graphics);
    this.scene.shadowsEnabled = graphics.shadowQuality !== 'off';
  }

  focus(pos: Position): void {
    const state = this.store.getSnapshot().state;
    this.focusTarget = this.terrain.worldPosition(state, pos);
  }

  cancelHand(): void {
    if (this.grabbed) {
      if (this.grabbed.kind === 'character') this.villagers.setLifted(null);
      this.grabbed = null;
    }
    this.dropRing.isVisible = false;
  }

  private frame(): void {
    if (this.disposed) return;
    const now = performance.now();
    const delta = Math.min(0.12, Math.max(0, (now - this.frameTime) / 1000));
    this.frameTime = now;
    const ui = this.store.getSnapshot();
    const state = ui.state;
    this.terrain.sync(state);
    this.buildings.sync(state);
    this.villagers.sync(state);
    this.villagers.animate(delta, state);
    this.villagers.setSelected(ui.selectedCharacterId);
    this.fires.sync(state);
    this.vegetation.sync(state, ui.graphics.vegetationDensity);
    this.environment.update(state, delta);
    this.buildings.animate(delta);
    this.terrain.animate(delta);
    this.fires.animate(delta);
    this.updateCamera(delta, ui);
    this.updateHand(delta, ui);
    this.updateRings(ui);
    if (now - this.lastRender >= 1000 / Math.max(15, ui.graphics.fpsCap)) {
      this.scene.render();
      this.lastRender = now;
    }
    if (now - this.fpsTimer > 600) {
      this.fpsTimer = now;
      this.store.setFps(this.engine.getFps());
    }
  }

  private updateCamera(delta: number, ui: ReturnType<GameStore['getSnapshot']>): void {
    const state = ui.state;
    if (ui.followSelected && ui.selectedCharacterId) {
      const character = state.characters.find((candidate) => candidate.id === ui.selectedCharacterId);
      if (character) {
        this.focusTarget = this.terrain.worldPosition(state, character.pos);
      }
    }
    if (this.focusTarget) {
      const factor = 1 - Math.exp(-delta * 4);
      Vector3.LerpToRef(this.camera.target, this.focusTarget, factor, this.camera.target);
      if (!ui.followSelected && Vector3.DistanceSquared(this.camera.target, this.focusTarget) < 0.02) {
        this.focusTarget = null;
      }
    }
    const halfW = state.width / 2 - 3;
    const halfH = state.height / 2 - 3;
    this.camera.target.x = clamp(this.camera.target.x, -halfW, halfW);
    this.camera.target.z = clamp(this.camera.target.z, -halfH, halfH);
  }

  private updateHand(delta: number, ui: ReturnType<GameStore['getSnapshot']>): void {
    const handActive = ui.tool === 'hand';
    this.handRoot.setEnabled(handActive);
    if (handActive && this.hover) {
      const bob = Math.sin(performance.now() / 520) * 0.08;
      this.handRoot.position = this.hover.point.add(new Vector3(0, 1.5 + bob, 0));
      this.handRoot.rotation.y += delta * 0.35;
      this.handRoot.rotation.z = Math.sin(performance.now() / 900) * 0.06;
      this.handRing.isVisible = true;
      this.handRing.position = new Vector3(
        this.hover.point.x,
        this.hover.point.y + 0.06,
        this.hover.point.z
      );
    } else {
      this.handRing.isVisible = false;
    }

    if (this.grabbed && this.hover) {
      const ground = this.hover.point;
      const command = this.handCommand(ground);
      const preview = command
        ? previewCommands(ui.state, [command])
        : { ok: false, issues: [] as unknown[] };
      this.dropRing.isVisible = true;
      this.dropRing.position = new Vector3(ground.x, ground.y + 0.05, ground.z);
      this.dropRing.scaling.setAll(this.grabbed.kind === 'character' ? 0.8 : 1.4);
      const material = this.dropRing.material as StandardMaterial;
      material.emissiveColor = preview.ok
        ? Color3.FromHexString('#8fe08a')
        : Color3.FromHexString('#e06a5a');
    } else {
      this.dropRing.isVisible = false;
    }
  }

  private handCommand(point: Vector3): Command | null {
    if (!this.grabbed) return null;
    const state = this.store.getSnapshot().state;
    return {
      commandId: uid(),
      source: 'player',
      type: 'moveEntity',
      entityKind: this.grabbed.kind,
      entityId: this.grabbed.id,
      to: this.terrain.worldToTile(point, state)
    };
  }

  private updateRings(ui: ReturnType<GameStore['getSnapshot']>): void {
    const tool = toolById(ui.tool);
    const state = ui.state;
    if (tool.radius !== undefined && this.hover && ui.tool !== 'hand') {
      this.brushRing.isVisible = true;
      const position = this.terrain.worldPosition(state, this.hover.pos);
      this.brushRing.position = new Vector3(position.x, position.y + 0.05, position.z);
      const radius = Math.max(1, tool.radius * 2 + 1);
      this.brushRing.scaling.setAll(radius);
      const material = this.brushRing.material as StandardMaterial;
      material.emissiveColor = Color3.FromHexString(tool.destructive ? '#e08a5a' : '#f0c56a');
    } else {
      this.brushRing.isVisible = false;
    }

    if (ui.selectedStructureId) {
      const structure = state.structures.find((candidate) => candidate.id === ui.selectedStructureId);
      if (structure) {
        const center = this.terrain.worldPosition(state, {
          x: structure.x + Math.floor(structure.w / 2),
          y: structure.y + Math.floor(structure.h / 2)
        });
        this.structureRing.isVisible = true;
        this.structureRing.position = new Vector3(center.x, center.y + 0.06, center.z);
        this.structureRing.scaling.setAll(Math.max(structure.w, structure.h) + 1.2);
      } else {
        this.structureRing.isVisible = false;
      }
    } else {
      this.structureRing.isVisible = false;
    }
  }

  private pickAt(groundOnly = false): PickResult | null {
    const scene = this.scene;
    const predicate = (mesh: Mesh): boolean => {
      if (!mesh.isPickable) return false;
      if (mesh.name === 'water' || mesh.name === 'sky') return false;
      if (groundOnly) return mesh.name === 'terrain';
      const meta = mesh.metadata as
        | { characterId?: string; structureId?: string; terrain?: boolean }
        | null;
      return !!meta && (!!meta.characterId || !!meta.structureId || !!meta.terrain);
    };
    const pick = scene.pick(scene.pointerX, scene.pointerY, predicate as (mesh: import('@babylonjs/core').AbstractMesh) => boolean);
    if (!pick?.hit || !pick.pickedPoint) return null;
    const state = this.store.getSnapshot().state;
    const meta = (pick.pickedMesh?.metadata ?? {}) as {
      characterId?: string;
      structureId?: string;
    };
    return {
      pos: this.terrain.worldToTile(pick.pickedPoint, state),
      point: pick.pickedPoint,
      characterId: meta.characterId ?? null,
      structureId: meta.structureId ?? null
    };
  }

  private onPointerMove(): void {
    const pick = this.pickAt(false) ?? this.pickAt(true);
    this.hover = pick;
    if (pick) {
      this.villagers.setHovered(pick.characterId);
      this.store.setHover({
        pos: pick.pos,
        characterId: pick.characterId,
        structureId: pick.structureId,
        tileKind: this.store.getSnapshot().state.terrain[pick.pos.y * this.store.getSnapshot().state.width + pick.pos.x]?.kind ?? 'unknown',
        passable:
          this.store.getSnapshot().state.terrain[pick.pos.y * this.store.getSnapshot().state.width + pick.pos.x]?.passable ?? false,
        screenX: this.scene.pointerX,
        screenY: this.scene.pointerY
      });
    } else {
      this.villagers.setHovered(null);
      this.store.setHover(null);
    }
  }

  private onPointerDown(): void {
    const ui = this.store.getSnapshot();
    const pick = this.pickAt(false) ?? this.pickAt(true);
    if (!pick) return;
    this.hover = pick;

    if (ui.tool === 'hand') {
      if (!this.grabbed) {
        if (pick.characterId) {
          this.grabbed = { kind: 'character', id: pick.characterId };
          this.villagers.setLifted(pick.characterId);
          this.store.selectCharacter(pick.characterId);
        } else if (pick.structureId) {
          this.grabbed = { kind: 'structure', id: pick.structureId };
          this.store.selectStructure(pick.structureId);
        } else {
          this.store.toast('Pick up a person or a building.', 'warn');
        }
      } else {
        const ground = this.pickAt(true);
        if (!ground) return;
        const command = this.handCommand(ground.point);
        if (!command) return;
        const preview = previewCommands(ui.state, [command]);
        if (!preview.ok) {
          this.store.toast(preview.issues[0]?.message ?? 'There is no safe place to set that down.', 'error');
          return;
        }
        void this.store.execute([command]);
        this.cancelHand();
      }
      return;
    }

    if (ui.tool === 'inspect') {
      if (pick.characterId) this.store.selectCharacter(pick.characterId);
      else if (pick.structureId) this.store.selectStructure(pick.structureId);
      else {
        this.store.selectCharacter(null);
        this.store.selectStructure(null);
      }
      return;
    }

    const tool = toolById(ui.tool);
    if (tool.requiresCharacter) {
      const characterId = pick.characterId ?? ui.selectedCharacterId;
      if (!characterId) {
        this.store.toast(`Select a person first to use ${tool.label}.`, 'warn');
        return;
      }
      if (pick.characterId && pick.characterId !== ui.selectedCharacterId) {
        this.store.selectCharacter(pick.characterId);
      }
      const plan = commandsForTool(ui.tool, ui.state, {
        pos: pick.pos,
        characterId,
        structureId: pick.structureId
      });
      if (!plan) {
        this.store.toast('Use the inspector to shape this person.', 'info');
        return;
      }
      if (plan.error) {
        this.store.toast(plan.error, 'warn');
        return;
      }
      void this.store.execute(
        plan.commands,
        plan.confirmTitle ? { title: plan.confirmTitle, body: plan.confirmBody ?? '' } : undefined
      );
      return;
    }

    const ground = this.pickAt(true) ?? pick;
    const plan = commandsForTool(ui.tool, ui.state, {
      pos: ground.pos,
      characterId: ground.characterId ?? ui.selectedCharacterId,
      structureId: ground.structureId
    });
    if (!plan) return;
    if (plan.error) {
      this.store.toast(plan.error, 'warn');
      return;
    }
    void this.store.execute(
      plan.commands,
      plan.confirmTitle ? { title: plan.confirmTitle, body: plan.confirmBody ?? '' } : undefined
    );
  }

  private onKeyDown(event: KeyboardEvent): void {
    const target = event.target as HTMLElement | null;
    if (target && ['INPUT', 'TEXTAREA', 'SELECT'].includes(target.tagName)) return;
    const ui = this.store.getSnapshot();
    if (event.code === 'Space') {
      event.preventDefault();
      this.store.togglePause();
      return;
    }
    if (event.key === 'Escape') {
      this.cancelHand();
      this.store.selectCharacter(null);
      this.store.selectStructure(null);
      return;
    }
    if (event.key === '1') this.store.setSpeed(1);
    if (event.key === '2') this.store.setSpeed(2);
    if (event.key === '3') this.store.setSpeed(5);
    if (event.key === '4') this.store.setSpeed(20);
    if (event.key === '0') this.store.setSpeed(0);
    const forward = new Vector3(this.camera.target.x - this.camera.position.x, 0, this.camera.target.z - this.camera.position.z);
    forward.normalize();
    const right = new Vector3(-forward.z, 0, forward.x);
    const step = this.camera.radius * 0.06;
    if (event.key === 'w' || event.key === 'ArrowUp') {
      this.focusTarget = null;
      this.camera.target.addInPlace(forward.scale(step));
    }
    if (event.key === 's' || event.key === 'ArrowDown') {
      this.focusTarget = null;
      this.camera.target.addInPlace(forward.scale(-step));
    }
    if (event.key === 'a' || event.key === 'ArrowLeft') {
      this.focusTarget = null;
      this.camera.target.addInPlace(right.scale(-step));
    }
    if (event.key === 'd' || event.key === 'ArrowRight') {
      this.focusTarget = null;
      this.camera.target.addInPlace(right.scale(step));
    }
    if (event.key === 'e') this.store.setTool('hand');
    if (event.key === 'q') this.store.setTool('inspect');
    void ui;
  }

  dispose(): void {
    this.disposed = true;
    window.removeEventListener('keydown', this.keyHandler);
    window.removeEventListener('resize', this.resizeHandler);
    this.engine.stopRenderLoop();
    this.environment.dispose();
    this.terrain.dispose();
    this.buildings.dispose();
    this.villagers.dispose();
    this.fires.dispose();
    this.vegetation.dispose();
    this.glow.dispose();
    this.scene.dispose();
    this.engine.dispose();
  }
}

