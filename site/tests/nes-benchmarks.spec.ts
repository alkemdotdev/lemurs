import { test, expect } from '@playwright/test';
import { readFile } from 'node:fs/promises';

const url = '/docs/nes-benchmarks/';

test('every workload reports its own measurements and remembers the selected case', async ({page}) => {
  await page.goto(url);
  for (const id of ['scroll','background','sprites','headless']) {
    const raw = JSON.parse(await readFile('../benchmarks/nesemu/example/'+id+'/raw.json','utf8'));
    const button=page.locator('button[aria-controls="'+id+'"]');
    await button.click();
    await expect(button).toHaveAttribute('aria-pressed','true');
    await expect(page.locator('.result:visible')).toHaveCount(1);
    const section=page.locator('#'+id);
    await expect(section).toBeVisible();
    await expect(section.locator('header')).toContainText('TetaNES 1.0.0 = 1.00×');
    await expect(section.locator('tbody tr')).toHaveCount(id==='headless'?4:9);
    const median = (name:string) => {
      const entry=raw.engines.find((e:{name:string})=>e.name===name);
      const values = entry.samples.map((s:{elapsed_ns:number})=>s.elapsed_ns).sort((a:number,b:number)=>a-b);
      return (values[Math.floor(values.length/2)]+values[Math.floor((values.length-1)/2)])/2;
    };
    for (const engine of raw.engines) {
      const key=engine.name.startsWith('Lemurs ')?engine.name:engine.name.split(' ')[0];
      const output = engine.samples[0].audio_frames > 0 ? 'RGB + audio samples'
        : id === 'headless' ? 'State only' : 'Raw pixels, no audio';
      const table=section.getByRole('table').filter({has:page.getByRole('columnheader',{name:output,exact:true})});
      const row=table.getByRole('row').filter({has:page.getByRole('rowheader',{name:key,exact:true})});
      const throughput=raw.frames*1e9/median(engine.name);
      await expect(row).toContainText((median(raw.baseline)/median(engine.name)).toFixed(2)+'×');
      await expect(row).toContainText(throughput.toLocaleString('en-US',{minimumFractionDigits:1,maximumFractionDigits:1}));
    }
    await expect(section.getByText('BloodNES',{exact:true})).toHaveCount(id==='headless'?0:1);
    expect(await section.evaluate(el=>el.scrollWidth-el.clientWidth)).toBe(0);
    expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);
  }
  await page.reload();
  await expect(page.locator('#headless')).toBeVisible();
  await expect(page.locator('#checks')).toContainText('1,800 frames');
});

test('readers can find the speed and correctness reports', async ({page}) => {
  await page.goto('/docs/');
  await page.locator('main a[href="'+url+'"]').click();
  await expect(page.getByRole('heading',{name:'NES emulator benchmarks'})).toBeVisible();
  await page.getByRole('button',{name:'Search Lemurs'}).click();
  await page.getByRole('searchbox').fill('bench-nesemu BloodNES');
  await expect(page.locator('dialog a[href="'+url+'"]')).toBeVisible();
});

test('the full benchmark remains readable without scripts', async ({browser,baseURL})=>{
  const page=await browser.newPage({baseURL,javaScriptEnabled:false});
  try {
    await page.goto(url+'#sprites');
    await expect(page.locator('.result:visible')).toHaveCount(4);
    await expect(page.locator('#sprites')).toContainText('BloodNES');
    await expect(page.locator('#checks')).toContainText('147 AccuracyCoin');
  } finally {await page.close();}
});

test('each diagnostic keeps the frame, failure or missing verdict for each engine', async ({page})=>{
  await page.goto(url+'#checks');
  const details=page.locator('.diagnostics');
  await details.locator('summary').click();
  const rows=details.locator('tbody tr:visible');
  await expect(rows).toHaveCount(68);
  await expect(details.getByText('Pass',{exact:true})).toHaveCount(202);
  const field=details.getByRole('searchbox');
  await field.fill('MMC3 scanline');
  await expect(rows).toHaveCount(1);
  await expect(rows.first().locator('td')).toHaveText(['PassFrame 320','FailFrame 59','PassFrame 321']);
  await field.fill('test_ppu_read_buffer');
  await expect(rows).toHaveCount(1);
  await expect(rows.first()).toContainText('No verdict');
  await field.fill('no-such-diagnostic');
  await expect(rows).toHaveCount(0);
  await expect(details.getByRole('status')).toHaveText('0 tests');
  await field.fill('');
  await expect(rows).toHaveCount(68);
  expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);
});
