// The stock report defines the missing outputs. Only a fresh TetaNES row
// from the same experiment can set the denominator for a patched trial.
import { outputs, plot, reference, scenes, stock, trialData, type Entry, type Report } from './nes-benchmarks';

const base = '../../../benchmarks/nesemu/patched/example/';
const files = import.meta.glob<Report>('../../../benchmarks/nesemu/patched/example/*/raw.json',{eager:true,import:'default'});
// Serve even the small two-engine plots as downloadable SVG files.
const assets = import.meta.glob<string>('../../../benchmarks/nesemu/patched/example/*/*.svg',{eager:true,query:'?url&no-inline',import:'default'});
const first = files[base+'scroll/raw.json'];
const {cpu, platform, frames, rounds, commit} = first;
const identities = new Map<string, string>();
const digest = /^[a-f0-9]{64}$/;

function build(scene:typeof scenes[number], output:typeof outputs[number]) {
  const [id] = scene;
  const [mode] = output;
  const prefix = base+id+'/';
  const report = files[prefix+'raw.json'];
  const asset = assets[prefix+mode+'.svg'];
  const original = stock.charts.find(c => c.id===id && c.mode===mode)!;
  if (!report || !asset || report.schema!==2 || !report.native_audio ||
      report.dirty!==false || report.workload!=='ntsc-'+id+'-v1' || report.rom_sha256!==original.rom ||
      report.commit!==commit || report.cpu!==cpu || report.platform!==platform || report.baseline!==reference ||
      report.frames!==frames || report.rounds!==rounds || frames<1 || rounds<1) {
    throw Error('Incompatible patched NES benchmark for '+id+' '+mode);
  }
  // A patch can stay at an older revision than the stock build. Pair them by emulator.
  const targets = original.blocked.filter(e => e.status==='unsupported').map(({label}) => report.engines.find(
    e => e.mode===mode && e.status!=='unavailable' && e.kind==='patched' && e.name.split(' ')[0]===label)?.name ?? label+' patched');
  const entries = new Map<string,Entry>();
  for (const e of report.engines.filter(e => e.mode===mode)) {
    const expected = e.name===reference ? 'native' : 'patched';
    if (entries.has(e.name) || e.kind!==expected || e.libretro_sha256 || !digest.test(e.sha256)
        || (identities.has(e.name) && identities.get(e.name)!==e.sha256)) {
      throw Error('Unrecognized or inconsistent patched NES identity for '+e.name);
    }
    if (e.name!==reference && !targets.includes(e.name) && (e.status!=='unavailable' || e.samples.length)) {
      throw Error('Patch outside the stock gaps for '+e.name+' '+mode);
    }
    entries.set(e.name,e);
    identities.set(e.name,e.sha256);
  }
  const baseline = entries.get(reference);
  if (!baseline) throw Error('Missing fresh TetaNES baseline for '+id+' '+mode);
  const ordered = [trialData(baseline, id==='audio', frames, rounds)];
  for (const name of targets) {
    const entry = entries.get(name);
    if (!entry) {
      ordered.push({name,label:name.split(' ')[0],status:'unavailable',reason:'No patched worker in this run.',data:null});
      continue;
    }
    if (entry.name==='Mesen 0.9.9 patched' && mode==='raw' && entry.status==='measured' && entry.compared_frames!==Math.min(frames,600)) {
      throw Error('Missing Mesen color comparison for '+id);
    }
    ordered.push(trialData(entry, id==='audio', frames, rounds));
  }
  return plot(scene,output,asset,report.rom_sha256,ordered);
}

const charts = outputs.flatMap(mode=>scenes.map(scene=>build(scene,mode)));
// Every panel contains one stock reference that is never a recovered result.
const measured = charts.reduce((sum,c)=>sum+c.rows.length-1,0);
const total = measured + charts.reduce((sum,c)=>sum+c.blocked.length,0);
export const patched = { charts, cpu, frames, rounds, measured, total };
