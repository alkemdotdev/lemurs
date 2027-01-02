// Run with Node 24. Every plotted interval covers the pictures the profiler counted.
import { execFileSync } from 'node:child_process';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import smb1 from '../Lemurs/NES/Games/SMB1/runs.json' with { type: 'json' };

const engineNames = {
  lean: 'Lemurs Lean',
  native: 'Lemurs native',
  fast: 'Lemurs fast',
  batched: 'Lemurs fast', // The name in profiles from before the rename.
  compare: 'Lemurs Lean + native',
  'compare-fast': 'Lemurs Lean + fast',
  'compare-batched': 'Lemurs Lean + fast',
};
function knownEngine(engine: unknown): engine is keyof typeof engineNames {
  return typeof engine === 'string' && Object.hasOwn(engineNames, engine);
}

type Batch = { first: number; last: number; advance_ns: number; judge_ns: number };
type Profile = {
  version: 1;
  engine: keyof typeof engineNames;
  recording: string;
  headless: boolean;
  pictures: number;
  batch_size: number;
  batches: Batch[];
};

function object(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== 'object' || Array.isArray(value)) throw Error('Expected an object');
  return value as Record<string, unknown>;
}

function integer(value: unknown, name: string, min = 1): number {
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < min) {
    throw Error(`Expected ${name} to be an integer of at least ${min}`);
  }
  return value;
}

export function readProfile(raw: unknown): Profile {
  const p = object(raw);
  if (p.version !== 1) throw Error('Expected profile version 1');
  const { engine, recording } = p;
  if (!knownEngine(engine)) throw Error('Unknown engine');
  if (typeof recording !== 'string' || !/^[A-Za-z0-9][A-Za-z0-9_-]{0,25}$/.test(recording)) {
    throw Error('Expected a short recording ID');
  }
  const headless = p.headless === undefined ? false : p.headless;
  if (typeof headless !== 'boolean') throw Error('Expected a boolean headless setting');
  const pictures = integer(p.pictures, 'pictures');
  const batch_size = integer(p.batch_size, 'batch_size');
  if (!Array.isArray(p.batches) || p.batches.length !== Math.ceil(pictures / batch_size)) {
    throw Error('Batch count does not match picture count');
  }
  let elapsed = 0;
  const batches = p.batches.map((value, i) => {
    const b = object(value);
    const first = i * batch_size + 1;
    const last = Math.min(first + batch_size - 1, pictures);
    if (b.first !== first || b.last !== last)
      throw Error(`Expected pictures ${first}–${last} in batch ${i + 1}`);
    const advance_ns = integer(b.advance_ns, 'advance_ns', 0);
    const judge_ns = integer(b.judge_ns, 'judge_ns', 0);
    if (advance_ns + judge_ns === 0) throw Error(`Batch ${i + 1} has zero measured time`);
    elapsed = integer(elapsed + advance_ns + judge_ns, 'total nanoseconds');
    return { first, last, advance_ns, judge_ns };
  });
  return { version: 1, engine, recording, headless, pictures, batch_size, batches };
}

const count = (n: number) => n.toLocaleString('en-US');
const size = (b: Batch) => b.last - b.first + 1;
const speed = (b: Batch) => (1e9 * size(b)) / (b.advance_ns + b.judge_ns);
const goal = (10 * 39_375_000) / 655_171; // Nominal NTSC frames/s at 10× real time.
const range = (b: Batch) =>
  b.first === b.last ? `Frame ${count(b.first)}` : `Frames ${count(b.first)}–${count(b.last)}`;
const rate = (n: number) =>
  `${n > 0 && n < 10 ? compact(n) : n >= 1e6 ? compact(n / 1e6) + 'M' : count(Math.round(n))} frames/s`;
const compact = (n: number) => (n === 0 ? '0' : Number(n.toPrecision(3)).toString());
const average = (ns: number) =>
  ns < 1000 ? compact(ns) + 'ns' : ns < 1e6 ? compact(ns / 1e3) + 'µs' : compact(ns / 1e6) + 'ms';
function duration(ns: number) {
  const ms = Math.round(ns / 1e6);
  if (ms === 0) return ns === 0 ? '0ms' : '<1ms';
  if (ms < 1000) return ms + 'ms';
  const hours = Math.floor(ms / 3_600_000);
  const minutes = Math.floor(ms / 60_000) % 60;
  return (
    (hours ? hours + 'h' : '') +
    (hours || minutes ? minutes + 'm' : '') +
    ((ms % 60_000) / 1000).toFixed(3) +
    's'
  );
}
function share(part: number, total: number) {
  if (part === 0 || part === total) return part ? '100%' : '0%';
  const pct = (100 * part) / total;
  return pct < 0.01 ? '<0.01%' : pct > 99.99 ? '>99.99%' : pct.toFixed(2) + '%';
}

const paper = '#d7bf9e',
  ink = '#30221f',
  cover = '#211b19',
  cream = '#f0d6ad';
const teal = '#34565b',
  red = '#792f24',
  ochre = '#c18f45';
const xml = (v: string) => v.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
const pos = (n: number) => Number(n.toFixed(3));
function label(x: number, y: number, value: string, font = 19, color = ink, anchor = 'start', bold = false) {
  return `<text x="${pos(x)}" y="${pos(y)}" fill="${color}" font-size="${font}" text-anchor="${anchor}"${bold ? ' font-weight="bold"' : ''}>${xml(value)}</text>`;
}
// Recording IDs are part of the data. Use the names readers know in the charts.
const registry = JSON.parse(execFileSync('cargo', [
  'run', '--quiet', '--locked', '-p', 'lemurs-workspace', '--bin', 'lemurs-registry',
], { cwd: new URL('../', import.meta.url), encoding: 'utf8' }));
const rules: Record<string, { display_name: string }> = registry.platforms.nes.games.smb1.categories;
const names = new Map(Object.entries(rules).map(([id, rule]) => [id, rule.display_name]));
const categories = new Map(smb1.runs.filter(r => r.replay).map(r => [r.id, names.get(r.metric)]));
type Trial = 'median' | 'earlier' | 'single';

function sheet(
  p: Profile,
  trial: Trial,
  metric: string,
  stat: string,
  caption: string,
  height: number,
  body: string,
) {
  const engine = engineNames[p.engine];
  const category = categories.get(p.recording);
  const subject = category ? `Super Mario Bros. ${category}` : 'NES emulator';
  const output = p.headless ? 'Headless' : 'Full video';
  const context = `NTSC NES · ${engine} · ${output}`;
  const subtitle = trial === 'earlier' ? context + ' · Earlier run under load' : context;
  const description = p.headless
    ? 'Lean checks the finish in headless mode.'
    : 'The engine renders every frame.';
  const outputNote = p.headless && category ? 'RAM + 24 video rows at the finish · ' : '';
  const trialName = trial === 'median' ? 'Median trial of 3' : 'One run';
  const heading = `${subject} replay ${metric}`;
  const font = Math.min(36, 1230 / heading.length);
  const scope = `${trialName} · ${count(p.pictures)} frame${p.pictures === 1 ? '' : 's'} · ${outputNote}Excludes movie decoding and result output`;
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1080 ${height}" width="1080" height="${height}" role="img" aria-labelledby="title description" font-family="Chivo,Arial,sans-serif">
<title id="title">${xml(heading)} · ${xml(subtitle)}</title>
<desc id="description">${xml(scope)}. ${xml(caption)} ${xml(stat)}. ${description} Each point averages up to ${p.batch_size} frames. The first interval includes any wait for the engine.</desc>
<rect width="1080" height="${height}" fill="${paper}"/>
<rect width="1080" height="112" fill="${cover}"/>
<g font-family="Fraunces,Georgia,serif">
${label(36, 53, heading, font, cream, 'start', true)}
${label(1044, 53, stat, 31, cream, 'end', true)}
</g>
${label(37, 89, subtitle + (metric === 'time' ? ' · Emulation and finish checks' : ''), 19, cream)}
${label(1044, 89, caption, 19, cream, 'end')}
${[ochre, '#b46233', '#a54636', '#793f49', '#425f65']
  .map((fill, i) => `<path d="M${i * 216} 115h216" stroke="${fill}" stroke-width="6"/>`)
  .join('')}
${body}
${label(36, height - 25, scope, 18)}
</svg>\n`;
}

// The widths reflect actual picture counts, including a partial last batch.
// A step chart preserves measured means without inventing per-picture samples.
function plot(
  p: Profile,
  values: number[],
  top: number,
  bottom: number,
  line: string,
  format: (v: number) => string,
  divisions: number,
  target?: number,
) {
  const left = 185,
    right = 1040;
  const x = (i: number) => pos(left + ((right - left) * i) / p.pictures);
  const maximum = values.reduce((a, b) => Math.max(a, b), target ?? 0);
  const unit = 10 ** Math.floor(Math.log10((maximum || 1) / divisions));
  const step = (Math.ceil((maximum / divisions / unit) * 2) / 2) * unit || 1;
  const y = (v: number) => pos(bottom - ((bottom - top) * v) / (divisions * step));
  let svg = '';
  for (let i = 0; i <= divisions; i++) {
    const h = y(i * step);
    svg += `<path d="M${left} ${h}H${right}" stroke="${ink}" opacity="${i ? '.25' : '.8'}"/>`;
    svg += label(left - 15, h + 6, format(i * step), 18, ink, 'end');
  }
  const ticks = Math.min(p.pictures - 1, 4);
  for (let i = 0; i <= ticks; i++) {
    const index = ticks ? Math.round((i * (p.pictures - 1)) / ticks) : 0;
    const xx = x(i === ticks && i > 0 ? p.pictures : index);
    svg += label(
      xx,
      bottom + 30,
      'Frame ' + count(index + 1),
      18,
      ink,
      i === 0 ? 'start' : i === ticks ? 'end' : 'middle',
    );
  }
  const steps = p.batches.map((b, i) => `V${y(values[i])}H${x(b.last)}`).join('');
  const path = `M${left} ${y(values[0])}` + steps;
  svg += `<path d="${path}V${bottom}H${left}Z" fill="${line}" opacity=".14"/>
<path d="${path}" stroke="${line}" stroke-width="2.6" fill="none" stroke-linejoin="round"/>`;
  if (target) {
    svg += `<path d="M${left} ${y(target)}H${right}" stroke="${red}" stroke-width="2.6" stroke-dasharray="9 6"/>`;
  }
  return svg;
}

function timeline(p: Profile, total: number, trial: Trial) {
  const rates = p.batches.map(speed);
  const slowest = p.batches.reduce((a, b) => (speed(a) <= speed(b) ? a : b));
  const passed = rates.filter((n) => n >= goal).length;
  const target = rates.some((n) => n >= goal / 2) ? goal : undefined;
  const key = target ? '10× real time ≈ 601 frames/s' : '10× real time ≈ 601 frames/s above scale';
  const group =
    p.pictures === 1 || p.batch_size === 1
      ? '1 frame'
      : 'up to ' + count(Math.min(p.pictures, p.batch_size)) + ' frames';
  return sheet(
    p,
    trial,
    'speed',
    rate((1e9 * p.pictures) / total),
    'Overall average',
    536,
    `
<path d="M36 154h38" stroke="${teal}" stroke-width="4"/>
${label(87, 161, 'Average over ' + group)}
${target ? `<path d="M688 154h38" stroke="${red}" stroke-width="3" stroke-dasharray="9 5"/>` : ''}
${label(1044, 161, key, 19, red, 'end', true)}
${plot(p, rates, 197, 379, teal, rate, 4, target)}
<path d="M36 435H1044" stroke="${ink}" opacity=".6"/>
${label(36, 471, 'Slowest · ' + range(slowest) + ' · ' + rate(speed(slowest)), 19, ink, 'start', true)}
${label(1044, 471, count(passed) + ' of ' + count(rates.length) + (rates.length === 1 ? ' interval' : ' intervals') + ' reached 10×', 19, red, 'end', true)}`,
  );
}

function breakdown(p: Profile, advance: number, judge: number, trial: Trial) {
  const total = advance + judge;
  const width = pos((1008 * advance) / total);
  const row = (name: string, value: number, fill: string, y: number) =>
    [
      `<rect x="36" y="${y - 15}" width="16" height="16" fill="${fill}"/>`,
      label(65, y, name, 21, ink, 'start', true),
      label(615, y, duration(value), 21, ink, 'end'),
      label(860, y, average(value / p.pictures), 21, ink, 'end'),
      label(1044, y, share(value, total), 21, fill, 'end', true),
    ].join('');
  return sheet(
    p,
    trial,
    'time',
    duration(total),
    'Total wall time',
    570,
    `
<rect x="36" y="145" width="1008" height="22" fill="${red}"/>
<rect x="36" y="145" width="${width}" height="22" fill="${teal}"/>
${label(36, 201, 'Task')}${label(615, 201, 'Total', 19, ink, 'end')}
${label(860, 201, 'Per frame', 19, ink, 'end')}${label(1044, 201, 'Share', 19, ink, 'end')}
<path d="M36 213H1044M36 262H1044M36 312H1044" stroke="${ink}" opacity=".5"/>
${row('Emulation and data transfer', advance, teal, 246)}
${row('Finish checks in Lean', judge, red, 295)}
${label(36, 353, 'Finish checks per frame', 24, ink, 'start', true)}
${label(1044, 353, `Averages of up to ${count(p.batch_size)} frames`, 18, red, 'end')}
${plot(
  p,
  p.batches.map((b) => b.judge_ns / size(b)),
  388,
  471,
  red,
  average,
  2,
)}`,
  );
}

export function render(raw: unknown, trial: Trial = 'single') {
  const p = readProfile(raw);
  const advance = p.batches.reduce((s, b) => s + b.advance_ns, 0);
  const judge = p.batches.reduce((s, b) => s + b.judge_ns, 0);
  let elapsed = 0;
  // The profiler reports totals, without per-stage timestamps. Emit one
  // complete event per batch with the disjoint costs as arguments.
  const events = p.batches.map((b) => {
    const duration = b.advance_ns + b.judge_ns;
    const event = {
      pid: 1,
      tid: 1,
      ph: 'X',
      cat: 'Replay',
      name: range(b),
      ts: elapsed / 1000,
      dur: duration / 1000,
      args: { ...b, frames_per_second: speed(b) },
    };
    elapsed += duration;
    return event;
  });
  const trace = {
    displayTimeUnit: 'ns',
    traceEvents: [
      { pid: 1, tid: 1, ph: 'M', name: 'process_name', args: { name: `${p.recording} · ${p.engine}` } },
      { pid: 1, tid: 1, ph: 'M', name: 'thread_name', args: { name: 'Measured batches' } },
      ...events,
    ],
  };
  return { timeline: timeline(p, elapsed, trial), breakdown: breakdown(p, advance, judge, trial), trace };
}

if (import.meta.main) {
  try {
    const [input, dir, ...extra] = process.argv.slice(2);
    if (!input || !dir || extra.length)
      throw Error('Usage: node infra/profile_charts.ts INPUT.json OUTPUT_DIRECTORY');
    const report = render(JSON.parse(readFileSync(input, 'utf8')));
    mkdirSync(dir, { recursive: true });
    writeFileSync(join(dir, 'timeline.svg'), report.timeline);
    writeFileSync(join(dir, 'breakdown.svg'), report.breakdown);
    writeFileSync(join(dir, 'trace.json'), JSON.stringify(report.trace) + '\n');
  } catch (e) {
    // Keep malformed JSON fragments, paths and file contents out of diagnostics.
    console.error(
      e instanceof SyntaxError
        ? 'Invalid profile JSON'
        : e instanceof Error && !('code' in e)
          ? e.message
          : 'Could not read or write profile files',
    );
    process.exitCode = 1;
  }
}
