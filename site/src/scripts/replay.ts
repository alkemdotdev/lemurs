import capture from '../lib/switchback';

const {width, height, columns, rows, runs} = capture;
type Track = keyof typeof runs;
const tileCount = rows * columns;

// Keep the decoded images near the playhead. One sheet covers 64 native frames.
const images = new Map<string,Promise<HTMLImageElement>>();
function sheet(url:string) {
  const existing = images.get(url);
  if (existing) return existing;
  const image = new Image();
  image.src = url;
  const ready = image.decode().then(()=>image);
  images.set(url,ready);
  if(images.size>6) images.delete(images.keys().next().value!);
  return ready;
}

function attach(player:HTMLElement) {
  const slider = player.querySelector('input')!;
  const speed = player.querySelector('select')!;
  const output = player.querySelector('output')!;
  const controls = player.querySelector<HTMLElement>('.playback')!;
  const error = player.querySelector<HTMLElement>('[data-error]')!;
  const action=(key:string)=>player.querySelector<HTMLButtonElement>('[data-action="'+key+'"]')!;
  const max = Number(slider.max);
  const tracks = Array.from(player.querySelectorAll<HTMLElement>('[data-run]'),el=>{
    const canvas=el.querySelector('canvas')!;
    const ctx=canvas.getContext('2d',{alpha:false})!;
    ctx.imageSmoothingEnabled=false;
    const run=el.dataset.run as Track;
    const pad=el.querySelector<SVGElement>('.pad')!;
    return {run,canvas,ctx,pad,poster:el.querySelector('img')!,position:el.querySelector<HTMLElement>('[data-position]')!,
      status:el.querySelector<HTMLElement>('[data-state]')!,keys:Array.from(el.querySelectorAll<SVGElement>('[data-key]'))};
  });
  const query=Number(new URL(location.href).searchParams.get('frame'));
  let frame=Number.isInteger(query) && query>=1 && query<=max ? query : slider.valueAsNumber;
  let token=0, raf=0, last=0, remainder=0;
  function pause(){
    cancelAnimationFrame(raf);
    raf=0;
    player.removeAttribute('data-running');
    action('play').setAttribute('aria-label','Play');
  }
  async function render(){
    const request=++token;
    const at=frame;
    try {
      const pending=tracks.map(async track=>{
        const run=runs[track.run];
        const row=run.frames[Math.min(at,run.finishFrame)-1];
        const tile=row.frame-1;
        const page=Math.floor(tile/tileCount);
        const image=await sheet(run.sheets[page]);
        if(tile%tileCount>48 && run.sheets[page+1]) void sheet(run.sheets[page+1]).catch(()=>{});
        return {track,row,image,tile};
      });
      const loaded=await Promise.all(pending);
      if(request!==token) return;
      for(const {track:t,row:r,image,tile} of loaded){
        t.ctx.drawImage(image,tile%columns*width,Math.floor(tile%tileCount/columns)*height,width,height,0,0,width,height);
        t.canvas.hidden=false;
        t.poster.hidden=true;
        t.canvas.setAttribute('aria-label',(t.run==='delayed'?'Delayed':'Immediate')+' boost, frame '+r.frame);
        t.position.textContent=r.mode===2 ? 'Finished at frame '+r.frame : r.mode===0 ? 'Before race' : r.progress+(r.progress===1?' progress unit':' progress units');
        t.status.textContent=r.stall ? 'Stall · '+r.stall+(r.stall===1?' tick':' ticks') : r.tick+' racing '+(r.tick===1?'tick':'ticks');
        const held=t.keys.filter(el=>{
          const down=r.polls>0 && Boolean(r.pad & capture.buttons[el.dataset.key as keyof typeof capture.buttons]);
          el.classList.toggle('held',down);
          return down;
        }).map(el=>el.dataset.key);
        t.pad.setAttribute('aria-label',!r.polls?'No controller poll':held.length?'Held '+held.join(' + '):'No buttons held');
        t.pad.setAttribute('data-frame',String(r.frame));
      }
      slider.value=String(at);
      slider.setAttribute('aria-valuetext','Frame '+at+' of '+max);
      output.value='Frame '+at;
      action('prev').disabled=at<=1;
      action('next').disabled=at>=max;
      controls.hidden=false;
      error.hidden=true;
      if(at===max) action('play').setAttribute('aria-label','Replay');
      player.dataset.frame=String(at);
    } catch {
      if(request===token){ pause();error.hidden=false; }
    }
  }
  function seek(value:number){
    pause();
    frame=Math.max(1,Math.min(max,value));
    void render();
  }
  function tick(now:number) {
    // 1× is a viewing speed of 60 video frames/s. Race times use the recorded ticks.
    // The first paint timestamp can precede the click. Never step back to frame 0.
    now=Math.max(now,last);
    remainder += (now-last) * Number(speed.value) * 60 / 1000;
    last=now;
    const count=Math.floor(remainder);
    if(count) {
      remainder-=count;
      frame=Math.min(max,frame+count);
      void render();
    }
    if(frame===max) pause();
    else raf=requestAnimationFrame(tick);
  }
  action('play').onclick=()=>{
    if(raf){pause();return;}
    if(frame===max){frame=1;void render();}
    player.dataset.running='';
    action('play').setAttribute('aria-label','Pause');
    last=performance.now();remainder=0;
    raf=requestAnimationFrame(tick);
  };
  action('prev').onclick=()=>seek(frame-1);
  action('next').onclick=()=>seek(frame+1);
  action('reset').onclick=()=>seek(1);
  slider.oninput=()=>seek(slider.valueAsNumber);
  for(const cue of player.querySelectorAll<HTMLButtonElement>('[data-frame]')){
    if(cue.tagName==='BUTTON') cue.onclick=()=>seek(Number(cue.dataset.frame));
  }
  document.addEventListener('visibilitychange',()=>{if(document.hidden)pause();});
  void render();
}

document.querySelectorAll<HTMLElement>('[data-replay]').forEach(attach);
