import { z } from 'astro/zod';

const id = z.string().regex(/^[a-zA-Z0-9-]+$/);
const text = z.string().trim().min(1);
const url = z.url({protocol: /^https$/});
const count = z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);

const metric = z.object({
  id, category: text, version: text, label: text, rule: text,
  unit: z.enum(['ms', 'presses', 'coins', 'points', 'frames']),
  direction: z.enum(['min', 'max']),
}).strict();

const run = z.object({
  id, metric: id, submitted: z.iso.date(), authors: z.array(text).min(1),
  movieFrames: count.positive(), movieMs: count.positive(), url,
  value: count.optional(), evidence: url.optional(),
}).strict();

const archive = z.object({
  asOf: z.iso.date(), source: url, archive: url,
  metrics: z.array(metric), runs: z.array(run),
}).strict();

type Metric = z.infer<typeof metric>;
type Run = z.infer<typeof run>;

export function clock(ms: number) {
  const seconds = String(Math.floor(ms / 1000) % 60).padStart(2, '0');
  const minutes = Math.floor(ms / 60_000);
  const whole = minutes < 60 ? minutes : Math.floor(minutes / 60) + ':' + String(minutes % 60).padStart(2, '0');
  return whole + ':' + seconds + '.' + String(ms % 1000).padStart(3, '0');
}

export function formatResult(n: number, unit: Metric['unit']) {
  if (unit === 'ms') return clock(n);
  const singular = { presses: 'press', coins: 'coin', frames: 'frame', points: 'point' };
  return n.toLocaleString('en-US') + ' ' + (n === 1 ? singular[unit] : unit);
}

// Keep reported movie durations independent of the emulator's frame rate and victory event.
function measure(m: Metric, r: Run) {
  if (m.unit === 'ms') {
    if (r.value !== undefined) throw new Error(r.id + ': use movieMs for movie time');
    return r.movieMs;
  }
  if (r.value === undefined || !r.evidence) throw new Error(r.id + ': missing count or evidence');
  return r.value;
}

export function readRecords(input: unknown) {
  const { metrics, runs, asOf, source, archive: snapshot } = archive.parse(input);
  const byId = new Map(metrics.map(m => [m.id, m]));
  if (byId.size !== metrics.length) throw new Error('Duplicate metric ID');
  const seen = new Set(byId.keys());
  const results = runs.map(r => {
    if (seen.has(r.id)) throw new Error('Duplicate record ID ' + r.id);
    seen.add(r.id);
    if (r.submitted > asOf) throw new Error(r.id + ': submitted after the snapshot');
    const rule = byId.get(r.metric);
    if (!rule) throw new Error(r.id + ': unknown metric ' + r.metric);
    const amount = measure(rule, r);
    return { ...r, rule, amount, result: formatResult(amount, rule.unit) };
  }).sort((a, b) => b.submitted.localeCompare(a.submitted) || a.id.localeCompare(b.id));

  const records = metrics.flatMap(m => {
    // Keep categories and releases separate. Only break a tie on count by movie time.
    const rows = results.filter(r => r.metric === m.id);
    if (!rows.length) return [];
    const direction = m.direction === 'min' ? 1 : -1;
    rows.sort((a, b) => direction * (a.amount - b.amount) || a.movieMs - b.movieMs);
    const best = rows[0];
    return [{ ...m, rows, best }];
  });
  return { asOf, source, publisher: new URL(source).hostname, archive: snapshot, results, records };
}

const dates = new Intl.DateTimeFormat('en-GB', {
  day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC',
});
export const shortDate = (date: string) => dates.format(new Date(date));
