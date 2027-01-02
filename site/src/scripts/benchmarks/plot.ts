import { baseline, short, time, measure, speed, rate, type View } from '../../lib/benchmark-series';
import { median } from '../../lib/history-data';

const ns='http://www.w3.org/2000/svg';
const ink='#30221f', after='#34565b', accent='#8b3326', grid='#b49a7b', muted='#594135';
type Attributes = Record<string, string | number>;

function svg<K extends keyof SVGElementTagNameMap>(tag:K, attrs:Attributes, text?:string) {
  const element = document.createElementNS(ns,tag);
  for (const [key,value] of Object.entries(attrs)) element.setAttribute(key,String(value));
  if (text !== undefined) element.textContent=text;
  return element;
}

function scale(values:number[]) {
  const min=Math.min(...values), max=Math.max(...values);
  const ideal=Math.max(max-min,max*0.02)/4;
  const unit=10**Math.floor(Math.log10(ideal));
  const step=([1,2,2.5,5,10].find(n=>n*unit>=ideal)??10)*unit;
  const low=Math.max(0, Math.floor(min/step)-Number(min%step<step*.25));
  const high=Math.max(low+3,Math.ceil(max/step)+Number(max%step>step*.75 || max%step===0));
  return {start:low*step,stop:high*step,ticks:Array.from({length:high-low+1},(_,i)=>(low+i)*step)};
}

export function drawPlot(container:HTMLElement, view: View, spread:boolean, select:(index:number)=>void) {
  const {chosen, points}=view;
  const frames=chosen.sample.frames;
  const format=(v:number)=>frames?speed(v):time(v,5);
  const value=(ns:number)=>frames?rate(frames,ns):ns;
  const rows=points.map(p=>{
    const reference=baseline(view,p);
    const samples=p.sample.values.map(value);
    return {
      center:value(median(p.sample.values)),min:Math.min(...samples),max:Math.max(...samples),
      base:reference ? value(median(reference.values)):null,
    };
  });
  const width=Math.max(240,container.clientWidth);
  const narrow=width<440;
  const height=narrow?213:238;
  const {start,stop,ticks}=scale(rows.flatMap(r=>[r.center,r.base??r.center,...(spread?[r.min,r.max]:[])]));
  const graph=svg('svg',{width, height,viewBox:'0 0 '+width+' '+height,role:'img',
    'aria-labelledby':'history-title history-subtitle','aria-describedby':'history-legend'});
  const left=14+Math.max(...ticks.map(t=>format(t).length))*(narrow?7.4:8.7);
  const right=width-(narrow?30:36), top=14,bottom=height-36;
  const x=(i:number)=>left+(right-left)*(points.length===1 ? 0.5 : i/(points.length-1));
  const y=(v:number)=>bottom-(bottom-top)*((v-start)/(stop-start));
  const font={'font-family':'Chivo,Arial,sans-serif','font-size':narrow?12:14,'font-variant-numeric':'tabular-nums'};
  for(const t of ticks){
    graph.append(svg('line',{x1:left-2,y1:y(t),x2:right+2,y2:y(t),stroke:grid}),
      svg('text',{...font,x:left-10,y:y(t)+4,'text-anchor':'end',fill:muted},format(t)));
  }
  const step=Math.max(1,Math.floor((right-left)/(narrow?76:98)));
  // Reserve one full label width even when rounding falls on adjacent commits.
  const marked=new Set(Array.from({length:step+1},(_,i)=>Math.round(i*(points.length-1)/step)));
  let previous=-Infinity;
  for (const i of marked) {
    if(i!==points.length-1 && (x(i)-previous<68 || right-x(i)<68)) continue;
    previous=x(i);
    graph.append(svg('text',{...font,x:x(i),y:height-9,'text-anchor':'middle',fill:ink},short(points[i].run.revision)));
  }

  const index=points.indexOf(chosen);
  graph.append(svg('line',{x1:x(index),x2:x(index),y1:top,y2:bottom,stroke:accent,'stroke-dasharray':'3 3'}));
  let connected=false;
  let d='';
  for (const [i,r] of rows.entries()) {
    if (r.base!==null) d+=(connected?' L':' M')+x(i)+' '+y(r.base);
    connected=r.base!==null;
  }
  if (d) graph.append(svg('path',{d,stroke:ink,'stroke-dasharray':'6 4',fill:'none','stroke-width':1.75}));
  const line=rows.map((r,i)=>x(i)+','+y(r.center)).join(' ');
  graph.append(svg('polyline',{points:line,stroke:after,'stroke-width':3,fill:'none','stroke-linejoin':'round'}));
  for(const [i,r] of rows.entries()){
    const cx=x(i),cy=y(r.center);
    if(spread) {
      const a=y(r.min),b=y(r.max);
      graph.append(svg('path',{d:'M'+cx+' '+a+'V'+b+'m-4 0h8M'+(cx-4)+' '+a+'h8',stroke:after,opacity:.85,'stroke-width':1.5}));
    }
    if(r.base!==null) graph.append(svg('rect',{x:cx-4,y:y(r.base)-4,width:8,height:8,fill:ink}));
    const selected=chosen===points[i];
    graph.append(svg('circle',{cx,cy,r:selected?7.5:4.5,stroke:'#f0d6ad','stroke-width':1.8,fill:selected?accent:after}));
  }

  // One full-height target per commit. A range input provides the same
  // navigation by keyboard, including when points are dense on a phone.
  const tip=document.createElement('span');
  tip.className='chart-tip';
  tip.hidden=true;
  for (const [i,p] of points.entries()) {
    const a=i===0?left-10:(x(i-1)+x(i))/2;
    const b=i===points.length-1?right+10:(x(i)+x(i+1))/2;
    const area=svg('rect',{x:a,y:0,width:b-a,height,fill:'transparent',cursor:'pointer'});
    area.addEventListener('pointerenter',()=>{
      tip.textContent=short(p.run.revision)+' · '+measure(p.sample,median(p.sample.values));
      tip.hidden=false;
      tip.style.left=Math.min(width-tip.offsetWidth,Math.max(0,x(i)-tip.offsetWidth/2))+'px';
      tip.style.top=(y(rows[i].center)<55?height-75:4)+'px';
    });
    area.addEventListener('pointerleave',()=>{ tip.hidden=true; });
    area.addEventListener('click',()=>select(i));
    graph.append(area);
  }
  container.replaceChildren(graph,tip);
}
