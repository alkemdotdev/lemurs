// Keep host and clock compatibility in the archive reader. This file only
// groups observations and derives the quantities used by the chart and table.
import { median, type History, type HistoryRun, type Measurement } from './history-data';

export type Point = {run: HistoryRun; sample: Measurement};
export type Series = Point[];
export type Baseline = { label: string; values: number[]; revision: string; paired: boolean };
export const reference = 'TetaNES 1.0.0';
export const modes: Record<string,string> = {
  av:'RGB + 48kHz audio', rgb:'RGB video', raw:'Raw color codes', state:'State only',
};
const labels: Record<string,string> = {
  frame_ns:'NES frame', cpu_ns:'NES CPU', ppu_ns:'NES video chip',
  full_ns:'Dash full model', specialized_ns:'Dash shortcut',
  parse_ns:'Parse a trace', compare_ns:'Compare two traces',
  'ntsc-scroll-v1':'Scrolling with 64 sprites', 'ntsc-background-v1':'Scrolling background',
  'ntsc-sprites-v1':'64 moving sprites', 'ntsc-cpu-v1':'CPU memory loop',
  'ntsc-dma-v1':'Four sprite transfers', 'ntsc-palette-v1':'Changing the color palette',
  'ntsc-audio-v1':'Four active sound channels', 'ntsc-headless-v1':'Headless scrolling',
};
export const label = (m: Measurement) => labels[m.workload] ?? m.label;
export const short = (sha: string) => sha.slice(0,7);
export function date(run: HistoryRun) {
  return new Date(run.measured_at).toISOString().replace('T',' ').slice(0,16);
}
export function cpu(run: HistoryRun) {
  return run.cpu?.replaceAll('(R)','').replace(/ Processor$/, '') ?? 'CPU unrecorded';
}
export function time(ns: number, precision = 3) {
  for (const [unit, scale] of [['s',1e9],['ms',1e6],['µs',1e3],['ns',1]] as const) {
    if (ns >= scale || scale === 1) return (ns / scale).toLocaleString('en-US', {
      maximumFractionDigits: scale === 1 ? 1 : precision,
    }) + unit;
  }
  throw Error('Invalid duration');
}
export const rate = (frames:number, ns:number) => frames * 1e9 / ns;
export const speed = (fps:number) => fps.toLocaleString('en-US',{maximumFractionDigits:1}) + ' frames/s';
export const measure = (sample:Measurement, ns:number) => sample.frames ? speed(rate(sample.frames,ns)) : time(ns);
export const ratio = (v:number) => v.toFixed(Math.abs(v-1) < 0.005 && v !== 1 ? 3 : 2)+'×';
export function difference(value:number, base:number) {
  if (value===base) return 'Equal time';
  const change = Math.abs(value/base-1)*100;
  return (change<0.01 ? '<0.01' : change.toFixed(2))+'% '+(value<base?'less':'more')+' time';
}

export function allSeries(data: History): Series[] {
  const groups = new Map<string, Series>();
  for (const run of data.runs) {
    for (const sample of run.measurements) {
      const points = groups.get(sample.group) ?? [];
      points.push({run,sample});
      groups.set(sample.group,points);
    }
  }
  const rows = Array.from(groups.values());
  const stamp = (p:Point) => new Date(p.run.measured_at).getTime();
  for (const points of rows) points.sort((a,b)=>stamp(a)-stamp(b));
  // Open on the newest hardware group that shows a trend. Otherwise an old
  // setup with more commits would hide the latest changes.
  const trend = (points:Series) => points.length>=3;
  const newest = (a:Series,b:Series) => stamp(b.at(-1)!)-stamp(a.at(-1)!);
  return rows.sort((a,b)=> Number(trend(b))-Number(trend(a)) ||
    (trend(a) ? newest(a,b) : b.length-a.length || newest(a,b)));
}

export type Selection = Partial<Record<'workload'|'engine'|'mode'|'commit'|'base',string>>;
export function resolve(rows: Series[], q: Selection) {
  const workloads = new Map(rows.map(row=>[row[0].sample.workload,row[0].sample]));
  const workload = q.workload && workloads.has(q.workload) ? q.workload
    : workloads.has('frame_ns') ? 'frame_ns' : rows[0][0].sample.workload;
  const cases = rows.filter(row=>row[0].sample.workload===workload);
  const modes = [...new Set(cases.map(row=>row[0].sample.mode))];
  const mode = modes.find(item=>item===q.mode) ?? (modes.includes('av') ? 'av' : modes[0]);
  const available = cases.filter(row=>row[0].sample.mode===mode);
  const engines = [...new Set(available.map(row=>row[0].sample.engine))];
  const engine = q.engine && engines.includes(q.engine) ? q.engine : engines[0];
  const hosts = available.filter(row=>row[0].sample.engine===engine);
  const points = hosts.find(row=>row.some(p=>p.run.revision===q.commit)) ?? hosts[0];
  const chosen = points.find(p=>p.run.revision===q.commit) ?? points.at(-1)!;
  const paired = points.some(p=>p.sample.baseline);
  const tetanes = engine!==reference && points.some(p=>tetanesSample(p));
  const base = ((q.base==='parent' && paired) || (q.base==='tetanes' && tetanes) ||
    points.some(p=>p.run.revision===q.base)) ? q.base!
    : paired ? 'parent' : tetanes ? 'tetanes' : points.length>1 ? points[0].run.revision : '';
  return {workloads, workload, modes, mode, engines, engine, hosts, points, chosen, paired, tetanes, base};
}
export type View = ReturnType<typeof resolve>;

function tetanesSample({run,sample}:Point) {
  // Both engines must run the same scene, output and trial plan. Native RGB
  // formats can differ within one output mode, as in the stock report.
  return run.measurements.find(m=>m.engine===reference && m.frames && m.workload===sample.workload &&
    m.mode===sample.mode && m.frames===sample.frames && m.rom_sha256===sample.rom_sha256 &&
    m.warmup===sample.warmup && m.values.length===sample.values.length);
}
export function baseline(view:View,p:Point):Baseline | undefined {
  if (view.base==='parent') {
    const {base} = p.run;
    if (base && p.sample.baseline) return {revision:base,values:p.sample.baseline,label:short(base),paired:true};
    return;
  }
  if (view.base==='tetanes') {
    const ref = tetanesSample(p);
    if (ref) return {revision:p.run.revision,values:ref.values,label:reference,paired:false};
    return;
  }
  const ref = view.points.find(other=>other.run.revision===view.base);
  if (ref) return {revision:ref.run.revision,values:ref.sample.values,label:short(ref.run.revision),paired:false};
}

// Match the archived CI methodology. Different runner invocations can
// indicate a trend, but only a slower median in all three paired rounds
// triggers a request to retest.
export function rounds(values:number[]) {
  return [0,11,22].map(i=>median(values.slice(i,i+11)));
}
export function retest({sample}:Point) {
  if (!sample.baseline || sample.values.length!==33 || sample.baseline.length!==33) return false;
  const referenceRounds = rounds(sample.baseline);
  return rounds(sample.values).every((ns,i)=>ns>referenceRounds[i]);
}
