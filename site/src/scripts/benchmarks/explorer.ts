import {readHistory, exportHistory, historyCsv, median, MAX_HISTORY_BYTES, type History} from '../../lib/history-data';
import {
  allSeries, baseline, cpu, date, difference, label, measure, modes, ratio,
  reference, resolve, retest, rounds, short, type Point, type Selection, type View,
} from '../../lib/benchmark-series';
import {drawPlot} from './plot';

const repo='https://github.com/alkemdotdev/lemurs';
const page=document.querySelector<HTMLElement>('article.history')!;
const get=<T extends HTMLElement=HTMLElement>(selector:string)=>page.querySelector<T>(selector)!;
const text=(selector:string,value:string)=>{ get(selector).textContent=value; };
const select=(id:string)=>get<HTMLSelectElement>('#'+id);
const range=get<HTMLInputElement>('input[type=range]');
const spread=get<HTMLInputElement>('#ranges');
const graph=get('#history-plot');
const input=get<HTMLInputElement>('#history-file');
const download=get<HTMLAnchorElement>('#history-download');
const archiveUrl=download.href;
const share=get<HTMLButtonElement>('[data-share]');
const open=get<HTMLButtonElement>('#history-open');
const restore=get<HTMLButtonElement>('#history-restore');
const formatNs=(ns:number)=>ns.toLocaleString('en-US')+'ns';
const error=get('[data-error]');
function notice(message=''){
  error.hidden=!message;
  error.textContent=message;
}

function choices(id:string,items:string[][],value:string){
  const element=select(id);
  element.replaceChildren(...items.map(([id,label])=>new Option(label,id)));
  element.value=value;
  element.disabled=items.length<2;
}
function refreshControls(view:View) {
  choices('workload',[...view.workloads].map(([key,m])=>[key,label(m)]),view.workload);
  choices('engine',view.engines.map(engine=>[engine,engine]),view.engine);
  select('engine').parentElement!.hidden=view.engines.length===1;
  choices('mode',view.modes.map(key=>[key,modes[key]??key]),view.mode);
  select('mode').parentElement!.hidden=view.mode==='micro';
  choices('machine',view.hosts.map(series=>{
    const run=series.at(-1)!.run;
    const suffix=series.length>1?series.length+' commits':short(run.revision);
    return [run.revision,cpu(run).replace(/^Intel |^AMD | \d+-Core$/g,'')+' · '+suffix];
  }),view.points.at(-1)!.run.revision);
  const runs=view.hosts.flat().map(p=>p.run).sort((a,b)=>Date.parse(b.measured_at)-Date.parse(a.measured_at));
  const month=new Intl.DateTimeFormat('en-US',{month:'short',day:'numeric',timeZone:'UTC'});
  choices('commit',runs.map(run=>[run.revision,short(run.revision)+' · '+month.format(Date.parse(run.measured_at))]),view.chosen.run.revision);
  const references = view.points.map(({run})=>[run.revision,short(run.revision)+' · '+date(run).slice(0,10)]);
  if(view.paired)references.unshift(['parent','Parent commit, same runner']);
  if(view.tetanes)references.unshift(['tetanes',reference+' per job']);
  if(!view.base) references.splice(0,references.length,['','No baseline recorded']);
  choices('baseline',references,view.base);
}

function link(el:HTMLAnchorElement,href?:string) {
  el.hidden=!href;
  if(href)el.href=href;
  else el.removeAttribute('href');
}
function diffUrl(view:View,p:Point){
  const ref=baseline(view,p);
  return ref && ref.revision!==p.run.revision ? repo+'/compare/'+ref.revision+'..'+p.run.revision : undefined;
}
function outcome(value:number,baseline:number,emulatorComparison:boolean) {
  // Reserve color for the ratio against another emulator. Small time
  // differences in separate measurements cannot establish an improvement.
  if(!emulatorComparison || value===baseline)return 'neutral';
  return value>baseline?'longer':'shorter';
}

function inspect(view:View) {
  const {chosen,points,base}=view;
  const {run,sample}=chosen;
  const {revision}=run;
  const ref=baseline(view,chosen);
  const center=median(sample.values);
  const index=points.indexOf(chosen);
  const compare=base==='parent'?'Parent median':base==='tetanes'?reference:short(base);
  const name=sample.frames ? 'NES emulator speed · '+label(sample) : label(sample)+' time';
  const work=sample.frames ? 'NTSC · '+modes[sample.mode]+' · '+sample.frames+' frames per trial'
    : sample.label.split(' · ').at(-1)!;
  text('#history-title',name);
  text('#history-subtitle',sample.engine+' · '+work+' · '+sample.values.length+' trials · '+(sample.frames?'higher':'lower')+' is better');
  text('[data-machine]',cpu(run)+' · '+run.runner+' · '+run.machine);
  text('[data-legend]',compare+(base==='tetanes'?' = 1.00×':''));
  get('[data-line]').hidden=!base;
  text('[data-revision]',short(revision));
  link(get('[data-revision]'),repo+'/commit/'+revision);
  text('[data-date]',date(run)+' UTC');
  text('[data-subject]',run.title??'');
  text('[data-value]',measure(sample,center));
  text('[data-base]',ref?'vs. '+measure(sample,median(ref.values))+' · '+ref.label:'No matching baseline');
  const delta=get('[data-delta]');
  if(ref){
    const ns=median(ref.values);
    delta.textContent=sample.frames?ratio(ns/center)+' speed':difference(center,ns);
    delta.dataset.outcome=outcome(center,ns,base==='tetanes');
  } else delta.textContent='';
  link(get('[data-diff]'),diffUrl(view,chosen));
  link(get('[data-run]'),run.run_id ? repo+'/actions/runs/'+run.run_id:undefined);
  link(get('[data-raw]'),run.asset ? repo+'/releases/download/'+run.asset:undefined);
  get<HTMLButtonElement>('[data-prev]').disabled=index===0;
  get<HTMLButtonElement>('[data-next]').disabled=index===points.length-1;
  range.max=String(points.length);
  range.value=String(index+1);
  range.disabled=points.length<2;
  range.setAttribute('aria-valuetext',short(revision)+' · '+measure(sample,center));
  text('[data-position]',(index+1)+' / '+points.length);

  text('[data-series]',name+' · '+sample.engine+' · '+cpu(run)+' · '+(points.length===1?'1 matching commit':points.length+' matching commits'));
  text('[data-notice]',base==='parent'
    ? 'Differences include timing noise. Retest a change if its median exceeds the parent in all 3 rounds.'
    : base==='tetanes'?'The speed ratio uses TetaNES on the same scene and output in each job.'
    : base?'All rows use the selected commit as a fixed baseline. Separate jobs can differ in load.'
    : 'This setup has a single measurement and no baseline.');
  text('[data-unit]',sample.frames?'Median speed':'Median time');
  text('[data-reference]',compare||'Baseline');
  text('[data-change]',sample.frames?'Speed ratio':'Time change');
}

function cell(row:HTMLTableRowElement,value:string) {
  const td=row.insertCell();
  td.textContent=value;
  return td;
}

function showRecords(view:View, pick:(index:number)=>void) {
  const body=get<HTMLTableSectionElement>('#history-table tbody');
  body.replaceChildren();
  for(let i=view.points.length-1;i>=0;i--) {
    const point=view.points[i];
    const {run,sample}=point;
    const ref=baseline(view,point);
    const row=body.insertRow();
    const header=document.createElement('th');
    header.scope='row';
    const button=document.createElement('button');
    button.type='button';
    button.textContent=short(run.revision);
    button.setAttribute('aria-label','Inspect '+short(run.revision));
    button.setAttribute('aria-pressed',String(point===view.chosen));
    button.addEventListener('click',()=>{
      pick(i);
      range.focus({preventScroll:true});
      get('.chart').scrollIntoView({block:'nearest'});
    });
    const title=document.createElement('span');
    title.textContent=run.title??date(run)+' UTC';
    header.append(button,title);
    row.append(header);
    const ns=median(sample.values);
    const summary=cell(row,measure(sample,ns));
    const exact=document.createElement('small');
    exact.textContent=formatNs(ns);
    summary.append(exact);
    if(ref) {
      const referenceNs=median(ref.values);
      const base=cell(row,measure(sample,referenceNs));
      const refValue=document.createElement('small');
      refValue.textContent=ref.label;
      base.append(refValue);
      base.title=formatNs(referenceNs);
      const inline=document.createElement('small');
      inline.className='stacked-reference';
      inline.textContent='vs. '+measure(sample,referenceNs);
      summary.append(inline);
      const value=cell(row,sample.frames?ratio(referenceNs/ns):difference(ns,referenceNs));
      value.dataset.outcome=outcome(ns,referenceNs,view.base==='tetanes');
      if(ref.paired && retest(point)){
        const hint=document.createElement('strong');
        hint.textContent='Retest · 3/3 slower';
        value.append(hint);
      }
    } else {
      cell(row,'Unpaired');
      cell(row,'—');
    }
    const url=diffUrl(view,point);
    const source=document.createElement('a');
    source.textContent=url?'Diff':'Commit';
    source.href=url??repo+'/commit/'+run.revision;
    source.setAttribute('aria-label',source.textContent+' for '+short(run.revision));
    const code=row.insertCell();
    code.className='code-link';
    code.append(source);
  }
}

function showTrials(view:View) {
  const {run,sample}=view.chosen;
  const ref=baseline(view,view.chosen);
  const details=get('#provenance');
  details.replaceChildren();
  const add=(title:string,value:string|null)=>{
    if(!value)return;
    const dt=document.createElement('dt');
    const dd=document.createElement('dd');
    dt.textContent=title;
    dd.textContent=value;
    details.append(dt,dd);
  };
  add('Measured commit',run.revision);
  add('Machine',cpu(run)+' · '+run.system+' '+run.machine+(run.cpu_count?' · '+run.cpu_count+' CPUs':''));
  add('Runner',run.runner+(run.image_version?' · '+run.image_version:''));
  add('Lean',run.toolchains.lean);
  add('Rust',run.toolchains.rust);
  add('Workload fingerprint',run.fingerprint);
  add('Scene SHA-256',sample.rom_sha256);
  add('Video format',sample.video_format);
  const table=get<HTMLTableElement>('#samples');
  table.caption!.textContent='Trial times · '+label(sample)+' · '+sample.engine;
  const head=table.tHead!;
  head.replaceChildren();
  const row=head.insertRow();
  const headings=['Trial',short(run.revision)];
  if(ref)headings.push(ref.label);
  for(const title of headings) {
    const th=document.createElement('th');
    th.scope='col';
    th.textContent=title;
    row.append(th);
  }
  const body=table.tBodies[0];
  body.replaceChildren();
  const trial=(name:string,ns:number,base?:number)=>{
    const row=body.insertRow();
    cell(row,name);
    cell(row,formatNs(ns));
    if(base!==undefined)cell(row,formatNs(base));
  };
  if(ref?.paired) {
    const previous=rounds(ref.values);
    const now=rounds(sample.values);
    const slower=now.filter((t,i)=>t>previous[i]).length;
    text('[data-rule]',slower+' of 3 paired rounds took longer than the parent. '+(slower===3?'Retest before attributing the change to code.':''));
    now.forEach((ns,i)=>trial('Round '+(i+1)+' median',ns,previous[i]));
  } else {
    text('[data-rule]',sample.frames?'Each trial covers '+sample.frames+' frames after '+sample.warmup+' warmup frames.':'Times exclude compilation and startup.');
  }
  sample.values.forEach((ns,i)=>trial(String(i+1),ns,ref?.values[i]));
}

function save(name:string,type:string,data:string) {
  const url=URL.createObjectURL(new Blob([data],{type}));
  const a=document.createElement('a');
  a.href=url;
  a.download=name;
  a.click();
  setTimeout(()=>URL.revokeObjectURL(url),1000);
}

function explorer(data:History, local:boolean) {
  const groups=allSeries(data);
  const params=new URLSearchParams(local?'':location.search);
  let view=resolve(groups,Object.fromEntries(params));
  spread.checked=params.get('range')==='1';
  const draw=()=>drawPlot(graph,view,spread.checked,pick);
  let previous: View | undefined;

  function update(changes:Selection={},initial=false) {
    const current=view.chosen;
    view=resolve(groups,{workload:view.workload,engine:view.engine,mode:view.mode,
      base:view.base,commit:current.run.revision,...changes});
    const {workload,engine,base,mode,chosen}=view;
    const next=new URLSearchParams({workload,engine,mode,commit:chosen.run.revision});
    if(base)next.set('base',base);
    if(spread.checked)next.set('range','1');
    if(!local && !initial) history.replaceState(null,'','?'+next);
    share.onclick=async()=>{
      const url=new URL('?'+next,location.href).href;
      try {
        await navigator.clipboard.writeText(url);
        share.textContent='Copied';
        setTimeout(()=>share.textContent='Copy link',1800);
      } catch { window.prompt('Copy this link',url); }
    };
    if(initial || changes.workload || changes.engine || changes.mode || !view.points.includes(current)) {
      refreshControls(view);
    } else {
      select('commit').value=chosen.run.revision;
      select('baseline').value=base;
    }
    inspect(view);
    draw();
    showTrials(view);
    if(previous?.points!==view.points || previous.base!==view.base) {
      showRecords(view,pick);
    } else {
      for(const [i,button] of page.querySelectorAll('#history-table button').entries()) {
        button.setAttribute('aria-pressed',String(view.points.at(-1-i)===chosen));
      }
    }
    previous=view;
  }
  function pick(i:number) {
    const point=view.points[i];
    if(point) update({commit:point.run.revision});
  }

  text('#history-origin',(local?'Local file · ':'Archive · ')+data.runs.length+
    (data.runs.length===1?' commit':' commits')+' · through '+date(data.runs.at(-1)!).slice(0,10)+' UTC');
  open.hidden=false;
  restore.hidden=!local;
  share.hidden=local;
  download.onclick=event=>{
    event.preventDefault();
    save('lemurs-history.json','application/json',exportHistory(data));
  };
  get('#history-fallback').hidden=true;
  get('#explorer').hidden=false;
  get('#history-csv').onclick=()=>{
    const runs=view.points.map(({run,sample})=>({...run,measurements:[sample]}));
    save('lemurs-'+view.workload+'.csv','text/csv',historyCsv({schema:1,runs}));
  };
  for(const key of ['workload','engine','mode','baseline','machine','commit'] as const) {
    const element=select(key);
    element.onchange=()=> {
      const field=key==='baseline'?'base':key==='machine'?'commit':key;
      notice();
      update({[field]:element.value});
    };
  }
  range.oninput=()=>pick(Number(range.value)-1);
  get('[data-prev]').onclick=()=>pick(Number(range.value)-2);
  get('[data-next]').onclick=()=>pick(Number(range.value));
  spread.onchange=()=>update();
  const observer=new ResizeObserver(draw);
  observer.observe(graph);
  update({},true);
  if(!local && ['workload','engine','mode','commit','base'].some(key=>params.has(key) &&
    params.get(key)!==({workload:view.workload,engine:view.engine,mode:view.mode,
      commit:view.chosen.run.revision,base:view.base} as Record<string,string>)[key]))
    notice('Some requested measurements are unavailable. The chart shows a compatible selection.');
  return ()=>observer.disconnect();
}

export async function start() {
  let release: (()=>void)|undefined, current=0, archive:History|undefined;
  async function load(file?:File) {
    const next=++current;
    notice();
    try{
      let data=archive;
      if(file){
        if(file.size>MAX_HISTORY_BYTES)throw Error('The history file exceeds 8MB.');
        const body=await file.text();
        if(next!==current)return;
        let parsed:unknown;
        try { parsed=JSON.parse(body); }
        catch { throw Error('Choose a JSON file exported from Lemurs history.'); }
        data=readHistory(parsed);
      } else if(!data) {
        const response=await fetch(archiveUrl);
        if(!response.ok)throw Error('Could not read the public archive.');
        data=readHistory(await response.json());
        if(next!==current)return;
        archive=data;
      }
      release?.();
      release=explorer(data,Boolean(file));
    } catch(e){
      if(next!==current)return;
      const problem=e instanceof Error?e.message:'Cannot read these measurements.';
      notice(problem+(release?' The previous chart is unchanged.':''));
      get('.loading').hidden=true;
      restore.hidden=false;
    }
  }
  input.onchange=()=>{
    const file=input.files?.[0];
    if(file)void load(file);
    input.value='';
  };
  open.onclick=()=>input.click();
  open.hidden=false;
  restore.onclick=()=>void load();
  await load();
}
