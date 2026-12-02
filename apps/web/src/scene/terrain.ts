import {
  Color3,
  DynamicTexture,
  Material,
  Mesh,
  MeshBuilder,
  Scene,
  StandardMaterial,
  Texture,
  Vector3,
  VertexBuffer,
  VertexData
} from '@babylonjs/core';
import type { Position, TerrainKind, WorldState } from '@genesis/contracts';

export const HEIGHT_SCALE = 2.1;

const TERRAIN_COLORS: Record<TerrainKind, [number, number, number]> = {
  grass: [0.4, 0.56, 0.29],
  forest: [0.24, 0.38, 0.22],
  water: [0.15, 0.29, 0.34],
  road: [0.6, 0.51, 0.37],
  farm: [0.61, 0.51, 0.25],
  rock: [0.42, 0.41, 0.4],
  sand: [0.71, 0.62, 0.42]
};

function noise(x: number, y: number): number {
  return (((x * 374761393 + y * 668265263) ^ 0x5bf03635) >>> 0) / 4294967295;
}

function clamp(value: number, min: number, max: number): number {
  return value < min ? min : value > max ? max : value;
}

export class TerrainView {
  readonly mesh: Mesh;
  readonly water: Mesh;
  private readonly scene: Scene;
  private readonly texture: DynamicTexture;
  private readonly waterTexture: DynamicTexture;
  private readonly material: StandardMaterial;
  private readonly waterMaterial: StandardMaterial;
  private width = 64;
  private height = 64;
  private lastVersion = -1;
  private elapsed = 0;

  constructor(scene: Scene, state: WorldState) {
    this.scene = scene;
    this.width = state.width;
    this.height = state.height;
    this.mesh = MeshBuilder.CreateGround(
      'terrain',
      { width: state.width, height: state.height, subdivisions: state.width, updatable: true },
      scene
    );
    this.mesh.isPickable = true;
    this.mesh.receiveShadows = true;
    this.mesh.metadata = { terrain: true };

    this.texture = new DynamicTexture('terrainTexture', { width: 512, height: 512 }, scene, false);
    this.material = new StandardMaterial('terrainMaterial', scene);
    this.material.diffuseTexture = this.texture;
    this.material.specularColor = Color3.Black();
    this.material.ambientColor = new Color3(1, 1, 1);
    this.material.emissiveColor = new Color3(0.045, 0.05, 0.04);
    this.mesh.material = this.material;

    this.water = MeshBuilder.CreateGround(
      'water',
      { width: state.width, height: state.height, subdivisions: 1 },
      scene
    );
    this.water.isPickable = false;
    this.water.receiveShadows = false;
    this.waterTexture = new DynamicTexture('waterTexture', { width: 128, height: 128 }, scene, false);
    this.paintWaterTexture();
    this.waterTexture.wrapU = Texture.WRAP_ADDRESSMODE;
    this.waterTexture.wrapV = Texture.WRAP_ADDRESSMODE;
    this.waterTexture.uScale = 5;
    this.waterTexture.vScale = 5;
    this.waterMaterial = new StandardMaterial('waterMaterial', scene);
    this.waterMaterial.diffuseTexture = this.waterTexture;
    this.waterMaterial.diffuseColor = new Color3(0.35, 0.62, 0.68);
    this.waterMaterial.specularColor = new Color3(0.7, 0.8, 0.85);
    this.waterMaterial.specularPower = 96;
    this.waterMaterial.emissiveColor = new Color3(0.03, 0.08, 0.1);
    this.waterMaterial.alpha = 0.74;
    this.waterMaterial.backFaceCulling = false;
    this.waterMaterial.transparencyMode = Material.MATERIAL_ALPHABLEND;
    this.water.material = this.waterMaterial;
    this.water.position.y = 0.16 * HEIGHT_SCALE + 0.05;

    this.sync(state);
  }

  private paintWaterTexture(): void {
    const ctx = this.waterTexture.getContext() as unknown as CanvasRenderingContext2D;
    const size = 128;
    const gradient = ctx.createLinearGradient(0, 0, size, size);
    gradient.addColorStop(0, 'rgba(255,255,255,0.10)');
    gradient.addColorStop(0.45, 'rgba(255,255,255,0.03)');
    gradient.addColorStop(0.7, 'rgba(255,255,255,0.12)');
    gradient.addColorStop(1, 'rgba(255,255,255,0.04)');
    ctx.fillStyle = '#3a7c88';
    ctx.fillRect(0, 0, size, size);
    ctx.fillStyle = gradient;
    ctx.fillRect(0, 0, size, size);
    ctx.strokeStyle = 'rgba(230,250,255,0.18)';
    ctx.lineWidth = 1;
    for (let i = 0; i < 8; i += 1) {
      ctx.beginPath();
      const y = (i / 8) * size + 4;
      ctx.moveTo(0, y);
      for (let x = 0; x <= size; x += 8) {
        ctx.lineTo(x, y + Math.sin((x + i * 13) / 9) * 2);
      }
      ctx.stroke();
    }
    this.waterTexture.update(false);
  }

  sync(state: WorldState): void {
    if (state.terrainVersion !== this.lastVersion) {
      this.lastVersion = state.terrainVersion;
      this.width = state.width;
      this.height = state.height;
      this.updateHeights(state);
      this.paintTexture(state);
    }
    this.water.position.y = 0.16 * HEIGHT_SCALE + 0.05;
  }

  private updateHeights(state: WorldState): void {
    const positions = this.mesh.getVerticesData(VertexBuffer.PositionKind);
    if (!positions) return;
    const subdivisions = this.width;
    const step = (this.width - 1) / subdivisions;
    for (let row = 0; row <= subdivisions; row += 1) {
      const ty = clamp(row * step, 0, this.height - 1);
      const y0 = Math.floor(ty);
      const y1 = Math.min(this.height - 1, y0 + 1);
      const fy = ty - y0;
      for (let column = 0; column <= subdivisions; column += 1) {
        const index = (row * (subdivisions + 1) + column) * 3;
        const tx = clamp(column * step, 0, this.width - 1);
        const x0 = Math.floor(tx);
        const x1 = Math.min(this.width - 1, x0 + 1);
        const fx = tx - x0;
        const h00 = state.terrain[y0 * this.width + x0]?.height ?? 0.4;
        const h10 = state.terrain[y0 * this.width + x1]?.height ?? 0.4;
        const h01 = state.terrain[y1 * this.width + x0]?.height ?? 0.4;
        const h11 = state.terrain[y1 * this.width + x1]?.height ?? 0.4;
        const top = h00 * (1 - fx) + h10 * fx;
        const bottom = h01 * (1 - fx) + h11 * fx;
        const height = top * (1 - fy) + bottom * fy;
        positions[index + 1] = height * HEIGHT_SCALE;
      }
    }
    this.mesh.updateVerticesData(VertexBuffer.PositionKind, positions as number[], false, false);
    const indices = this.mesh.getIndices();
    if (indices) {
      const normals: number[] = [];
      VertexData.ComputeNormals(positions as number[], indices, normals);
      this.mesh.updateVerticesData(VertexBuffer.NormalKind, normals, false, false);
    }
    this.mesh.refreshBoundingInfo();
  }

  private paintTexture(state: WorldState): void {
    const ctx = this.texture.getContext() as unknown as CanvasRenderingContext2D;
    const size = 512;
    const tileSize = size / state.width;
    for (let y = 0; y < state.height; y += 1) {
      for (let x = 0; x < state.width; x += 1) {
        const tile = state.terrain[y * state.width + x];
        if (!tile) continue;
        let [r, g, b] = TERRAIN_COLORS[tile.kind] ?? TERRAIN_COLORS.grass;
        if (tile.kind === 'grass' || tile.kind === 'farm') {
          const fertility = clamp(tile.fertility / 100, 0, 1);
          r = r * (0.82 + fertility * 0.3);
          g = g * (0.8 + fertility * 0.42);
          b = b * (0.85 + fertility * 0.1);
        }
        const variation = 0.9 + noise(x, y) * 0.2;
        r = clamp(r * variation, 0, 1);
        g = clamp(g * variation, 0, 1);
        b = clamp(b * variation, 0, 1);
        ctx.fillStyle = `rgb(${Math.round(r * 255)},${Math.round(g * 255)},${Math.round(b * 255)})`;
        ctx.fillRect(x * tileSize, y * tileSize, Math.ceil(tileSize), Math.ceil(tileSize));
      }
    }
    this.texture.update(false);
  }

  tileHeight(state: WorldState, x: number, y: number): number {
    const tile = state.terrain[y * state.width + x];
    return (tile?.height ?? 0.4) * HEIGHT_SCALE;
  }

  heightAt(state: WorldState, pos: Position): number {
    return this.tileHeight(state, clamp(pos.x, 0, state.width - 1), clamp(pos.y, 0, state.height - 1));
  }

  worldPosition(state: WorldState, pos: Position): Vector3 {
    return new Vector3(
      pos.x + 0.5 - state.width / 2,
      this.heightAt(state, pos) + 0.02,
      pos.y + 0.5 - state.height / 2
    );
  }

  worldToTile(point: Vector3, state: WorldState): Position {
    return {
      x: clamp(Math.floor(point.x + state.width / 2), 0, state.width - 1),
      y: clamp(Math.floor(point.z + state.height / 2), 0, state.height - 1)
    };
  }

  animate(deltaSeconds: number): void {
    this.elapsed += deltaSeconds;
    this.waterTexture.uOffset = (this.waterTexture.uOffset + deltaSeconds * 0.006) % 1;
    this.waterTexture.vOffset = (this.waterTexture.vOffset + deltaSeconds * 0.003) % 1;
    this.waterMaterial.alpha = 0.72 + Math.sin(this.elapsed * 0.8) * 0.02;
  }

  dispose(): void {
    this.mesh.dispose();
    this.water.dispose();
    this.material.dispose();
    this.waterMaterial.dispose();
    this.texture.dispose();
    this.waterTexture.dispose();
  }
}
