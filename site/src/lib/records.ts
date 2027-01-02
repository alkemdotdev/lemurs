import { z } from 'astro/zod';

const id = z.string().regex(/^[a-zA-Z0-9-]+$/);
const slug = z.string().regex(/^[a-z0-9]+(?:-[a-z0-9]+)*$/);
const text = z.string().trim().min(1);
const url = z.url({protocol: /^https$/});
const count = z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
const digest = z.string().regex(/^[a-f0-9]{64}$/);
const clockId = z.enum(['elapsed', 'edges', 'movie']);

const metricFields = z.object({
  id, category: text, version: text, label: text, rule: text,
  clock: clockId, max_neutral_frames: z.uint32().positive().optional(),
  unit: z.enum(['ms', 'presses', 'coins', 'points', 'frames']),
  direction: z.enum(['min', 'max']),
  // The first ledgers stored their metrics inline, before versioned rules.
  rule_version: count.positive().default(1), revision: slug.optional(),
  grader: slug.optional(), score_unit: text.optional(),
}).strict();

function allowsContinuation(rule: { clock: string; max_neutral_frames?: number }) {
  return rule.max_neutral_frames === undefined || rule.clock === 'edges';
}

const categoryFields = metricFields.omit({ id: true, category: true, version: true }).extend({
  display_name: text, timing: text, revision: slug, rule_version: count.positive(),
});
const continuationError = 'Only edge clocks can set max_neutral_frames';
const metric = metricFields.refine(allowsContinuation, continuationError);
const category = categoryFields.refine(allowsContinuation, continuationError);

const verification = z.object({
  version: z.literal(1), ruleVersion: count.positive(), revision: slug,
  timing: text, clock: clockId, engineId: slug, candidateEngineId: slug,
  profile: text, gameSha256: digest,
  confirmationRow: count.positive(), grader: slug, eligibility: text,
  measurement: z.object({
    category: slug, inputSha256: digest, movieRows: count.positive(), start: count.positive(),
    finish: count.positive(), frames: count.positive(), scoreMs: count.positive(),
    promptRow: count.positive().optional(), neutralFrames: count.positive().optional(),
  }).strict(),
}).strict();

const replay = z.object({
  inputUrl: url.optional(), promptRow: count.positive().optional(), neutralFrames: count.positive().optional(),
  inputSha256: digest, verification: verification.optional(),
  emulator: text, movieRows: count.positive(), start: count, finishes: z.array(count).min(2),
}).strict();

const common = {
  id, label: text.optional(), metric: id, date: z.iso.date(), authors: z.array(text).min(1), url,
  value: count.optional(), evidence: url.optional(),
  replay: replay.optional(), reason: text.optional(), excluded: z.literal(true).optional(),
};
const run = z.union([
  z.object({ ...common, movieFrames: count.positive(), movieMs: count.positive() }).strict(),
  z.object({ ...common, elapsedFrames: count.positive(), elapsedMs: count.positive() }).strict(),
]);

const archive = z.object({
  asOf: z.iso.date(), review: url,
  sources: z.array(z.object({ name: text, url, leaders: z.array(id), note: text }).strict()),
  metrics: z.array(metric), runs: z.array(run),
}).strict();

const rules = z.object({
  categories: z.record(slug, category),
  site: z.object({ category_order: z.array(slug).optional() }).optional(),
});

const replayPolicy = z.object({ replay: z.object({ unique_inputs: z.boolean().optional() }).optional() });
export function requiresUniqueInputs(game: unknown) {
  return replayPolicy.parse(game).replay?.unique_inputs ?? false;
}

// Resolve the keyed rules in display order. Never let a second copy in
// runs.json override a category or change how historical inputs rank.
export function withCategories(rawRuns: unknown, game: unknown) {
  const ledger = archive.omit({ metrics: true }).parse(rawRuns);
  const { categories, site } = rules.parse(game);
  // A game that selects its category by input digest needs one match overall.
  if (requiresUniqueInputs(game)) {
    const recordings = new Map<string, string>();
    for (const row of ledger.runs) {
      if (!row.replay) continue;
      const sha = row.replay.inputSha256;
      const prior = recordings.get(sha);
      if (prior) throw new Error(row.id + ': duplicate input also used by ' + prior);
      recordings.set(sha, row.id);
    }
  }
  const keys = Object.keys(categories).sort();
  const order = site?.category_order ?? keys;
  if (order.length !== keys.length || new Set(order).size !== keys.length ||
      order.some(key => !Object.hasOwn(categories, key))) {
    throw new Error('site.category_order must list each category exactly once');
  }
  const metrics = order.map(id => {
    const { display_name, timing, ...rule } = categories[id];
    return { id, category: display_name, version: timing, ...rule };
  });
  return { ...ledger, metrics };
}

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

// Some runs count both endpoint frames. A video timer measures the time
// between the leading edges of two pictures, excluding the stop picture.
export function interval(start: number, finish: number, clock: Metric['clock']) {
  return finish - start + (clock === 'edges' ? 0 : 1);
}

function measure(rule: Metric, r: Run) {
  const timing = 'movieFrames' in r
    ? { basis: 'movie', frames: r.movieFrames, ms: r.movieMs }
    : { basis: 'elapsed', frames: r.elapsedFrames, ms: r.elapsedMs };
  if ((timing.basis === 'movie') !== (rule.clock === 'movie')) throw new Error(r.id + ': wrong clock for ' + rule.id);
  if (!!r.reason === !!r.replay) throw new Error(r.id + ': provide a replay or explain the gap');
  if (r.replay) {
    if (r.excluded) throw new Error(r.id + ': excluded rows require a reason');
    const { start, finishes, movieRows } = r.replay;
    if (rule.clock === 'movie' && movieRows !== timing.frames) {
      throw new Error(r.id + ': movie length disagrees with replay');
    }
    if (start < 1 || start > movieRows) throw new Error(r.id + ': start outside the movie');
    // An edge can follow the last recorded input during an explicitly
    // measured neutral continuation. No other clock permits this.
    const tail = r.replay.neutralFrames ?? 0;
    if (tail && rule.clock !== 'edges') throw new Error(r.id + ': unexpected neutral continuation');
    if (rule.max_neutral_frames !== undefined && tail > rule.max_neutral_frames) {
      throw new Error(r.id + ': neutral continuation exceeds max_neutral_frames');
    }
    if (finishes.some(f => f < start || f - movieRows > tail || f !== finishes[0])) {
      throw new Error(r.id + ': inconsistent finishes');
    }
    const prompt = r.replay.promptRow;
    if (prompt && (prompt <= finishes[0] || prompt - movieRows >= 900)) {
      throw new Error(r.id + ': closing prompt outside the confirmation window');
    }
    const v = r.replay.verification;
    if (v) {
      if (rule.unit !== 'ms' || rule.score_unit !== 'frames' || rule.direction !== 'min' ||
          v.ruleVersion !== rule.rule_version || v.revision !== rule.revision ||
          v.timing !== rule.version || v.clock !== rule.clock || v.grader !== rule.grader) {
        throw new Error(r.id + ': verification does not match category rules');
      }
      if (v.engineId !== r.replay.emulator) throw new Error(r.id + ': inconsistent replay engine');
      // An edge can occur after the last input. A closing prompt can only
      // confirm a finish already reached during the movie.
      if (v.confirmationRow < finishes[0]) throw new Error(r.id + ': confirmation precedes finish');
      if (prompt && v.confirmationRow !== prompt + 1) throw new Error(r.id + ': invalid confirmation row');
      if (rule.clock === 'edges') {
        if (tail > (rule.max_neutral_frames ?? 0) || tail !== Math.max(0, v.confirmationRow - movieRows)) {
          throw new Error(r.id + ': neutral continuation does not match confirmation');
        }
      } else if (!prompt && v.confirmationRow > movieRows) {
        throw new Error(r.id + ': invalid confirmation row');
      }
      const m = v.measurement;
      if (m.category !== rule.id || m.inputSha256 !== r.replay.inputSha256 || m.movieRows !== movieRows ||
          m.start !== start || m.finish !== finishes[0] || m.frames !== timing.frames || m.scoreMs !== timing.ms ||
          m.promptRow !== prompt || m.neutralFrames !== r.replay.neutralFrames) {
        throw new Error(r.id + ': verification measurement does not match the run');
      }
    }
    if (rule.clock !== 'movie' && interval(start, finishes[0], rule.clock) !== timing.frames) {
      throw new Error(r.id + ': elapsed frame count disagrees with replay');
    }
  }
  if (rule.unit === 'ms') {
    if (r.value !== undefined) throw new Error(r.id + ': duplicate time');
    return { ...timing, amount: timing.ms };
  }
  if (r.value === undefined || !r.evidence) throw new Error(r.id + ': missing count or evidence');
  return { ...timing, amount: r.value };
}

type Score = { frames: number; amount: number };

function compareScores(m: Metric, a: Score, b: Score) {
  const direction = m.direction === 'min' ? 1 : -1;
  return direction * (m.unit === 'ms' ? a.frames - b.frames : a.amount - b.amount) || a.frames - b.frames;
}

export function readRecords(input: unknown) {
  const { metrics, runs, asOf, review, sources } = archive.parse(input);
  const byId = new Map(metrics.map(m => [m.id, m]));
  if (byId.size !== metrics.length) throw new Error('Duplicate metric ID');
  const seen = new Set<string>();
  const inputs = new Set<string>();
  const results = runs.map(r => {
    if (seen.has(r.id) || byId.has(r.id)) throw new Error('Duplicate record ID ' + r.id);
    seen.add(r.id);
    if (r.date > asOf) throw new Error(r.id + ': dated after the snapshot');
    const rule = byId.get(r.metric);
    if (!rule) throw new Error(r.id + ': unknown metric ' + r.metric);
    const measured = measure(rule, r);
    if (r.replay) {
      const key = r.metric + '/' + r.replay.inputSha256;
      if (inputs.has(key)) throw new Error(r.id + ': duplicate input in ' + rule.id);
      inputs.add(key);
    }
    return { ...r, label: r.label ?? r.id, rule, ...measured, result: formatResult(measured.amount, rule.unit) };
  }).sort((a, b) => b.date.localeCompare(a.date) || a.id.localeCompare(b.id));

  const leaders = new Set(sources.flatMap(s => s.leaders));
  for (const key of leaders) if (!seen.has(key)) throw new Error('Unknown source leader ' + key);
  for (const r of results) {
    if (r.excluded && leaders.has(r.id)) throw new Error(r.id + ': excluded source leader');
    if (!r.excluded && !leaders.has(r.id)) throw new Error(r.id + ': missing source review');
  }
  const records = metrics.flatMap(m => {
    const rows = results.filter(r => r.metric === m.id);
    const contenders = rows.filter(r => !r.excluded).sort((a, b) => a.frames - b.frames);
    if (!contenders.length) return [];
    // Check the published times before comparing exact frame counts. A
    // difference in clocks needs a separate category or a documented exclusion.
    for (const [i, r] of contenders.entries()) {
      const prev = contenders[i - 1];
      if (prev && (r.ms < prev.ms || (r.frames === prev.frames && r.ms !== prev.ms))) {
        throw new Error(m.id + ': conflicting frame counts and times for ' + prev.id + ' and ' + r.id);
      }
    }
    const compare = (a: Score, b: Score) => compareScores(m, a, b);
    contenders.sort(compare);
    const verified = contenders.filter(r => r.replay !== undefined);
    // Link to the earliest public input when more than one shares the record.
    const seeds = verified.filter(r => compare(r, verified[0]) === 0)
      .sort((a, b) => a.date.localeCompare(b.date) || a.id.localeCompare(b.id));
    // This catches single-site imports. A reviewer checks independence.
    const coverage = sources.filter(s => contenders.some(r => s.leaders.includes(r.id)));
    const hosts = new Set(coverage.map(s => new URL(s.url).hostname.replace(/^www\./, '')));
    if (seeds.length && hosts.size < 2) throw new Error(m.id + ': check another source before seeding');
    return [{ ...m, rows: [...contenders, ...rows.filter(r => r.excluded)], best: contenders[0], seeds }];
  });
  const versions = new Set(records.map(r => r.version));
  const version = versions.size === 1 ? records[0].version : undefined;
  return { asOf, review, sources, results, records, version };
}

type Board = ReturnType<typeof readRecords>['records'][number];

function earliestVictory(board: Board) {
  return Math.min(...board.seeds.map(r => r.replay!.finishes[0]));
}

// A private report can lead the public table. Only reviewed replays set the floor.
export function checkLeaders(previous: Board[], current: Board[]) {
  for (const before of previous) {
    const leader = before.seeds[0];
    if (!leader) continue;
    const after = current.find(m => m.id === before.id);
    if (!after?.seeds.length) throw new Error(before.id + ': missing reviewed replay for ' + leader.id);
    const fields: (keyof Metric)[] = ['version', 'category', 'rule', 'clock', 'unit', 'direction', 'rule_version'];
    // Legacy ledgers pinned the image digest. New categories can gain a
    // first grader without relabeling the earlier evidence.
    if (before.revision) fields.push('revision');
    if (before.grader) fields.push('grader');
    if (before.score_unit) fields.push('score_unit');
    const limit = after.max_neutral_frames;
    if (before.max_neutral_frames !== undefined) fields.push('max_neutral_frames');
    else if (limit !== undefined && before.rows.some(r => (r.replay?.neutralFrames ?? 0) > limit)) {
      throw new Error(before.id + ': max_neutral_frames excludes an earlier replay');
    }
    for (const field of fields) {
      if (after[field] !== before[field]) throw new Error(before.id + ': changed ' + field + ', use a new metric ID');
    }
    const candidate = after.seeds[0];
    if (compareScores(before, candidate, leader) > 0) {
      throw new Error(before.id + ': ' + candidate.id + ' ranks below ' + leader.id
        + ' (' + candidate.result + ' vs ' + leader.result + ', ' + candidate.frames + ' vs ' + leader.frames + ' frames)');
    }
    // Trimming trailing input cannot justify reaching the goal later.
    if (before.clock === 'movie' && before.unit === 'ms' && before.direction === 'min') {
      const oldFinish = earliestVictory(before);
      const finish = earliestVictory(after);
      if (finish > oldFinish) throw new Error(before.id + ': victory moved from frame ' + oldFinish + ' to frame ' + finish);
    }
  }
}

const dates = new Intl.DateTimeFormat('en-GB', {
  day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC',
});
export const shortDate = (date: string) => dates.format(new Date(date));
