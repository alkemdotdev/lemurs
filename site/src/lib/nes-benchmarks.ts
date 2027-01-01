// Build every plot from the same individual trials as the downloadable SVGs.
// The site never divides across scenes, hardware or video/audio settings.
import {engines} from './nes-diagnostics';

export const scenes = [
  ['scroll','Combined','Scrolling with 64 sprites','The background moves 1px per frame and each sprite moves 2px in the other direction.'],
  ['background','Background','Scrolling background','The background scrolls without sprites or sprite transfers.'],
  ['sprites','Sprites','64 moving sprites','The cartridge draws all 64 sprites and leaves the background off.'],
  ['cpu','CPU','CPU memory loop','The CPU transforms four blocks of 256 bytes per frame while the screen scrolls.'],
  ['dma','Sprite DMA','Four sprite transfers','The CPU pauses four times per frame while the console copies 256 bytes to sprite memory.'],
  ['palette','Palette','Changing the color palette','The cartridge updates all 32 palette entries during vertical blanking, between visible frames.'],
  ['audio','Sound','Four active sound channels','Two pulse channels, the triangle channel and the noise channel play a fixed test signal.'],
] as const;

export const outputs = [
  ['av','RGB + audio','RGB + 48kHz audio','Each engine converts pixels to RGB and delivers audio samples.'],
  ['rgb','RGB only','RGB video','Each engine converts the full 256 × 240 picture to RGB without producing audio.'],
  ['raw','Color codes','Raw NES color codes','Each engine returns the NES palette index for every pixel, before color conversion.'],
  ['state','State only','State only','The engine advances the machine without drawing a picture or producing audio.'],
] as const;

export const reference = 'TetaNES 1.0.0';
type Sample = {
  elapsed_ns:number; name:string; warmup:number; width:number; height:number;
  audio_frames:number; audio_rate_hz:number; audio_peak:number; video_format:string;
};
export type Entry = {
  name:string; sha256:string; libretro_sha256?:string; kind:string; mode:string; samples:Sample[]; compared_frames?:number;
  status:'measured'|'failed'|'inconclusive'|'unsupported'|'unavailable'; reason?:string;
};
export type Report = {
  schema:number; native_audio?:boolean; workload:string; baseline:string; frames:number; rounds:number;
  cpu:string; platform:string; commit:string; dirty:boolean; rom_sha256:string; engines:Entry[];
};
const raw = import.meta.glob<Report>('../../../benchmarks/nesemu/example/*/raw.json',{eager:true,import:'default'});
const assets = import.meta.glob<string>('../../../benchmarks/nesemu/example/*/*.svg',{eager:true,query:'?url',import:'default'});
const base = '../../../benchmarks/nesemu/example/';
const first = raw[base+'scroll/raw.json'];
const atlas = new Map(Object.values(engines).map(name=>[name, '']));
const companions = new Map<string,string>();
const sha = /^[0-9a-f]{64}$/;
export const {cpu,frames,rounds,commit} = first;
const fixed = (value:number) => value.toLocaleString('en-US',{minimumFractionDigits:1,maximumFractionDigits:1});
export const relative = (value:number) => value.toFixed(Math.abs(value-1)<0.005 && Math.abs(value-1)>=0.0005 ? 3 : 2)+'×';
const engineLabel = (name:string)=>name.startsWith('Lemurs ') ? name : name.split(' ')[0];
function measurement(entry:Entry, active:boolean) {
  const {mode,name,sha256}=entry;
  const label = engineLabel(name);
  // Direct modes use the same upstream objects as the linked libretro core.
  const library=entry.libretro_sha256 ?? sha256;
  if (!atlas.has(label) || !sha.test(sha256) || !sha.test(library) ||
      (atlas.get(label) && atlas.get(label)!==library))
    throw Error('Missing or inconsistent NES executable for '+name);
  atlas.set(label, library);
  if(entry.libretro_sha256!==undefined){
    if(entry.kind!=='worker'||!['raw','rgb'].includes(mode)||library===sha256||
       (companions.has(label)&&companions.get(label)!==sha256))
      throw Error('Inconsistent direct host for '+name);
    companions.set(label,sha256);
  }
  if ((label==='BloodNES'||entry.libretro_sha256) && mode==='raw' && entry.status==='measured' && entry.compared_frames!==Math.min(frames,600))
    throw Error('Missing video check for '+name);
  return trialData(entry,active,frames,rounds);
}

// Both dashboards derive each rate from the recorded duration of its own trial.
export function trialData(entry:Entry, active:boolean, frames:number, rounds:number) {
  const {samples,mode,name}=entry;
  const label = engineLabel(name);
  if(entry.status!=='measured') {
    if(samples.length || !entry.reason || !['unsupported','unavailable','failed','inconclusive'].includes(entry.status))
      throw Error('Missing reason or unexpected trial for '+name);
    return {name,label,status:entry.status,reason:entry.reason, data:null};
  }
  const state=mode==='state', sound=mode==='av', first=samples[0];
  if(samples.length!==rounds || samples.some(s=>s.name!==name || !Number.isSafeInteger(s.elapsed_ns)
    || s.elapsed_ns<=0 || s.width!==(state?0:256) || s.height!==(state?0:240)
    || s.warmup!==first.warmup || s.warmup<24 || s.warmup>64 || s.video_format!==first.video_format
    || (state ? s.video_format!=='State' : mode==='raw'?s.video_format!=='PPU':!s.video_format.includes('RGB'))
    || s.audio_rate_hz!==(sound?48000:0) || (s.audio_frames>0)!==sound || (s.audio_peak>0)!==(sound && active)))
    throw Error('Inconsistent NES trials for '+name);
  const times=samples.map(s=>s.elapsed_ns).sort((a,b)=>a-b);
  const elapsed=(times[Math.floor((rounds-1)/2)]+times[Math.floor(rounds/2)])/2;
  const rates=times.map(t=>frames*1e9/t);
  const fps=frames*1e9/elapsed;
  return {name,label, status:entry.status,reason:null,data:{
    fps, median:fixed(fps), min:rates[rates.length-1], max:rates[0], format:first.video_format,
    times:samples.map(s=>s.elapsed_ns).join(","), warmup:first.warmup,
    range:fixed(rates[rates.length-1])+'–'+fixed(rates[0]),
  }};
}

function build(scene:typeof scenes[number],output:typeof outputs[number]) {
  const [id]=scene;
  const [mode]=output;
  const prefix=base+id+'/';
  const report=raw[prefix+'raw.json'];
  const chart=assets[prefix+mode+'.svg'];
  if (!chart || report.schema!==2 || !report.native_audio || report.workload!=='ntsc-'+id+'-v1' || report.dirty ||
      report.commit!==commit || report.cpu!==cpu || report.rounds!==rounds || rounds<1 ||
      report.frames!==frames || frames<1 || report.baseline!==reference ||
      report.engines.length!==atlas.size*outputs.length)
    throw Error('Incompatible NES report or missing chart for '+id);
  if(report.engines.some(e=>e.libretro_sha256 && !report.engines.some(peer=>
      peer.name===e.name && peer.kind==='libretro' && peer.sha256===e.libretro_sha256)))
    throw Error('Missing paired NES library in '+id);
  const entries=report.engines.filter(e=>e.mode===mode).map(e=>measurement(e,id==='audio'));
  if (entries.length!==atlas.size || new Set(entries.map(e=>e.label)).size!==atlas.size)
    throw Error('Duplicate or missing engine in '+id+' '+mode);
  return plot(scene, output, chart, report.rom_sha256, entries);
}

export function plot(scene:typeof scenes[number], output:typeof outputs[number],
                     chart:string, rom:string, entries:ReturnType<typeof trialData>[]) {
  const [id,short,title,explanation]=scene;
  const [mode,button,modeTitle,work]=output;
  const baseline=entries.find(e=>e.name===reference)?.data;
  if(!baseline) throw Error('Missing TetaNES result for '+id+' '+mode);
  const blocked=entries.filter(e=>!e.data);
  const rows=entries.flatMap(e=>e.data ? [{
    ...e.data,label:e.label,name:e.name,ratio:e.data.fps/baseline.fps,
    low:e.data.min/baseline.fps, high:e.data.max/baseline.fps,
  }]:[]).sort((a,b)=>b.fps-a.fps);
  const description=work+(mode==='av' && id!=='audio'?' The cartridge leaves all sound channels off.':'');
  return {id,mode,chart,rom,short,title,explanation,button,modeTitle,description,blocked,rows};
}
export const charts=outputs.flatMap(mode=>scenes.map(scene=>build(scene,mode)));
export const measured=charts.reduce((n,p)=>n+p.rows.length,0);
// Keep one scale for all scenes so a 2x speedup always occupies the same distance.
export function scale(charts:ReturnType<typeof plot>[]) {
  const values=charts.flatMap(c=>c.rows);
  const left=Math.min(-2,...values.map(r=>2*Math.floor(Math.log2(r.low)/2)));
  const right=Math.max(2,...values.map(r=>2*Math.ceil(Math.log2(r.high)/2)));
  const position=(ratio:number)=>100*(Math.log2(ratio)-left)/(right-left);
  const ticks=Array.from({length:(right-left)/2+1},(_,i)=>{
    const e=left+2*i;
    return {text:(e<0?'1/'+2**(-e):2**e)+'×',position:position(2**e),base:e===0};
  });
  return {position,ticks};
}

export const stock = {charts,cpu,frames,rounds,measured};
