import {
  Color3,
  Color4,
  DirectionalLight,
  DynamicTexture,
  HemisphericLight,
  AbstractMesh,
  Mesh,
  MeshBuilder,
  ParticleSystem,
  Scene,
  ShadowGenerator,
  StandardMaterial,
  Vector3
} from '@babylonjs/core';
import type { GraphicsConfig, WorldState } from '@genesis/contracts';
import { HEIGHT_SCALE } from './terrain.js';

interface SkyKeyframe {
  hour: number;
  top: string;
  horizon: string;
}

const SKY_KEYS: SkyKeyframe[] = [
  { hour: 0, top: '#0c172a', horizon: '#2d3a52' },
  { hour: 5, top: '#2f4166', horizon: '#d58a58' },
  { hour: 7.5, top: '#6fa2c6', horizon: '#d7e3dd' },
  { hour: 16.5, top: '#6fa2c6', horizon: '#d7e3dd' },
  { hour: 19, top: '#584a6d', horizon: '#d9794a' },
  { hour: 21, top: '#111d32', horizon: '#354159' },
  { hour: 24, top: '#0c172a', horizon: '#2d3a52' }
];

function clamp01(value: number): number {
  return value < 0 ? 0 : value > 1 ? 1 : value;
}

function smooth(value: number): number {
  const t = clamp01(value);
  return t * t * (3 - 2 * t);
}

function hash(value: number): number {
  let x = value >>> 0;
  x ^= x << 13;
  x ^= x >>> 17;
  x ^= x << 5;
  return x >>> 0;
}

export function skyColors(hour: number): { top: Color3; horizon: Color3 } {
  const normalized = ((hour % 24) + 24) % 24;
  let start = SKY_KEYS[0];
  let end = SKY_KEYS[SKY_KEYS.length - 1];
  for (let i = 0; i < SKY_KEYS.length - 1; i += 1) {
    if (normalized >= SKY_KEYS[i].hour && normalized <= SKY_KEYS[i + 1].hour) {
      start = SKY_KEYS[i];
      end = SKY_KEYS[i + 1];
      break;
    }
  }
  const span = Math.max(0.0001, end.hour - start.hour);
  const factor = smooth((normalized - start.hour) / span);
  return {
    top: Color3.Lerp(Color3.FromHexString(start.top), Color3.FromHexString(end.top), factor),
    horizon: Color3.Lerp(
      Color3.FromHexString(start.horizon),
      Color3.FromHexString(end.horizon),
      factor
    )
  };
}

export class EnvironmentView {
  readonly shadow: ShadowGenerator;
  private readonly scene: Scene;
  private readonly hemi: HemisphericLight;
  private readonly sun: DirectionalLight;
  private readonly fill: DirectionalLight;
  private readonly sky: Mesh;
  private readonly skyTexture: DynamicTexture;
  private readonly sunDisc: Mesh;
  private readonly moonDisc: Mesh;
  private readonly rain: ParticleSystem;
  private readonly rainTexture: DynamicTexture;
  private graphics: GraphicsConfig;
  private lastSkyKey = '';
  private rainOn = false;
  private elapsed = 0;

  constructor(scene: Scene, graphics: GraphicsConfig) {
    this.scene = scene;
    this.graphics = graphics;
    this.hemi = new HemisphericLight('hemi', new Vector3(0, 1, 0), scene);
    this.hemi.intensity = 0.55;
    this.hemi.groundColor = new Color3(0.22, 0.22, 0.2);
    this.sun = new DirectionalLight('sun', new Vector3(-0.4, -1, -0.35), scene);
    this.sun.intensity = 1.2;
    this.sun.position = new Vector3(30, 60, 20);
    this.fill = new DirectionalLight('fill', new Vector3(0.25, -0.45, 0.9), scene);
    this.fill.intensity = 0.5;
    this.fill.diffuse = new Color3(0.86, 0.8, 0.68);
    this.fill.specular = Color3.Black();
    this.shadow = new ShadowGenerator(1024, this.sun);
    this.shadow.useBlurExponentialShadowMap = true;
    this.shadow.blurKernel = 24;
    this.shadow.darkness = 0.28;

    this.skyTexture = new DynamicTexture('skyTexture', { width: 32, height: 256 }, scene, false);
    const skyMaterial = new StandardMaterial('skyMaterial', scene);
    skyMaterial.disableLighting = true;
    skyMaterial.emissiveTexture = this.skyTexture;
    skyMaterial.backFaceCulling = false;
    skyMaterial.specularColor = Color3.Black();
    this.sky = MeshBuilder.CreateSphere('sky', { diameter: 190, segments: 20, sideOrientation: Mesh.BACKSIDE }, scene);
    this.sky.material = skyMaterial;
    this.sky.isPickable = false;
    this.sky.infiniteDistance = true;

    const sunMaterial = new StandardMaterial('sunMaterial', scene);
    sunMaterial.disableLighting = true;
    sunMaterial.emissiveColor = Color3.FromHexString('#ffe1a1');
    sunMaterial.diffuseColor = Color3.FromHexString('#ffe1a1');
    this.sunDisc = MeshBuilder.CreateSphere('sunDisc', { diameter: 7, segments: 12 }, scene);
    this.sunDisc.material = sunMaterial;
    this.sunDisc.isPickable = false;
    this.sunDisc.infiniteDistance = true;

    const moonMaterial = new StandardMaterial('moonMaterial', scene);
    moonMaterial.disableLighting = true;
    moonMaterial.emissiveColor = new Color3(0.82, 0.86, 0.94);
    this.moonDisc = MeshBuilder.CreateSphere('moonDisc', { diameter: 4.2, segments: 10 }, scene);
    this.moonDisc.material = moonMaterial;
    this.moonDisc.isPickable = false;
    this.moonDisc.infiniteDistance = true;

    this.rainTexture = new DynamicTexture('rainTexture', { width: 16, height: 64 }, scene, false);
    const ctx = this.rainTexture.getContext() as unknown as CanvasRenderingContext2D;
    const gradient = ctx.createLinearGradient(0, 0, 0, 64);
    gradient.addColorStop(0, 'rgba(220,240,255,0)');
    gradient.addColorStop(0.3, 'rgba(220,240,255,0.7)');
    gradient.addColorStop(1, 'rgba(220,240,255,0)');
    ctx.fillStyle = gradient;
    ctx.fillRect(6, 0, 4, 64);
    this.rainTexture.hasAlpha = true;
    this.rainTexture.update(false);

    this.rain = new ParticleSystem('rain', 1600, scene);
    this.rain.particleTexture = this.rainTexture;
    this.rain.emitter = new Vector3(0, 25, 0);
    this.rain.minEmitBox = new Vector3(-40, 0, -40);
    this.rain.maxEmitBox = new Vector3(40, 0, 40);
    this.rain.minSize = 0.11;
    this.rain.maxSize = 0.28;
    this.rain.minLifeTime = 0.5;
    this.rain.maxLifeTime = 0.9;
    this.rain.emitRate = 1500;
    this.rain.direction1 = new Vector3(-0.2, -18, 0);
    this.rain.direction2 = new Vector3(0.2, -22, 0);
    this.rain.minEmitPower = 0.8;
    this.rain.maxEmitPower = 1.2;
    this.rain.gravity = new Vector3(0, -28, 0);
    this.rain.color1 = new Color4(0.82, 0.9, 1, 0.9);
    this.rain.color2 = new Color4(0.68, 0.8, 0.95, 0.8);
    this.rain.colorDead = new Color4(0.6, 0.72, 0.85, 0);
    this.rain.blendMode = ParticleSystem.BLENDMODE_STANDARD;
    this.rain.start();

    scene.fogMode = Scene.FOGMODE_EXP2;
    scene.fogDensity = 0.004;
    scene.fogColor = new Color3(0.6, 0.7, 0.7);
    scene.clearColor = new Color4(0.1, 0.14, 0.18, 1);
    this.setQuality(graphics);
  }

  setQuality(graphics: GraphicsConfig): void {
    this.graphics = graphics;
    this.scene.shadowsEnabled = graphics.shadowQuality !== 'off';
    this.rain.emitRate = graphics.quality === 'low' ? 450 : graphics.quality === 'high' ? 1400 : 900;
    this.rain.minEmitBox = new Vector3(-30, 0, -30).scale(graphics.quality === 'low' ? 0.7 : 1);
    this.rain.maxEmitBox = new Vector3(30, 0, 30).scale(graphics.quality === 'low' ? 0.7 : 1);
  }

  update(state: WorldState, deltaSeconds: number): void {
    this.elapsed += deltaSeconds;
    const hour = (state.tick % 1440) / 60;
    const { top, horizon } = skyColors(hour);
    const rain = state.weather.kind === 'rain';
    const drought = state.weather.kind === 'drought';
    if (rain) {
      top.scaleInPlace(0.55);
      horizon.scaleInPlace(0.6);
    } else if (drought) {
      horizon.copyFrom(Color3.Lerp(horizon, Color3.FromHexString('#c79a5b'), 0.45));
    }
    const key = `${Math.round(hour * 4)}:${state.weather.kind}`;
    if (key !== this.lastSkyKey) {
      this.lastSkyKey = key;
      this.paintSky(top, horizon, hour < 5.5 || hour > 20);
      this.scene.clearColor = new Color4(horizon.r * 0.55, horizon.g * 0.55, horizon.b * 0.6, 1);
    }
    this.scene.fogColor.copyFrom(horizon);
    this.scene.fogDensity = rain ? 0.011 : hour < 6 || hour > 21 ? 0.0065 : 0.0035;

    const dayAngle = ((hour - 6) / 12) * Math.PI;
    const elevation = Math.sin(dayAngle);
    const daytime = clamp01(elevation + 0.1);
    const activeCamera = this.scene.activeCamera as unknown as { target?: Vector3 } | null;
    const target = activeCamera?.target ?? Vector3.Zero();
    const sunDirection = new Vector3(
      Math.cos(dayAngle) * 0.7,
      Math.max(-0.35, elevation),
      Math.cos(dayAngle) * 0.35
    ).normalize();
    this.sun.position = target.add(sunDirection.scale(80));
    this.sun.direction = sunDirection.scale(-1);
    this.sun.intensity = (0.32 + daytime * 1.2) * (rain ? 0.55 : 1);
    const nightColor = Color3.FromHexString('#93a9d6');
    const warmColor = Color3.FromHexString('#ffb066');
    const dayColor = Color3.FromHexString('#fff4dc');
    this.sun.diffuse =
      elevation < 0.12
        ? Color3.Lerp(nightColor, warmColor, clamp01((elevation + 0.15) / 0.27))
        : Color3.Lerp(warmColor, dayColor, clamp01(elevation));
    this.sun.specular = this.sun.diffuse;
    this.hemi.intensity = (0.34 + daytime * 0.4) * (rain ? 0.8 : 1);
    this.scene.ambientColor = Color3.Lerp(
      Color3.FromHexString('#2c3340'),
      Color3.FromHexString('#4d4a3e'),
      daytime
    );
    this.hemi.diffuse.copyFrom(top);
    this.hemi.groundColor.copyFrom(horizon);
    this.hemi.groundColor.scaleInPlace(0.55);

    this.sunDisc.position = target.add(sunDirection.scale(110));
    this.sunDisc.isVisible = elevation > -0.15;
    const moonDirection = sunDirection.scale(-1);
    this.moonDisc.position = target.add(moonDirection.scale(110));
    this.moonDisc.isVisible = elevation < 0.08;

    this.sky.position.copyFrom(target);
    this.rainOn = rain;
    if (rain) {
      if (!this.rain.isStarted()) this.rain.start();
      this.rain.emitter = new Vector3(target.x, 26, target.z);
    } else if (this.rainOn) {
      this.rain.stop();
    } else {
      this.rain.stop();
    }
  }

  private paintSky(top: Color3, horizon: Color3, night: boolean): void {
    const ctx = this.skyTexture.getContext() as unknown as CanvasRenderingContext2D;
    const width = 32;
    const height = 256;
    const gradient = ctx.createLinearGradient(0, 0, 0, height);
    gradient.addColorStop(0, top.toHexString());
    gradient.addColorStop(0.55, Color3.Lerp(top, horizon, 0.55).toHexString());
    gradient.addColorStop(1, horizon.toHexString());
    ctx.fillStyle = gradient;
    ctx.fillRect(0, 0, width, height);
    if (night) {
      ctx.fillStyle = 'rgba(255,255,255,0.75)';
      for (let star = 0; star < 46; star += 1) {
        const h = hash(star * 7919);
        const x = h % width;
        const y = (h >>> 8) % Math.floor(height * 0.55);
        const size = 0.6 + ((h >>> 16) % 10) / 10;
        ctx.fillRect(x, y, size, size);
      }
    }
    this.skyTexture.update(false);
  }

  get shadowsEnabled(): boolean {
    return this.graphics.shadowQuality !== 'off';
  }

  get rainActive(): boolean {
    return this.rainOn;
  }

  get rainSystem(): ParticleSystem {
    return this.rain;
  }

  dispose(): void {
    this.rain.dispose();
    this.rainTexture.dispose();
    this.sky.dispose();
    this.skyTexture.dispose();
    this.sunDisc.dispose();
    this.moonDisc.dispose();
    this.shadow.dispose();
    this.hemi.dispose();
    this.sun.dispose();
    this.fill.dispose();
  }
}

interface FireVisual {
  root: Mesh;
  glow: Mesh;
  offset: number;
}

export class FireView {
  private readonly scene: Scene;
  private readonly visuals = new Map<string, FireVisual>();
  private readonly materials: StandardMaterial[] = [];
  private time = 0;

  constructor(scene: Scene) {
    this.scene = scene;
    for (const hex of ['#ff7a2f', '#ffb347', '#ffdd88']) {
      const material = new StandardMaterial(`fire_${hex}`, scene);
      material.disableLighting = true;
      material.emissiveColor = Color3.FromHexString(hex);
      material.diffuseColor = Color3.FromHexString(hex);
      this.materials.push(material);
    }
  }

  sync(state: WorldState): void {
    const seen = new Set<string>();
    for (const fire of state.fires) {
      seen.add(fire.id);
      if (this.visuals.has(fire.id)) continue;
      const tile =
        state.terrain[Math.min(state.height - 1, fire.y) * state.width + Math.min(state.width - 1, fire.x)];
      const ground = (tile?.height ?? 0.4) * HEIGHT_SCALE;
      const x = fire.x + 0.5 - state.width / 2;
      const z = fire.y + 0.5 - state.height / 2;
      const root = MeshBuilder.CreateSphere(`fire_${fire.id}`, { diameter: 0.55, segments: 6 }, this.scene);
      root.position = new Vector3(x, ground + 0.35, z);
      root.material = this.materials[0];
      root.isPickable = false;
      root.scaling.y = 1.5;
      const glow = MeshBuilder.CreateSphere(`fireGlow_${fire.id}`, { diameter: 1.4, segments: 6 }, this.scene);
      glow.position = new Vector3(x, ground + 0.4, z);
      glow.material = this.materials[2];
      glow.isPickable = false;
      glow.isVisible = false;
      const seed = hash(fire.x * 31 + fire.y * 17);
      this.visuals.set(fire.id, { root, glow, offset: (seed % 100) / 10 });
    }
    for (const [id, visual] of this.visuals) {
      if (seen.has(id)) continue;
      visual.root.dispose();
      visual.glow.dispose();
      this.visuals.delete(id);
    }
  }

  animate(deltaSeconds: number): void {
    this.time += deltaSeconds;
    for (const visual of this.visuals.values()) {
      const flicker = 0.8 + Math.sin(this.time * 9 + visual.offset) * 0.25;
      visual.root.scaling.x = flicker;
      visual.root.scaling.z = flicker;
      visual.root.rotation.y += deltaSeconds * 1.6;
    }
  }

  dispose(): void {
    for (const visual of this.visuals.values()) {
      visual.root.dispose();
      visual.glow.dispose();
    }
    this.visuals.clear();
    for (const material of this.materials) material.dispose();
  }
}

export class VegetationView {
  private readonly scene: Scene;
  private readonly instances: AbstractMesh[] = [];
  private readonly sources: Mesh[] = [];
  private readonly rocks: AbstractMesh[] = [];
  private signature = '';

  constructor(scene: Scene) {
    this.scene = scene;
  }

  sync(state: WorldState, density: number): void {
    const signature = `${state.terrainVersion}:${density}`;
    if (signature === this.signature) return;
    this.signature = signature;
    this.clear();
    const trunkMaterial = new StandardMaterial('trunkMaterial', this.scene);
    trunkMaterial.diffuseColor = Color3.FromHexString('#5d4430');
    trunkMaterial.specularColor = Color3.Black();
    const foliageMaterials = ['#4c7a3d', '#5d8a45', '#3f6b35'].map((hex) => {
      const material = new StandardMaterial(`foliage_${hex}`, this.scene);
      material.diffuseColor = Color3.FromHexString(hex);
      material.specularColor = new Color3(0.02, 0.02, 0.02);
      return material;
    });
    const trunkSource = MeshBuilder.CreateCylinder('treeTrunkSource', { height: 1.5, diameterTop: 0.14, diameterBottom: 0.26, tessellation: 6 }, this.scene);
    trunkSource.material = trunkMaterial;
    trunkSource.isVisible = false;
    this.sources.push(trunkSource);
    const foliageSources = foliageMaterials.map((material, index) => {
      const source = MeshBuilder.CreateSphere(`treeFoliageSource_${index}`, { diameter: 1.5, segments: 5 }, this.scene);
      source.material = material;
      source.isVisible = false;
      this.sources.push(source);
      return source;
    });
    const rockMaterial = new StandardMaterial('rockMaterial', this.scene);
    rockMaterial.diffuseColor = Color3.FromHexString('#6f6d69');
    rockMaterial.specularColor = Color3.Black();
    const rockSource = MeshBuilder.CreatePolyhedron('rockSource', { type: 1, size: 0.55 }, this.scene);
    rockSource.material = rockMaterial;
    rockSource.isVisible = false;
    this.sources.push(rockSource);

    let trees = 0;
    for (let y = 0; y < state.height; y += 1) {
      for (let x = 0; x < state.width; x += 1) {
        const index = y * state.width + x;
        const tile = state.terrain[index];
        if (!tile) continue;
        const h = hash(index * 2654435761);
        if (tile.kind === 'forest' && trees < 700) {
          if ((h & 255) / 255 > density * 0.82) continue;
          const variant = (h >>> 8) % 3;
          const jitterX = ((h >>> 12) & 15) / 15 - 0.5;
          const jitterZ = ((h >>> 16) & 15) / 15 - 0.5;
          const scale = 0.8 + ((h >>> 20) & 31) / 60;
          const ground = tile.height * HEIGHT_SCALE;
          const trunk = trunkSource.createInstance(`tree_${index}`);
          trunk.position = new Vector3(
            x + 0.5 + jitterX * 0.6 - state.width / 2,
            ground + 0.75 * scale,
            y + 0.5 + jitterZ * 0.6 - state.height / 2
          );
          trunk.scaling.set(scale, scale, scale);
          trunk.isPickable = false;
          const foliage = foliageSources[variant].createInstance(`leaf_${index}`);
          foliage.position = new Vector3(
            trunk.position.x,
            ground + 1.65 * scale,
            trunk.position.z
          );
          foliage.scaling.set(scale * 1.1, scale * 0.95, scale * 1.1);
          foliage.isPickable = false;
          this.instances.push(trunk, foliage);
          trees += 1;
        } else if (tile.kind === 'rock' && (h & 63) < 14 && this.rocks.length < 120) {
          const rock = rockSource.createInstance(`rock_${index}`);
          rock.position = new Vector3(
            x + 0.5 + (((h >>> 8) & 15) / 15 - 0.5) * 0.5 - state.width / 2,
            tile.height * HEIGHT_SCALE + 0.25,
            y + 0.5 + (((h >>> 12) & 15) / 15 - 0.5) * 0.5 - state.height / 2
          );
          const rockScale = 0.7 + ((h >>> 16) & 15) / 20;
          rock.scaling.set(rockScale, rockScale, rockScale);
          rock.isPickable = false;
          this.rocks.push(rock);
        }
      }
    }
  }

  private clear(): void {
    for (const instance of this.instances) instance.dispose();
    for (const rock of this.rocks) rock.dispose();
    for (const source of this.sources) {
      source.material?.dispose();
      source.dispose();
    }
    this.instances.length = 0;
    this.rocks.length = 0;
    this.sources.length = 0;
  }

  dispose(): void {
    this.clear();
  }
}

