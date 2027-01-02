// Many games at once. Every stream is one game in its own process, so the
// speeds of simultaneous streams add up. bench-nesemu's own report does the same.
import avReport from '../../../benchmarks/nesemu/streams/av/streams.json';
import avChart from '../../../benchmarks/nesemu/streams/av/av.svg?url&no-inline';
import stateReport from '../../../benchmarks/nesemu/streams/state/streams.json';
import stateChart from '../../../benchmarks/nesemu/streams/state/state.svg?url&no-inline';
import {outputs, reference} from './nes-benchmarks';

/** NTSC pictures alternate between 29,780 and 29,781 CPU cycles while drawing. */
const cyclesPerFrame = 29_780.5;
type Load = {streams:number; frames:number; trials_ns:number[][]};

export const {cpu,cores,threads,rounds,commit} = avReport;
export const games = avReport.engines.find(e=>e.loads.length)!.loads.map(load=>load.streams);
const most = games.at(-1)!;

function total({streams,frames,trials_ns}:Load) {
  if(trials_ns.length!==rounds || trials_ns.some(trial=>trial.length!==streams || trial.some(ns=>!(ns>0))))
    throw Error('Missing stream in an NES throughput trial');
  const sums = trials_ns.map(trial=>trial.reduce((sum,ns)=>sum+frames*1e9/ns,0)).sort((a,b)=>a-b);
  return (sums[(sums.length-1)>>1]+sums[sums.length>>1])/2;
}

export const modes = ([['av',avReport,avChart],['state',stateReport,stateChart]] as const).map(([mode,report,chart])=>{
  if(report.schema!==1 || report.dirty || report.workload!=='ntsc-audio-v1' || report.commit!==commit
    || report.cpu!==cpu || report.cores!==cores || report.threads!==threads || report.rounds!==rounds)
    throw Error('Unexpected NES throughput report for '+mode);
  const rows = report.engines.filter(e=>e.mode===mode && e.status==='measured').map(e=>{
    if(e.loads.map(load=>load.streams).join()!==games.join()) throw Error('Different loads for '+e.name);
    const totals = e.loads.map(total), share = totals.at(-1)!/Math.min(most,cores);
    return {name:e.name.startsWith('Lemurs ') ? e.name : e.name.split(' ')[0], totals, share, cycles:share*cyclesPerFrame};
  }).sort((a,b)=>b.totals.at(-1)!-a.totals.at(-1)!);
  if(!rows.some(row=>reference.startsWith(row.name))) throw Error('Missing baseline in NES throughput');
  return {mode, chart, title:outputs.find(([id])=>id===mode)![2], rows};
});
