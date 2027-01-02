// Shared by the static page and the local file importer. Rebuild comparison
// keys on read so a supplied key cannot join unrelated measurements.
import { z } from 'astro/zod';

export const MAX_HISTORY_BYTES = 8_000_000;
const sha = z.string().regex(/^[0-9a-f]{40}$/);
const digest = z.string().regex(/^[0-9a-f]{64}$/);
const text = z.string().min(1).refine(s => s === s.trim() && [...s].length <= 256 && !/\p{Cc}/u.test(s));
const label = text.refine(s => !/[\\/]/u.test(s));
const count = z.int().positive();
const values = z.array(count).min(1).max(33);
const micro = new Map([
  ['full_ns','Lean'], ['specialized_ns','Lean'], ['cpu_ns','Lean'], ['ppu_ns','Lean'],
  ['frame_ns','Lean'], ['parse_ns','Rust'], ['compare_ns','Rust'],
]);
const sample = z.object({
  workload: label,
  label,
  engine: label,
  mode: z.enum(['micro','raw','rgb','av','state']),
  frames: count.max(65511).nullable(),
  rom_sha256: digest.nullable(),
  video_format: label.nullable(),
  warmup: count.min(24).max(64).nullable(),
  values,
  baseline: values.nullable(),
}).strict();

const rawRun = z.object({
  revision: sha,
  title: text.nullable(),
  measured_at: z.iso.datetime({offset:true}).refine(s =>
    /T\d{2}:\d{2}:\d{2}(?:\.\d{1,9})?(?:Z|[+-]\d{2}:\d{2})$/.test(s) && Number.isFinite(Date.parse(s))),
  run_id: z.string().regex(/^\d{1,20}$/).nullable(),
  asset: z.string().regex(/^benchmark-history-[1-9]\d*\/[a-f0-9]{40}(-\d+-\d+)?\.json\.gz$/).nullable(),
  cpu: label.nullable(), cpu_count: count.max(0xffffffff).nullable(), runner: label, machine: label, system: label,
  image_version: label.nullable(),
  toolchains: z.object({lean:label, rust:label, cargo:label}).strict(),
  fingerprint: digest,
  base: sha.nullable(),
  measurements: z.array(sample).min(1).max(1024),
}).strict();

const schema = z.object({schema:z.literal(1),runs:z.array(rawRun).min(1).max(128)}).strict();

type WireMeasurement = z.infer<typeof sample>;
type WireRun = z.infer<typeof rawRun>;
export type Measurement = WireMeasurement & { group: string };
export type HistoryRun = Omit<WireRun, 'measurements'> & { measurements: Measurement[] };
export type History = { schema:1; runs:HistoryRun[] };

export function groupFor(run: WireRun, m: WireMeasurement) {
  const { lean, rust, cargo } = run.toolchains;
  return JSON.stringify([
    // If the CPU wasn't recorded, there is no safe cross-run comparison.
    run.cpu ?? run.revision, run.cpu_count, run.system, run.machine, run.runner,
    run.image_version, lean, rust, cargo, run.fingerprint, m.workload, m.mode, m.engine,
    m.frames, m.rom_sha256, m.video_format, m.warmup, m.values.length,
  ]);
}

function checkRow(m: WireMeasurement, run: WireRun) {
  if (m.mode === 'micro') {
    if (micro.get(m.workload) !== m.engine) throw Error('The engine does not match this core workload.');
    if (m.frames !== null || m.rom_sha256 !== null || m.video_format !== null ||
        m.warmup !== null || m.values.length !== 33 || (m.baseline?.length ?? 0) !== (run.base ? 33 : 0)) {
      throw Error('A core workload needs 33 trials per measured commit.');
    }
  } else {
    if (!/^ntsc-(scroll|background|sprites|cpu|dma|palette|audio|headless)-v1$/.test(m.workload) ||
        !m.frames || !m.rom_sha256 || !m.warmup || m.values.length > 31 || m.baseline !== null) {
      throw Error('Invalid NES workload, frame count or trials.');
    }
    const formats = m.mode === 'raw' ? ['PPU'] : m.mode === 'state' ? ['State']
      : ['RGB565','RGB888','0RGB1555','XRGB8888','RGBA8888'];
    if (!m.video_format || !formats.includes(m.video_format)) throw Error('Video format does not match output mode.');
  }
}

export function readHistory(input: unknown): History {
  const parsed = schema.safeParse(input);
  if (!parsed.success) throw Error('Expected Lemurs history JSON. Check ' + (parsed.error.issues[0]?.path.join('.') || 'the file format') + '.');
  const commits = new Set<string>();
  const runs = parsed.data.runs.map(run => {
    if (commits.has(run.revision)) throw Error('Repeated revision in history.');
    commits.add(run.revision);
    if (run.base === run.revision || (run.asset && !run.asset.split('/')[1].startsWith(run.revision))) {
      throw Error('Revision does not match the baseline or archive file.');
    }
    const rows = new Set<string>();
    const measurements = run.measurements.map(m => {
      checkRow(m,run);
      const k = JSON.stringify([m.workload,m.mode,m.engine]);
      if (rows.has(k)) throw Error('Repeated workload, engine and output in one revision.');
      rows.add(k);
      return {...m,group:groupFor(run,m)};
    });
    return {...run,measurements};
  });
  return {schema:1,runs:runs.sort((a,b) => Date.parse(a.measured_at)-Date.parse(b.measured_at))};
}

export function median(values: readonly number[]) {
  if (!values.length) throw Error('No trials to summarize.');
  const sorted = [...values].sort((a,b) => a-b);
  const middle = Math.floor(sorted.length/2);
  return sorted.length%2 ? sorted[middle] : sorted[middle-1]/2 + sorted[middle]/2;
}

export function exportHistory(data: History) {
  return JSON.stringify(data,(key,value) => key === 'group' ? undefined : value) + '\n';
}

// Retain every trial, including the paired first-parent sample where available.
export function historyCsv(data: History) {
  const quote = (v:string|number|null) => {
    const s = String(v ?? '');
    const safe = /^[\s]*[=+@-]/.test(s) ? "'" + s : s;
    return '"' + safe.replaceAll('"','""') + '"';
  };
  const lines = ['revision,measured_at,cpu,runner,machine,fingerprint,workload,engine,mode,frames,trial,elapsed_ns,base_revision,baseline_ns'];
  for (const run of data.runs) for (const m of run.measurements) {
    m.values.forEach((value,index) => lines.push([
      run.revision, run.measured_at, run.cpu, run.runner, run.machine, run.fingerprint, m.workload,
      m.engine, m.mode, m.frames, index + 1, value, m.baseline ? run.base : null, m.baseline?.[index] ?? null,
    ].map(quote).join(',')));
  }
  return lines.join('\r\n')+'\r\n';
}
