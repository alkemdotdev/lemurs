import {createHash} from 'node:crypto';

// Use the same checked P1 bytes for the static download and the input viewer.
export function expandInputs(plan:{text:string; end:number; hash:string},name:string) {
  const pad = new Uint8Array(plan.end);
  const keys:Record<string,number> = {None:0,A:1,B:2,Start:8,Up:16,Down:32,Left:64,Right:128};
  let next = 1;
  const rows = plan.text.trim().split('\n').slice(1).map(line => {
    const [a,b,n,buttons] = line.split(',');
    const first = Number(a), last = Number(b), length = Number(n);
    let mask = 0;
    for(const key of buttons.split(' + ')){
      if(!Object.hasOwn(keys,key) || (mask & keys[key])) throw new Error('Invalid button in '+line);
      mask |= keys[key];
    }
    if(first!==next || !Number.isInteger(last) || last>plan.end || length!==last-first+1 || length<1 ||
      (mask&48)===48 || (mask&192)===192 || (first<9 && mask!==0) || ((mask&8)!==0 && (first!==9 || mask!==8 || last!==9)))
      throw new Error('Invalid '+name+' input interval '+line);
    pad.fill(mask,first-1,last);
    next = last+1;
    return {first,last,length,buttons,mask};
  });
  if(next!==plan.end+1 || createHash('sha256').update(pad).digest('hex')!==plan.hash)
    throw new Error('Input sequence changed for '+name);
  return {pad,rows};
}
