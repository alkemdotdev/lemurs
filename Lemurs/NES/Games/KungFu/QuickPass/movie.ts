import { clock as rate } from '../film/experiments';
import { clock } from '../../../../../site/src/lib/records';
import timing from './timing.json';

export const {start,finish,last,initial} = timing;
export const fmt = (f:number)=>f.toLocaleString('en-US');
export const time = (frame:number)=>clock(Math.round((Math.max(start,Math.min(frame,finish))-start)*rate[1]*1000/rate[0]));
export const fps = rate[0]/rate[1];
export const stops: [number,string][] = timing.stops.map(({frame,label})=>[frame,label]);
export const caption=(frame:number)=>timing.notes.findLast(n=>n.frame<=frame)!.text;
if (timing.notes[0].frame!==1 || !timing.stops.some(s=>s.frame===initial) ||
    !(start<initial && initial<finish && finish<last) ||
    [...timing.stops,...timing.notes].some(({frame})=>!Number.isInteger(frame)||frame<1||frame>last) ||
    timing.notes.some((n,i)=>i>0 && n.frame<=timing.notes[i-1].frame)) {
  throw new Error('Invalid Wizard replay timing');
}
