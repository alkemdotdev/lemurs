import {test,expect} from '@playwright/test';
import {readFile} from 'node:fs/promises';

const url = '/docs/nes-benchmarks/';
const scenes = ['scroll','background','sprites','cpu','dma','palette','audio'];
const modes = ['raw','state','rgb','av'];
type Entry = {name:string; status:string; mode:string; samples:{elapsed_ns:number}[]};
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
      const shown=await visible.locator('tbody tr').evaluateAll(lines=>lines.map(tr=>[
        tr.querySelector('button')!.textContent,tr.querySelector('.multiplier')!.textContent,
        tr.querySelectorAll('td')[2].textContent,
      ]));
      expect(shown).toEqual(rows.map(e=>{
        const ratio=baseline/medianTime(e);
        return [e.name.startsWith('Lemurs ')?e.name:e.name.split(' ')[0],
          ratio.toFixed(Math.abs(ratio-1)<0.005 && Math.abs(ratio-1)>=0.0005?3:2)+'×',
          fps(1e9*report.frames/medianTime(e))];
      }));
      measured+=shown.length;
      await expect(visible.locator('.missing dt')).toHaveCount(13-shown.length);
      await expect(visible.getByRole('link',{name:'Download chart'})).toHaveAttribute('download','nes-'+scene+'-'+mode+'.svg');
      await expect(visible.getByRole('link',{name:'Trial data'})).toHaveAttribute('download','nes-'+scene+'.json');
      expect(await visible.evaluate(el=>el.scrollWidth-el.clientWidth)).toBe(0);
    }
  }
  expect(measured).toBe(210);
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
  await page.locator('.plot:visible .missing summary').click();
  await expect(page.locator('.plot:visible .missing')).toContainText('This BloodNES build always draws a frame.');
  await page.goto(url+'#sprites');
  await expect(page.locator('.plot:visible')).toHaveAttribute('data-plot','sprites-raw');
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
    await expect(page.locator('#checks')).toContainText('147 AccuracyCoin');
  } finally {await page.close();}
});
