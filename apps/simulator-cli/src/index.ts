#!/usr/bin/env node
/**
 * Headless GENESIS runner. No rendering, network or inference by default.
 * Produces reproducible metrics and verifies replays.
 */
import { readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import {
  createSnapshot,
  checkInvariants,
  computeMetrics,
  metricsToRow,
  replayWorld,
  runHeadless,
  serializeSnapshot
} from '@genesis/simulation';
import {
  DIFFICULTY_PRESETS,
  hashWorldState,
  replayFileSchema,
  type PresetId
} from '@genesis/contracts';

interface CliArgs {
  days: number;
  seed: number;
  preset: PresetId;
  population: number;
  width: number;
  height: number;
  json: boolean;
  csv: boolean;
  strict: boolean;
  replay: string | null;
  out: string | null;
  snapshot: string | null;
  help: boolean;
}

function parseNumber(value: string | undefined, fallback: number): number {
  if (value === undefined) return fallback;
  const parsed = Number(value);
  return Number.isFinite(parsed) ? parsed : fallback;
}

function parseArgs(argv: string[]): CliArgs {
  const args: CliArgs = {
    days: 7,
    seed: 42,
    preset: 'new-beginnings',
    population: 30,
    width: 64,
    height: 64,
    json: false,
    csv: false,
    strict: false,
    replay: null,
    out: null,
    snapshot: null,
    help: false
  };
  for (let i = 0; i < argv.length; i += 1) {
    const token = argv[i];
    const [flag, inline] = token.split('=', 2);
    const value = inline ?? argv[i + 1];
    switch (flag) {
      case '--days':
        args.days = Math.max(0, Math.round(parseNumber(value, args.days)));
        if (!inline) i += 1;
        break;
      case '--seed':
        args.seed = Math.max(0, Math.round(parseNumber(value, args.seed)));
        if (!inline) i += 1;
        break;
      case '--preset':
        if (value && (DIFFICULTY_PRESETS as readonly string[]).includes(value)) {
          args.preset = value as PresetId;
        }
        if (!inline) i += 1;
        break;
      case '--population':
        args.population = Math.max(1, Math.round(parseNumber(value, args.population)));
        if (!inline) i += 1;
        break;
      case '--width':
        args.width = Math.max(32, Math.round(parseNumber(value, args.width)));
        if (!inline) i += 1;
        break;
      case '--height':
        args.height = Math.max(32, Math.round(parseNumber(value, args.height)));
        if (!inline) i += 1;
        break;
      case '--json':
        args.json = true;
        break;
      case '--csv':
        args.csv = true;
        break;
      case '--strict':
        args.strict = true;
        break;
      case '--replay':
        args.replay = value ?? null;
        if (!inline) i += 1;
        break;
      case '--out':
        args.out = value ?? null;
        if (!inline) i += 1;
        break;
      case '--snapshot':
        args.snapshot = value ?? null;
        if (!inline) i += 1;
        break;
      case '--help':
      case '-h':
        args.help = true;
        break;
      default:
        break;
    }
  }
  return args;
}

function helpText(): string {
  return `GENESIS headless simulator

Usage:
  npm run sim -- [options]

Options:
  --days <n>        Simulated days (default 7)
  --seed <n>        World seed (default 42)
  --preset <id>     ${DIFFICULTY_PRESETS.join(', ')}
  --population <n>  Inhabitants (default 30)
  --width <n>       World width, 32-128 (default 64)
  --height <n>      World height, 32-128 (default 64)
  --strict          Check invariants after every tick (slow)
  --json            Print JSON instead of a table
  --csv             Print CSV metrics rows
  --out <file>      Write JSON or CSV output to a file
  --snapshot <file> Write the final world snapshot
  --replay <file>   Verify a recorded replay file
  --help            Show this help

The offline simulation is always used; AI is disabled in this runner.`;
}

function formatTable(rows: Array<Record<string, string | number>>): string {
  if (rows.length === 0) return '';
  const columns = Object.keys(rows[0]);
  const widths = columns.map((column) =>
    Math.max(column.length, ...rows.map((row) => String(row[column] ?? '').length))
  );
  const header = columns.map((column, index) => column.padEnd(widths[index])).join('  ');
  const separator = widths.map((width) => '-'.repeat(width)).join('  ');
  const body = rows.map((row) =>
    columns.map((column, index) => String(row[column] ?? '').padEnd(widths[index])).join('  ')
  );
  return [header, separator, ...body].join('\n');
}

function main(): number {
  const args = parseArgs(process.argv.slice(2));
  if (args.help) {
    console.log(helpText());
    return 0;
  }

  if (args.replay) {
    const filePath = path.resolve(process.cwd(), args.replay);
    let parsedJson: unknown;
    try {
      parsedJson = JSON.parse(readFileSync(filePath, 'utf8'));
    } catch (error) {
      console.error(`Could not read replay: ${error instanceof Error ? error.message : error}`);
      return 1;
    }
    const parsed = replayFileSchema.safeParse(parsedJson);
    if (!parsed.success) {
      console.error(`Invalid replay file: ${parsed.error.issues[0]?.message ?? 'unknown'}`);
      return 1;
    }
    const result = replayWorld(parsed.data);
    if (!result.ok) {
      console.error(`Replay mismatch: ${result.error}`);
      return 1;
    }
    console.log(
      `Replay OK — ${result.applied} commands, final tick ${parsed.data.finalTick}, hash ${result.hash}`
    );
    return 0;
  }

  const result = runHeadless({
    days: args.days,
    seed: args.seed,
    preset: args.preset,
    population: args.population,
    width: args.width,
    height: args.height,
    strict: args.strict
  });
  const rows = result.metrics.map(metricsToRow);
  const invariants = checkInvariants(result.state, { conservation: true });
  const finalHash = hashWorldState(result.state);
  const finalMetrics = computeMetrics(result.state);

  if (args.json) {
    const payload = {
      seed: args.seed,
      preset: args.preset,
      population: args.population,
      days: args.days,
      elapsedMs: Math.round(result.elapsedMs),
      finalHash,
      invariants,
      final: finalMetrics,
      daily: result.metrics
    };
    const text = JSON.stringify(payload, null, 2);
    if (args.out) {
      writeFileSync(path.resolve(process.cwd(), args.out), text, 'utf8');
      console.log(`Wrote ${args.out}`);
    } else {
      console.log(text);
    }
  } else if (args.csv) {
    const columns = Object.keys(rows[0] ?? {});
    const text = [
      columns.join(','),
      ...rows.map((row) => columns.map((column) => row[column]).join(','))
    ].join('\n');
    if (args.out) {
      writeFileSync(path.resolve(process.cwd(), args.out), `${text}\n`, 'utf8');
      console.log(`Wrote ${args.out}`);
    } else {
      console.log(text);
    }
  } else {
    console.log(
      `GENESIS headless — seed ${args.seed}, preset ${args.preset}, ${args.population} people, ${args.days} days`
    );
    console.log(formatTable(rows));
    console.log('');
    console.log(
      `Final: ${finalMetrics.population} people, ` +
        `health ${finalMetrics.averageNeeds.health}, ` +
        `hunger ${finalMetrics.averageNeeds.hunger}, ` +
        `food ${finalMetrics.goods.food}, ` +
        `money ${finalMetrics.totalMoney}, ` +
        `open prayers ${finalMetrics.openPrayers}`
    );
    console.log(`Elapsed ${Math.round(result.elapsedMs)} ms · hash ${finalHash}`);
    if (invariants.length > 0) {
      console.error(`Invariant violations (${invariants.length}):`);
      for (const violation of invariants.slice(0, 10)) console.error(`- ${violation}`);
    }
  }

  if (args.snapshot) {
    const snapshot = createSnapshot(result.state, `cli seed ${args.seed}`);
    writeFileSync(
      path.resolve(process.cwd(), args.snapshot),
      serializeSnapshot(snapshot),
      'utf8'
    );
    console.log(`Wrote snapshot ${args.snapshot}`);
  }

  return invariants.length === 0 ? 0 : 1;
}

process.exitCode = main();
