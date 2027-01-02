import timeline from './timeline.json';
import {chapters,timing} from './splits';
import {fps,fmt} from '../movie';

// An elapsed frame has two independent source positions. A gap on the left
// must not advance, delay, or reuse a picture from either recording.
export function mount(root:HTMLElement) {
  const joe:string[]=JSON.parse(root.dataset.left!);
  const lemurs:string[]=JSON.parse(root.dataset.right!);
  const cache=new Map<string,HTMLImageElement>();
  function fetchPicture(url:string) {
    const cached=cache.get(url);
    if(cached)return cached;
    const img=new Image();
    img.src=url;
    cache.set(url,img);
    return img;
  }
  for (const panel of root.querySelectorAll<HTMLElement>('[data-match]')) {
    const i=Number(panel.dataset.match)-1;
    const {left,right,floor}=timing[i], chapter=chapters[i];
    const {start,end,frames}=timeline.floors[i];
    const extra=timeline.bonus.filter(b=>b.floor===floor);
    const get=<T extends HTMLElement=HTMLElement>(q:string)=>panel.querySelector<T>(q)!;
    const prev=get<HTMLButtonElement>('[data-prev]'), next=get<HTMLButtonElement>('[data-next]');
    const play=get<HTMLButtonElement>('[data-play]'), speed=get<HTMLSelectElement>('select');
    const slider=get<HTMLInputElement>('input[type=range]');
    const buttons=panel.querySelectorAll<HTMLButtonElement>('[data-moment]');
    const alert=get('[role=alert]'),note=get('[data-note]');
    const lanes=[...panel.querySelectorAll<HTMLElement>('[data-lane]')].map(lane=>({
      crop:lane.querySelector<HTMLElement>('.crop')!,
      count:lane.querySelector<HTMLElement>('[data-reading]')!,
      missing:lane.querySelector<HTMLElement>('.missing')!,
    }));
    let elapsed=chapter.initial,token=0,timer=0,playing=false,last=0,credit=0;

    function describe(n:number){
      if(n>end){
        if(n===right.total&&n===left.total)return 'READY disappears on both sides at once.';
        if(n===right.total)return 'READY is gone in our run. Joecurr still has '+(left.total-right.total)+' frames to go.';
        if(n===left.total)return 'Joecurr reaches the next floor. Our run has already had '+(left.total-right.total)+' frames of play.';
        if(floor===4){
          if(n===2133)return 'Watch the first score above PLAYER. The health bonus is about to add 100 points per HP.';
          if(n===2134)return 'Our score rises from 65,820 to 65,920. That is our only 100-point health payment.';
          if(n<2137)return 'Joecurr’s score rises from 73,910 to 74,010. There is one more health payment to come.';
          return 'Joecurr’s second 100 points take the score to 74,110. Our TIME counter has already started dropping.';
        }
        return 'Look at the staircase. Joecurr climbs visible steps. Our knife hit started Thomas higher up and the steps are missing.';
      }
      const action=chapter.cues.findLast(([offset])=>offset<=n);
      return action?.[2]??'Watch both fights. The counters advance together from the same point after READY.';
    }
    function pause() {
      playing=false;
      cancelAnimationFrame(timer);
      play.textContent=elapsed>=end?'Replay':'Play';
    }
    function stop(){
      token++;
      pause();
    }
    function move(lane:number,cell:number,picture:HTMLImageElement|undefined,counter:number,n:number){
      const {count,crop,missing}=lanes[lane];
      count.textContent=fmt(counter);
      missing.hidden=!!picture;
      if(!picture){
        crop.querySelector('img')?.remove();
        return;
      }
      const h=lane?240:224;
      crop.style.setProperty('--x',String(cell%8*256));
      crop.style.setProperty('--y',String(Math.floor(cell%64/8)*h+(lane?8:0)));
      picture.alt=(lane?'Lemurs':'Joecurr')+' on floor '+floor+' at '+fmt(n)+' frames after READY.';
      // The same native sheet can occur on other panels. Never move a
      // shared image node between panels.
      const old=crop.querySelector('img');
      if(old?.src===picture.src)old.alt=picture.alt;
      else if(old)old.replaceWith(picture.cloneNode());
      else crop.appendChild(picture.cloneNode());
    }
    async function paint(n:number){
      const still=n>end;
      const sample=still?extra.find(b=>b.elapsed===n):frames[n-start];
      if(sample===undefined)return false;
      const ticket=++token;
      const tile=sample?.tile, row=right.first+n-1;
      const a=tile===undefined?undefined:fetchPicture(joe[Math.floor(tile/64)]);
      const b=fetchPicture(lemurs[Math.floor(row/64)]);
      const imgs=a?[a,b]:[b];
      if(imgs.some(img=>!img.complete||!img.naturalWidth)){
        try { await Promise.all(imgs.map(img=>img.decode())); }
        catch {
          if(ticket!==token)return false;
          pause();slider.value=String(Math.min(elapsed,end));cache.clear();
          alert.hidden=false;
          alert.textContent='Could not load both pictures at +'+fmt(n)+' frames. Select the frame again to retry.';
          return false;
        }
        last=performance.now();
      }
      if(ticket!==token)return false;
      alert.hidden=true;
      elapsed=n;
      move(0,tile??0,a,left.first+n,n);
      move(1,row,b,row+1,n);
      const label='+'+fmt(n)+' frames';
      get('[data-elapsed-label]').textContent=label+(still?' · Still':'');
      note.textContent=!sample?'Joecurr’s video skips counter '+fmt(left.first+n)+'. Step forward to compare the next available pair.':
        (sample.repeat?'This counter repeats in the video. We show the first picture. ':'')+describe(n);
      slider.hidden=still;
      slider.value=String(Math.min(n,end));
      slider.setAttribute('aria-valuetext',label+' after READY');
      for(const btn of buttons)btn.setAttribute('aria-pressed',String(Number(btn.dataset.moment)===n));
      prev.disabled=n===start;
      next.disabled=still?n===extra.at(-1)?.elapsed:n===end;
      if(n>=end)pause();
      if(!playing)play.textContent=n>=end?'Replay':'Play';
      const upcoming=playing?frames[Math.min(n+64,end)-start]:null;
      const keep=new Set(imgs);
      if(playing&&n<end){
        if(upcoming)keep.add(fetchPicture(joe[Math.floor(upcoming.tile/64)]));
        keep.add(fetchPicture(lemurs[Math.floor((right.first+Math.min(n+64,end)-1)/64)]));
      }
      for(const [src,img] of cache)if(!keep.has(img))cache.delete(src);
      return true;
    }
    function seek(n:number){pause();void paint(n);}
    async function tick(now:number) {
      if(!playing)return;
      credit+=Math.min(100,Math.max(now-last,0))*Number(speed.value)*fps/1000;
      last=now;
      const steps=Math.floor(credit);
      if(steps){
        credit-=steps;
        if(!await paint(Math.min(end,elapsed+steps)))return;
      }
      if(playing)timer=requestAnimationFrame(tick);
    }
    async function begin(n:number){
      document.dispatchEvent(new Event('kungfu-play'));
      if(!await paint(n))return;
      playing=true;
      play.textContent='Pause';
      last=performance.now();
      credit=0;
      timer=requestAnimationFrame(tick);
    }
    function step(by:number){
      if(elapsed<=end)return seek(elapsed+by);
      const i=extra.findIndex(b=>b.elapsed===elapsed);
      seek(extra[i+by]?.elapsed??end);
    }
    document.addEventListener('kungfu-play',stop);
    document.addEventListener('visibilitychange',()=>{if(document.hidden)stop();});
    root.querySelector('#match-'+floor)!.addEventListener('change',()=>{
      document.dispatchEvent(new Event('kungfu-play'));
      seek(chapter.initial);
    });
    prev.onclick=()=>step(-1);
    next.onclick=()=>step(1);
    play.onclick=()=>playing?seek(elapsed):void begin(elapsed>=end?start:elapsed);
    get<HTMLButtonElement>('[data-restart]').onclick=()=>void begin(start);
    slider.oninput=()=>seek(slider.valueAsNumber);
    slider.setAttribute('aria-valuetext','+'+fmt(elapsed)+' frames after READY');
    for(const btn of buttons)btn.onclick=()=>seek(Number(btn.dataset.moment));
    get('.playback').hidden=false;
  }
}
