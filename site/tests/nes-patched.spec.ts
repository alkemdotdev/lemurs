import { test, expect } from '@playwright/test';
import { readFile } from 'node:fs/promises';

const stock = '/docs/nes-benchmarks/';
const patched = stock+'patched/';
const scenes = ['scroll','background','sprites','cpu','dma','palette','audio'];
const modes = ['state','raw','rgb','av'];
type Entry = {
  name:string; kind:string; status:string; reason?:string; mode:string; samples:{elapsed_ns:number}[];
};
type Report = { baseline:string; frames:number; engines:Entry[] };
function median(entry:Entry) {
  const times=entry.samples.map(s=>s.elapsed_ns).sort((a,b)=>a-b);
  return (times[Math.floor((times.length-1)/2)]+times[Math.floor(times.length/2)])/2;
}
const label = (e:Entry)=>e.name.split(' ')[0];

test('each patched NES plot covers only missing stock modes and its own baseline', async ({page,request})=>{
  await page.goto(stock);
  await page.getByRole('link',{name:/Compare patched builds/}).click();
  await expect(page).toHaveURL(patched);
  const chart=page.locator('.plot:visible');
  await expect(chart).toHaveAttribute('data-plot','scroll-state');
  let measured=0, gaps=0;
  for(const scene of scenes) {
    const before:Report=JSON.parse(await readFile('../benchmarks/nesemu/example/'+scene+'/raw.json','utf8'));
    const trialPath=patched+'trials/'+scene+'.json';
    const download=await request.get(trialPath);
    const report:Report=await download.json();
    expect(await download.text()).toBe(await readFile('../benchmarks/nesemu/patched/example/'+scene+'/raw.json','utf8'));
    await page.locator('#scene').selectOption(scene);
    for(const mode of modes) {
      await page.locator('button[data-output="'+mode+'"]').click();
      await expect(chart).toHaveAttribute('data-plot',scene+'-'+mode);
      await expect(chart.locator('h2')).toContainText('Patched NES emulator speed');
      await expect(chart.locator('header p')).toContainText('TetaNES 1.0.0 = 1.00×');
      const missing=before.engines.filter(e=>e.mode===mode && e.status==='unsupported');
      const expected=missing.map(label).concat('TetaNES').sort();
      gaps+=missing.length;
      const entries=report.engines.filter(e=>e.mode===mode && e.status==='measured');
      const base=median(entries.find(e=>e.name===report.baseline)!);
      const rows=chart.locator('.rank tbody tr');
      const names=await rows.evaluateAll(lines=>lines.map(tr=>(tr.querySelector('button') ?? tr.querySelector('th'))!.textContent));
      expect(names.sort()).toEqual(expected);
      const shown=await chart.locator('.rank tbody tr:not(.untimed)').evaluateAll(lines=>lines.map(tr=>[
        tr.querySelector('button')!.textContent,tr.querySelector('.multiplier')!.textContent,tr.querySelectorAll('td')[2].textContent,
      ]));
      expect(shown).toEqual(entries.sort((a,b)=>median(a)-median(b)).map(e=>{
        const ratio=base/median(e);
        return [label(e),ratio.toFixed(Math.abs(1-ratio)<0.005 && Math.abs(1-ratio)>=0.0005?3:2)+'×',
          (report.frames*1e9/median(e)).toLocaleString('en-US',{minimumFractionDigits:1,maximumFractionDigits:1})];
      }));
      measured+=entries.length-1;
      await expect(chart.getByRole('link',{name:'Trial data'})).toHaveAttribute('href',trialPath);
      const svg=chart.getByRole('link',{name:'Download chart'});
      await expect(svg).toHaveAttribute('download','nes-patched-'+scene+'-'+mode+'.svg');
      const source=await (await request.get((await svg.getAttribute('href'))!)).text();
      expect(source).toContain('Patched NES emulator speed');
      expect(source).toContain('TetaNES 1.0.0 = 1.00×');
      expect(await chart.evaluate(el=>el.scrollWidth-el.clientWidth)).toBe(0);
    }
  }
  expect(gaps).toBe(105);
  await expect(page.locator('main .intro')).toContainText(measured===gaps ? 'all '+gaps : measured+' of the '+gaps);
  await page.getByRole('link',{name:/Stock NES benchmarks/}).click();
  await expect(page.locator('.plot:visible tbody tr')).toHaveCount(13);
  await expect(page.locator('.plot:visible tr.untimed')).toContainText('does not emulate the audio unit');
});

test('patched trials and tables keep their output mode across links and small screens', async ({page})=>{
  await page.setViewportSize({width:320,height:760});
  await page.goto(patched+'#audio-av');
  const chart=page.locator('.plot:visible');
  await expect(chart).toHaveAttribute('data-plot','audio-av');
  await expect(chart).toContainText('four-channel audio backport');
  await chart.getByRole('button',{name:'View TetaNES trials'}).click();
  const dialog=page.getByRole('dialog');
  await expect(dialog).toContainText('Patched NES comparison');
  await expect(dialog.locator('tbody tr')).toHaveCount(10);
  await expect(dialog.locator('.center')).toContainText('per trial');
  expect(await dialog.evaluate(el=>el.scrollWidth-el.clientWidth)).toBe(0);
  await page.keyboard.press('Escape');
  await page.locator('[data-comparison=state] a[data-scene=dma]').click();
  await page.reload();
  await expect(chart).toHaveAttribute('data-plot','dma-state');
  await expect(chart.locator('tbody tr')).toHaveCount(9);
  expect(await page.evaluate(()=>document.documentElement.scrollWidth-innerWidth)).toBeLessThanOrEqual(0);
});

test('all patched comparisons and trial files work without scripts', async ({browser,baseURL})=>{
  const page=await browser.newPage({baseURL,javaScriptEnabled:false});
  try {
    await page.goto(patched);
    await expect(page.locator('noscript a:not([download])')).toHaveCount(28);
    await expect(page.locator('noscript a[download]')).toHaveCount(7);
    await expect(page.locator('.matrix tbody tr')).toHaveCount(19);
    await expect(page.locator('.matrix thead a')).toHaveCount(28);
  } finally {
    await page.close();
  }
});
