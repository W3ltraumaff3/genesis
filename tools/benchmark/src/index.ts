/**
 * Headless multi-seed benchmark. Runs the pure simulation without rendering,
 * network or inference and reports aggregate metrics plus invariant failures.
 *
 * Usage:
 *   npm run benchmark -- --seeds 20 --days 30 --preset new-beginnings
 */
import { writeFileSync } from 'node:fs';
import path from 'node:path';
import {
  checkInvariants,
  computeMetrics,
  metricsToRow,
  runHeadless
} from '@genesis/simulation';
import { DIFFICULTY_PRESETS, hashWorldState, type PresetId } from '@genesis/contracts';

interface Args {
  seeds: number;
  startSeed: number;
  days: number;
  preset: PresetId;
  population: number;
  out: string | null;
  json: boolean;
}

function parseArgs(argv: string[]): Args {
  const args: Args = {
    seeds: 10,
    startSeed: 1,
    days: 30,
    preset: 'new-beginnings',
    population: 30,
    out: null,
    json: false
  };
  for (let index = 0; index < argv.length; index += 1) {
    const token = argv[index];
    const [flag, inline] = token.split('=', 2);
    const value = inline ?? argv[index + 1];
    const consume = (): void => {
      if (!inline && value !== undefined) index += 1;
    };
    switch (flag) {
      case '--seeds':
        args.seeds = Math.max(1, Number(value) || args.seeds);
        consume();
        break;
      case '--start-seed':
        args.startSeed = Math.max(0, Number(value) || args.startSeed);
        consume();
        break;
      case '--days':
        args.days = Math.max(1, Number(value) || args.days);
        consume();
        break;
      case '--preset':
        if (value && (DIFFICULTY_PRESETS as readonly string[]).includes(value)) {
          args.preset = value as PresetId;
        }
        consume();
        break;
      case '--population':
        args.population = Math.max(5, Number(value) || args.population);
        consume();
        break;
      case '--out':
        args.out = value ?? null;
        consume();
        break;
      case '--json':
        args.json = true;
        break;
      default:
        break;
    }
  }
  return args;
}

function average(values: number[]): number {
  if (values.length === 0) return 0;
  return values.reduce((sum, value) => sum + value, 0) / values.length;
}

function main(): number {
  const args = parseArgs(process.argv.slice(2));
  const startedAt = performance.now();
  const runs: Array<Record<string, number | string>> = [];
  const failures: Array<{ seed: number; errors: string[] }> = [];
  const dailyRows: Array<Record<string, string | number>> = [];
  const finalMetrics: Array<ReturnType<typeof computeMetrics>> = [];

  for (let offset = 0; offset < args.seeds; offset += 1) {
    const seed = args.startSeed + offset;
    const result = runHeadless({
      seed,
      preset: args.preset,
      population: args.population,
      days: args.days
    });
    const errors = checkInvariants(result.state, { conservation: true });
    if (errors.length > 0) failures.push({ seed, errors });
    const final = computeMetrics(result.state);
    finalMetrics.push(final);
    const row = metricsToRow(final);
    runs.push({ seed, ...row, hash: hashWorldState(result.state), invariants: errors.length });
    for (const metrics of result.metrics) dailyRows.push({ seed, ...metricsToRow(metrics) });
    if (!args.json) {
      process.stdout.write(
        `seed ${String(seed).padStart(4)}  health ${row.health}  hunger ${row.hunger}  ` +
          `food ${row.food}  money ${row.money}  happiness ${row.happiness}  ` +
          `invariants ${errors.length}\n`
      );
    }
  }

  const summary = {
    preset: args.preset,
    seeds: args.seeds,
    startSeed: args.startSeed,
    days: args.days,
    population: args.population,
    elapsedMs: Math.round(performance.now() - startedAt),
    invariantFailures: failures,
    aggregate: {
      population: average(finalMetrics.map((metrics) => metrics.population)),
      health: average(finalMetrics.map((metrics) => metrics.averageNeeds.health)),
      hunger: average(finalMetrics.map((metrics) => metrics.averageNeeds.hunger)),
      happiness: average(finalMetrics.map((metrics) => metrics.averageHappiness)),
      food: average(finalMetrics.map((metrics) => metrics.goods.food)),
      marketFood: average(finalMetrics.map((metrics) => metrics.marketInventory.food)),
      money: average(finalMetrics.map((metrics) => metrics.totalMoney)),
      belief: average(finalMetrics.map((metrics) => metrics.averageBelief)),
      fear: average(finalMetrics.map((metrics) => metrics.averageFear)),
      openPrayers: average(finalMetrics.map((metrics) => metrics.openPrayers))
    }
  };

  const output = args.json
    ? JSON.stringify({ summary, runs, daily: dailyRows }, null, 2)
    : `${JSON.stringify(summary.aggregate, null, 2)}\n`;

  if (args.out) {
    writeFileSync(path.resolve(process.cwd(), args.out), output, 'utf8');
    console.log(`Wrote ${args.out}`);
  } else {
    process.stdout.write(`${output}\n`);
  }

  if (failures.length > 0) {
    console.error(
      `Invariant failures in ${failures.length} run(s): ${failures
        .slice(0, 5)
        .map((failure) => failure.seed)
        .join(', ')}`
    );
    return 1;
  }
  return 0;
}

process.exitCode = main();
