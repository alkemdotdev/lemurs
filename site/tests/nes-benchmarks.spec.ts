import {test,expect} from '@playwright/test';
import {readFile} from 'node:fs/promises';

const url = '/docs/nes-benchmarks/';
const scenes = ['scroll','background','sprites','cpu','dma','palette','audio'];
const modes = ['raw','state','rgb','av'];
type Entry = {name:string; status:string; reason?:string; mode:string; samples:{elapsed_ns:number}[]};
const fps = (rate:number)=>rate.toLocaleString('en-US',{minimumFractionDigits:1,maximumFractionDigits:1});
function medianTime(e:Entry) {
  const all=e.samples.map(s=>s.elapsed_ns).sort((a,b)=>a-b);
  return (all[Math.floor((all.length-1)/2)] + all[Math.floor(all.length/2)])/2;
}

test('every scene uses its own TetaNES result for the selected output',async ({page})=>{
  await page.goto(url);
  const visible=page.locator('.plot:visible');
  await expect(visible).toHaveAttribute('data-plot','audio-av');
  let measured=0;
  for(const scene of scenes) {
    const report=JSON.parse(await readFile('../benchmarks/nesemu/example/'+scene+'/raw.json','utf8'));
    await page.locator('#scene').selectOption(scene);
    for(const mode of modes) {
      await page.locator('button[data-output="'+mode+'"]').click();
      await expect(visible).toHaveAttribute('data-plot',scene+'-'+mode);
      const entries=(report.engines as Entry[]).filter(e=>e.mode===mode);
      expect(entries).toHaveLength(13);
      const rows=entries.filter(e=>e.status==='measured').sort((a,b)=>medianTime(a)-medianTime(b));
      const baseline=medianTime(rows.find(e=>e.name===report.baseline)!);
      const label=(entry:Entry)=>entry.name.startsWith('Lemurs ')?entry.name:entry.name.split(' ')[0];
      const ranked=visible.locator('tbody tr:visible');
      await expect(ranked).toHaveCount(13);
      const untimed=entries.filter(e=>e.status!=='measured');
      const reasons=await visible.locator('tbody tr.untimed:visible').evaluateAll(lines=>lines.map(tr=>[
        tr.querySelector('th')!.textContent,tr.querySelector('td strong')!.textContent?.toLowerCase(),tr.querySelector('td span')!.textContent,
      ]));
      expect(reasons).toEqual(untimed.map(e=>[label(e),e.status==='inconclusive'?'no verdict':e.status,e.reason]));
      const shown=await visible.locator('tbody tr:not(.untimed)').evaluateAll(lines=>lines.map(tr=>[
        tr.querySelector('button')!.textContent,tr.querySelector('.multiplier')!.textContent,
        tr.querySelectorAll('td')[2].textContent,
      ]));
      expect(shown).toEqual(rows.map(e=>{
        const ratio=baseline/medianTime(e);
        return [label(e),
          ratio.toFixed(Math.abs(ratio-1)<0.005 && Math.abs(ratio-1)>=0.0005?3:2)+'×',
          fps(1e9*report.frames/medianTime(e))];
      }));
      if(mode==='av') expect(shown.map(row=>row[0])).toEqual(expect.arrayContaining(['Lemurs native','Lemurs event-driven']));
      if(mode==='raw') expect(shown.map(row=>row[0])).toEqual(expect.arrayContaining(['FCEUmm','QuickNES','Nestopia']));
      if(mode==='rgb') expect(shown.map(row=>row[0])).toEqual(expect.arrayContaining(['FCEUmm','Nestopia']));
      measured+=shown.length;
      await expect(visible.getByRole('link',{name:'Download chart'})).toHaveAttribute('download','nes-'+scene+'-'+mode+'.svg');
      await expect(visible.getByRole('link',{name:'Trial data'})).toHaveAttribute('download','nes-'+scene+'.json');
      expect(await visible.evaluate(el=>el.scrollWidth-el.clientWidth)).toBe(0);
    }
  }
  expect(measured).toBe(259);
  expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);
});

test('read ten individual trials and open the same mode on a different cartridge',async({page})=>{
  await page.goto(url+'#audio-av');
  await page.getByRole('button',{name:'View BloodNES trials'}).click();
  const dialog=page.getByRole('dialog',{name:'BloodNES · NES speed'});
  await expect(dialog).toBeVisible();
  const raw=JSON.parse(await readFile('../benchmarks/nesemu/example/audio/raw.json','utf8'));
  const entry=raw.engines.find((e:Entry)=>e.name.startsWith('BloodNES ') && e.mode==='av');
  await expect(dialog.locator('tbody tr')).toHaveCount(10);
  await expect(dialog.locator('tbody tr td:nth-child(3)')).toHaveText(
    entry.samples.map((s:{elapsed_ns:number})=>fps(raw.frames*1e9/s.elapsed_ns)));
  expect(await dialog.evaluate(el=>el.scrollWidth<=el.clientWidth)).toBe(true);
  await page.keyboard.press('Escape');
  await expect(dialog).toBeHidden();
  await page.locator('[data-comparison="av"] [data-scene="palette"]').click();
  await expect(page).toHaveURL(/#palette-av$/);
  await page.reload();
  await expect(page.locator('.plot:visible')).toHaveAttribute('data-plot','palette-av');
  await page.goto(url+'#headless');
  await expect(page.locator('.plot:visible')).toHaveAttribute('data-plot','scroll-state');
  const blood=page.locator('.plot:visible tr.untimed').filter({hasText:'BloodNES'});
  await expect(blood).toBeVisible();
  await expect(blood).toContainText('This BloodNES build always draws a frame.');
  await page.locator('[data-comparison="rgb"] [data-scene="cpu"]').click();
  await expect(page.locator('.plot:visible')).toHaveAttribute('data-plot','cpu-rgb');
  await page.goto(url+'#sprites');
  await expect(page.locator('.plot:visible')).toHaveAttribute('data-plot','sprites-raw');
});

test('many games at once show the recorded totals and the share per core',async({page,isMobile})=>{
  await page.goto(url+'#streams');
  for(const mode of ['av','state']){
    const report=JSON.parse(await readFile('../benchmarks/nesemu/streams/'+mode+'/streams.json','utf8'));
    const table=page.locator('[data-streams="'+mode+'"] table');
    const rows=await table.locator('tbody tr').evaluateAll(lines=>lines.map(tr=>[...tr.children].map(cell=>cell.textContent!.trim())));
    const engines=report.engines.filter((e:{mode:string;status:string})=>e.mode===mode&&e.status==='measured');
    expect(rows).toHaveLength(engines.length);
    const fast=engines.find((e:{name:string})=>e.name==='Lemurs event-driven');
    const totals=fast.loads.map((load:{frames:number;trials_ns:number[][]})=>{
      const sums=load.trials_ns.map(trial=>trial.reduce((sum,ns)=>sum+load.frames*1e9/ns,0)).sort((a,b)=>a-b);
      return (sums[(sums.length-1)>>1]+sums[sums.length>>1])/2;
    });
    const share=totals.at(-1)/Math.min(fast.loads.at(-1).streams,report.cores);
    const whole=(n:number)=>Math.round(n).toLocaleString('en-US');
    expect(rows.find(row=>row[0]==='Lemurs event-driven')).toEqual(['Lemurs event-driven',...totals.map(whole),whole(share),
      (share*29780.5/1e6).toLocaleString('en-US',{minimumFractionDigits:1,maximumFractionDigits:1})+'M']);
    await expect(table.locator('thead th:visible')).toHaveCount(isMobile?3:fast.loads.length+3);
    await expect(page.locator('[data-streams="'+mode+'"] a')).toHaveAttribute('download','nes-streams-'+mode+'.svg');
  }
  expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);
});

test('readers can find the speed and correctness reports', async ({page}) => {
  await page.goto('/docs/');
  await page.locator('main a[href="'+url+'"]').click();
  await expect(page.getByRole('heading',{name:'NES emulator benchmarks'})).toBeVisible();
  await page.getByRole('button',{name:'Search Lemurs'}).click();
  await page.getByRole('searchbox').fill('bench-nesemu BloodNES');
  await expect(page.locator('dialog a[href="'+url+'"]')).toBeVisible();
});

test('all 28 plots and the 13-engine table remain available without scripts', async ({browser,baseURL})=>{
  const page=await browser.newPage({baseURL,javaScriptEnabled:false});
  try {
    await page.goto(url);
    await expect(page.locator('.plot:visible')).toHaveCount(1);
    await expect(page.locator('.plot:visible')).toContainText('BloodNES');
    await expect(page.locator('noscript a')).toHaveCount(28);
    await expect(page.locator('.plot:visible tbody tr:visible')).toHaveCount(13);
    await expect(page.locator('[data-comparison]:visible')).toHaveCount(4);
    for(const mode of modes) {
      const table=page.locator('[data-comparison="'+mode+'"] .matrix');
      await expect(table.locator('tbody tr:visible')).toHaveCount(13);
      const columns=await table.locator('tbody tr').evaluateAll(rows=>rows.map(row=>
        Array.from(row.querySelectorAll('td')).reduce((sum,td)=>sum+td.colSpan,0)));
      expect(columns).toEqual(Array(13).fill(7));
    }
    await expect(page.locator('#checks')).toContainText('147 AccuracyCoin');
  } finally {await page.close();}
});
