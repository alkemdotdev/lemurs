import {test,expect,type Page} from '@playwright/test';
import {readFile} from 'node:fs/promises';
import snapshot from '../src/lib/benchmark-history.json' with { type: 'json' };

const route='/docs/benchmarks/';
// Pages may have refreshed the release archive after this checkout was built.
async function served(page:Page):Promise<typeof snapshot> {
  const href = await page.locator('#history-download').evaluate((a:HTMLAnchorElement)=>a.href);
  const response = await page.request.get(href);
  expect(response.ok()).toBe(true);
  return response.json();
}
const seven=(s:string)=>s.slice(0,7);
const median=(values:number[])=>[...values].sort((a,b)=>a-b)[Math.floor(values.length/2)];
const format=(n:number)=>n.toLocaleString('en-US',{maximumFractionDigits:1})+' frames/s';
async function viewport(page:Page) {
  await expect.poll(()=>page.evaluate(()=>document.documentElement.scrollWidth-innerWidth)).toBeLessThanOrEqual(1);
  await page.evaluate(()=>document.fonts.ready);
  await expect.poll(()=>page.locator('#history-plot svg').evaluate(svg=>{
    const bounds=svg.getBoundingClientRect();
    return [...svg.querySelectorAll('text')].every(label=>{
      const r=label.getBoundingClientRect();
      return r.left>=bounds.left-1 && r.right<=bounds.right+1;
    });
  })).toBe(true);
}
async function file(page:Page,selector:string) {
  const download=page.waitForEvent('download');
  await page.locator(selector).click();
  return readFile(await (await download).path(),'utf8');
}

test('scrub comparable measurements, inspect the paired baseline and reload a fixed comparison',async({page})=>{
  await page.goto('/docs/');
  await page.locator('main a[href="'+route+'"]').click();
  await expect(page.locator('#history-title')).toHaveText('NES frame time');
  await expect(page.locator('#baseline')).toHaveValue('parent');
  await viewport(page);
  const seek=page.getByRole('slider',{name:'Inspect commit'});
  const selected=page.locator('[data-revision]');
  const history=await served(page);
  const matches=await page.locator('#baseline option').evaluateAll(opts=>opts.map(o=>(o as HTMLOptionElement).value));
  const run=[...history.runs].reverse().find(r=>r.base && matches.includes(r.revision))!;
  await page.goto(route+'?workload=frame_ns&commit='+run.revision);
  await expect(selected).toHaveText(seven(run.revision));
  await expect(page.locator('[data-diff]')).toHaveAttribute('href','https://github.com/alkemdotdev/lemurs/compare/'+run.base+'..'+run.revision);
  const sample=run.measurements.find(m=>m.workload==='frame_ns')!;
  await expect(page.locator('#history-table tbody tr').filter({hasText:seven(run.revision)}).first()).toContainText(
    median(sample.values).toLocaleString('en-US')+'ns');
  const trial=page.locator('.history .trials');
  await trial.locator('summary').click();
  await expect(trial.locator('tbody tr')).toHaveCount(36);
  await expect(trial.locator('tbody tr').nth(3).locator('td')).toHaveText(
    ['1',sample.values[0].toLocaleString('en-US')+'ns',sample.baseline![0].toLocaleString('en-US')+'ns']);
  await trial.locator('summary').click();
  await seek.press('Home');
  await expect(seek).toHaveValue('1');
  const first=new URL(page.url()).searchParams.get('commit')!;
  await page.locator('#baseline').selectOption(first);
  await page.getByRole('button',{name:'Next commit'}).click();
  await expect(seek).toHaveValue('2');
  await expect(page.locator('[data-diff]')).toHaveAttribute('href',new RegExp(first+'\\.\\.'));
  await page.locator('#ranges').check();
  const second=await selected.innerText();
  await page.reload();
  await expect(selected).toHaveText(second);
  await expect(page.locator('#baseline')).toHaveValue(first);
  await expect(page.locator('#ranges')).toBeChecked();
  await page.getByRole('button',{name:'Previous commit'}).click();
  await expect(page.locator('[data-delta]')).toHaveText('Equal time');
  await seek.press('ArrowRight');
  await expect(selected).toHaveText(second);
  await seek.press('ArrowLeft');
  await expect(selected).toHaveText(seven(first));
  const other=history.runs.find(r=>r.cpu && r.cpu!==run.cpu)!;
  await page.locator('#commit').selectOption(other.revision);
  await expect(selected).toHaveText(seven(other.revision));
  await expect(page.locator('#machine option:checked')).toContainText(other.cpu!.replaceAll('(R)','').replace(/^Intel |^AMD | \d+-Core Processor$/g,''));
  await viewport(page);
});

test('NES scenes compare each measured engine with the same run of TetaNES',async({page})=>{
  await page.goto('/docs/nes-benchmarks/');
  await page.locator('main a[href^="'+route+'"]').click();
  await expect(page.locator('#workload')).toHaveValue('ntsc-audio-v1');
  const history=await served(page);
  for(const mode of ['av','rgb','state','raw']) {
    await page.locator('#mode').selectOption(mode);
    await page.locator('#engine').selectOption('Lemurs native');
    await expect(page.locator('#baseline')).toHaveValue('tetanes');
    const sha=await page.locator('#commit').inputValue();
    const r=history.runs.find(row=>row.revision===sha)!;
    const entry=(engine:string)=>r.measurements.find(m=>m.workload==='ntsc-audio-v1'&&m.mode===mode&&m.engine===engine)!;
    const candidate=entry('Lemurs native');
    const base=entry('TetaNES 1.0.0');
    await expect(page.locator('[data-value]')).toHaveText(format(candidate.frames!*1e9/median(candidate.values)));
    const gain=median(base.values)/median(candidate.values);
    await expect(page.locator('[data-delta]')).toHaveText(gain.toFixed(2)+'× speed');
    await expect(page.locator('#history-legend')).toContainText('TetaNES 1.0.0 = 1.00×');
    await viewport(page);
  }
  await page.locator('#engine').selectOption('TetaNES 1.0.0');
  await expect(page.locator('#baseline option[value=tetanes]')).toHaveCount(0);
  await page.locator('#workload').selectOption('frame_ns');
  await page.locator('#machine').selectOption({index:1});
  const cpu=await page.locator('#machine option:checked').innerText();
  await expect(page.locator('[data-machine]')).toContainText(cpu.split(' · ')[0]);
  await viewport(page);
});

test('export and reopen a local dataset without exposing files or mixing hardware',async({page})=>{
  await page.goto(route);
  await expect(page.locator('#explorer')).toBeVisible();
  const json=await file(page,'#history-download');
  const history=JSON.parse(json) as typeof snapshot;
  expect(history).toEqual(await served(page));
  const csv=await file(page,'#history-csv');
  expect(csv.trim().split(/\r?\n/)).toHaveLength(1+33*await page.locator('#history-table tbody tr').count());
  const requests:string[]=[];
  page.on('request',request=>requests.push(request.url()));
  const local=structuredClone(history.runs.at(-1)!);
  local.title='<img src=x onerror=alert(1)>';
  local.cpu='Local CPU';
  const open=async (body:string)=>page.locator('#history-file').setInputFiles({
    name:'private.json',mimeType:'application/json',buffer:Buffer.from(body),
  });
  await open(JSON.stringify({schema:1,runs:[local,history.runs.at(-2)!]}));
  await expect(page.locator('#history-origin')).toContainText('Local file · 2 commits');
  await expect(page.locator('#history-table tbody tr')).toHaveCount(1);
  await expect(page.locator('[data-share]')).toBeHidden();
  await expect(page.locator('[data-subject]')).toHaveText(local.title);
  await expect(page.locator('[data-subject] img')).toHaveCount(0);
  await expect(page.getByRole('slider')).toBeDisabled();
  await expect(page.locator('#machine option')).toHaveCount(2);
  await open('{"schema":99}');
  await expect(page.locator('[data-error]')).toContainText('unchanged');
  await expect(page.locator('[data-subject]')).toHaveText(local.title);
  expect(requests).toEqual([]);
  await page.locator('#history-restore').click();
  await expect(page.locator('#history-origin')).toContainText('Archive');
  await expect(page.locator('[data-share]')).toBeVisible();
  await expect(page.locator('[data-error]')).toBeHidden();
});

test('show readable measurements during an outage and retry the archive',async({page})=>{
  await page.route('**/*benchmark-history*.json',r=>r.fulfill({status:503}), {times:1});
  await page.goto(route);
  await expect(page.locator('[data-error]')).toContainText('Could not read');
  await expect(page.locator('.static-data table')).toBeVisible();
  await page.locator('#history-restore').click();
  await expect(page.locator('#explorer')).toBeVisible();
  await expect(page.locator('[data-error]')).toBeHidden();
});

test('without scripts the initial chart has a complete table and downloadable JSON',async({browser})=>{
  const page=await browser.newPage({javaScriptEnabled:false,viewport:{width:320,height:680}});
  await page.goto(route);
  await expect(page.locator('.static-data h2')).toContainText('NES');
  await expect(page.locator('.static-data table')).toBeVisible();
  await expect(page.locator('.loading')).toBeHidden();
  await expect(page.locator('.static-data a').first()).toHaveAttribute('href',/\/commit\/[0-9a-f]{40}$/);
  await expect(page.locator('#history-download')).toHaveAttribute('download','lemurs-history.json');
  await page.close();
});

test('a local NES comparison needs matching warmups and trial counts',async({page})=>{
  await page.goto(route);
  await expect(page.locator('#explorer')).toBeVisible();
  const run=snapshot.runs.find(r=>r.measurements.some(m=>m.mode==='av' && m.engine==='Lemurs native'))!;
  const candidate=run.measurements.find(m=>m.engine==='Lemurs native' && m.mode==='av')!;
  const reference=run.measurements.find(m=>m.engine==='TetaNES 1.0.0' && m.mode==='av' && m.workload===candidate.workload)!;
  for(const [expected,change] of [
    [true,{}],
    [false,{warmup:reference.warmup===24 ? 25 : 24}],
    [false,{values:reference.values.slice(0,-1)}],
    [false,{rom_sha256:'0'.repeat(64)}],
    [true,{video_format:reference.video_format==='RGB565'?'0RGB1555':'RGB565'}],
  ] as const) {
    const title='Trial plan '+JSON.stringify(change);
    const local={...run,title,measurements:[candidate,{...reference,...change}]};
    await page.locator('#history-file').setInputFiles({
      name:'test.json',mimeType:'application/json',
      buffer:Buffer.from(JSON.stringify({schema:1,runs:[local]})),
    });
    await expect(page.locator('#history-origin')).toContainText('Local file');
    await expect(page.locator('[data-subject]')).toHaveText(title);
    await expect(page.locator('#history-title')).toContainText('NES emulator speed');
    await expect(page.locator('#baseline option[value=tetanes]')).toHaveCount(expected ? 1 : 0);
    await expect(page.locator('[data-error]')).toBeHidden();
    if(!expected) await expect(page.locator('[data-base]')).toHaveText('No matching baseline');
  }
});
