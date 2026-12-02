import { mkdir, readdir, readFile, rename, stat, unlink, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { randomUUID } from 'node:crypto';
import type { Snapshot } from '@genesis/contracts';
import { createSnapshot, parseSnapshotJson, serializeSnapshot } from '@genesis/simulation';

export interface SaveMeta {
  name: string;
  savedAt: string | null;
  label: string | null;
  tick: number;
  day: number;
  population: number;
  bytes: number;
}

const NAME_PATTERN = /^[A-Za-z0-9][A-Za-z0-9 _-]{0,48}$/;

export class SaveStore {
  constructor(
    private readonly directory: string,
    private readonly maxFiles = 30,
    private readonly maxBytes = 16 * 1024 * 1024
  ) {}

  async init(): Promise<void> {
    await mkdir(this.directory, { recursive: true });
  }

  private fileFor(name: string): string {
    if (!NAME_PATTERN.test(name)) {
      throw new Error(
        'Save name must be 1-49 characters of letters, numbers, spaces, dashes or underscores.'
      );
    }
    const filename = `${name.replace(/ /g, '_')}.json`;
    const resolved = path.resolve(this.directory, filename);
    const root = path.resolve(this.directory);
    if (!resolved.startsWith(root + path.sep)) {
      throw new Error('Invalid save path.');
    }
    return resolved;
  }

  async list(): Promise<SaveMeta[]> {
    await this.init();
    const entries = await readdir(this.directory);
    const results: SaveMeta[] = [];
    for (const entry of entries) {
      if (!entry.endsWith('.json')) continue;
      const file = path.join(this.directory, entry);
      try {
        const info = await stat(file);
        if (!info.isFile()) continue;
        const text = await readFile(file, 'utf8');
        const parsed = parseSnapshotJson(text, this.maxBytes);
        if (!parsed.ok || !parsed.snapshot) continue;
        const name = entry.replace(/\.json$/, '').replace(/_/g, ' ');
        results.push({
          name,
          savedAt: parsed.snapshot.savedAt ?? null,
          label: parsed.snapshot.label ?? null,
          tick: parsed.snapshot.state.tick,
          day: Math.floor(parsed.snapshot.state.tick / 1440) + 1,
          population: parsed.snapshot.state.characters.length,
          bytes: info.size
        });
      } catch {
        continue;
      }
    }
    results.sort((a, b) => (a.savedAt && b.savedAt ? b.savedAt.localeCompare(a.savedAt) : a.name.localeCompare(b.name)));
    return results.slice(0, this.maxFiles);
  }

  async save(name: string, snapshot: Snapshot): Promise<SaveMeta> {
    await this.init();
    const file = this.fileFor(name);
    const text = serializeSnapshot(snapshot);
    if (Buffer.byteLength(text, 'utf8') > this.maxBytes) {
      throw new Error('Save is too large.');
    }
    const temporary = `${file}.tmp-${process.pid}-${randomUUID()}`;
    await writeFile(temporary, text, { encoding: 'utf8', mode: 0o600 });
    await rename(temporary, file);
    await this.prune();
    const info = await stat(file);
    return {
      name,
      savedAt: snapshot.savedAt ?? null,
      label: snapshot.label ?? null,
      tick: snapshot.state.tick,
      day: Math.floor(snapshot.state.tick / 1440) + 1,
      population: snapshot.state.characters.length,
      bytes: info.size
    };
  }

  async saveWorld(name: string, state: Parameters<typeof createSnapshot>[0], label?: string): Promise<SaveMeta> {
    return this.save(name, createSnapshot(state, label));
  }

  async load(name: string): Promise<Snapshot> {
    const file = this.fileFor(name);
    const text = await readFile(file, 'utf8');
    const parsed = parseSnapshotJson(text, this.maxBytes);
    if (!parsed.ok || !parsed.snapshot) {
      throw new Error(parsed.error ?? 'Save is corrupt.');
    }
    return parsed.snapshot;
  }

  async delete(name: string): Promise<void> {
    const file = this.fileFor(name);
    await unlink(file);
  }

  private async prune(): Promise<void> {
    const entries = await this.list();
    if (entries.length <= this.maxFiles) return;
    for (const entry of entries.slice(this.maxFiles)) {
      try {
        await unlink(this.fileFor(entry.name));
      } catch {
        // Best effort; keep the newest saves.
      }
    }
  }
}
