import {test,expect} from '@playwright/test';
import {readFile} from 'node:fs/promises';

const url='/docs/nes-benchmarks/';
const engines=['lean','native','event-driven','tetanes','bloodnes','quicknes','fceumm','mesen','nestopia','x-nes','monsoon','yane','nes-sim'];

test('the static NES table separates failures from missing verdicts for every engine',async ({browser,baseURL})=>{
  const page=await browser.newPage({baseURL,javaScriptEnabled:false,viewport:{width:320,height:900}});
  try {
    await page.goto(url+'#checks');
    const table=page.getByRole('table',{name:'NES test results by engine and suite'});
    await expect(table.locator('tbody tr')).toHaveCount(engines.length);
    for(const engine of engines){
      for(const suite of ['suite','sprites','coin']){
        const file=suite+'/'+engine+'.json';
        const record=JSON.parse(await readFile('../benchmarks/nesemu/diagnostics/'+file,'utf8'));
        const cell=table.locator('a[data-engine="'+engine+'"][data-suite="'+suite+'"]');
        const failures=suite==='coin'?record.failed:record.cases.filter((r:{status:string})=>r.status==='diagnostic-failed').length;
        const missing=record.total-record.passed-failures;
        await expect(cell.locator('.numbers > *')).toHaveText([record.passed,failures,missing].map(String));
        expect(await cell.getAttribute('href')).toMatch('/diagnostics/'+file);
      }
    }
    expect(await table.evaluate(t=>t.getBoundingClientRect().right<=innerWidth)).toBe(true);
  } finally {await page.close();}
});

test('compare NES results by engine, cartridge and verdict',async({page})=>{
  const requests:string[]=[];
  page.on('request',req=>{if(req.url().endsWith('/diagnostics.json')) requests.push(req.url());});
  await page.goto(url+'#checks');
  expect(requests).toHaveLength(0);
  const details=page.locator('#nes-comparison');
  const rows=details.locator('tbody tr');
  const search=details.getByRole('searchbox');
  const suite=details.getByRole('combobox',{name:'Suite'});
  const show=details.getByRole('combobox',{name:'Show'});
  await page.locator('[data-engine="tetanes"][data-suite="suite"]').press('Enter');
  await expect(details.locator('summary')).toBeFocused();
  await expect(rows).toHaveCount(68);
  await search.fill('MMC3 scanline');
  await expect(rows).toHaveCount(1);
  await expect(rows.locator('td')).toHaveText(['Fail · $02Frame 59','PassFrame 320']);
  await search.fill('test_ppu_read_buffer');
  await expect(rows).toHaveCount(1);
  await expect(rows.first()).toContainText('Frame limit');
  await search.fill('no such cartridge');
  await expect(details.getByRole('status')).toHaveText('0 tests');
  await search.clear();
  await show.selectOption('different');
  await expect(rows).toHaveCount(2);
  await show.selectOption('unknown');
  await expect(rows).toHaveCount(1);

  await show.selectOption('all');
  await suite.selectOption('sprites');
  await expect(rows).toHaveCount(16);
  await details.getByRole('combobox',{name:'First engine'}).selectOption('yane');
  await show.selectOption('fail');
  await expect(rows).toHaveCount(1);
  await expect(rows.first()).toContainText('Fail · $05');
  await show.selectOption('unknown');
  await expect(rows).toHaveCount(2);
  await expect(rows.first()).toContainText('Blocked');

  await page.locator('[data-engine="fceumm"][data-suite="coin"]').click();
  await expect(rows).toHaveCount(147);
  await expect(details.getByText('No verdict',{exact:true})).toHaveCount(147);
  await expect(details.locator('thead')).toContainText('No stable result');
  await details.getByRole('combobox',{name:'First engine'}).selectOption('quicknes');
  await search.fill('$0407');
  await expect(rows).toHaveCount(1);
  await expect(rows.first()).toContainText('Error 1');
  expect(requests).toHaveLength(1);
  expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);
});

test('readers can retry a failed results download',async({page})=>{
  await page.route('**/nes-benchmarks/diagnostics.json',route=>route.abort(),{times:1});
  await page.goto(url+'#checks');
  const details=page.locator('#nes-comparison');
  const summary=details.locator('summary');
  await summary.click();
  await expect(details.getByRole('status')).toContainText('Could not load results');
  await summary.click();
  await summary.click();
  await expect(details.getByRole('status')).toHaveText('68 tests');
});

test('a screen match explains a missing RAM verdict without counting it as a pass',async({page})=>{
  await page.goto(url+'#checks');
  await page.locator('[data-engine="quicknes"][data-suite="suite"]').click();
  const panel=page.locator('#nes-comparison');
  await panel.getByRole('combobox',{name:'Show'}).selectOption('unknown');
  const rows=panel.locator('tbody tr');
  await expect(rows).toHaveCount(63);
  await expect(rows.filter({hasText:'Screen matches a RAM pass'})).toHaveCount(53);
  await expect(rows.filter({hasText:'Screen reads “Failed”'})).toHaveCount(2);
  await panel.getByRole('combobox',{name:'Show'}).selectOption('fail');
  await expect(rows).toHaveCount(1);
  await expect(rows.first()).toContainText('4-scanline timing');
  await expect(rows.first().locator('td')).toHaveText(['Fail · $03Frame 76','PassFrame 320']);
});

test('all three Lemurs engines have 231 complete hardware verdicts', async ({page})=>{
  await page.goto(url+'#checks');
  for(const name of ['lean','native','event-driven']){
    for (const [group,n] of [['suite',68],['sprites',16],['coin',147]] as const) {
      const cell=page.locator('a[data-engine="'+name+'"][data-suite="'+group+'"]');
      await expect(cell.locator('.numbers > *')).toHaveText([String(n),'0','0']);
    }
  }
  await page.locator('a[data-engine="event-driven"][data-suite="suite"]').click();
  const details=page.locator('#nes-comparison');
  const search=details.getByRole('searchbox');
  await search.fill('mmc3');
  await expect(details.locator('tbody tr')).toHaveCount(5);
  await expect(details.locator('tbody td.pass')).toHaveText(
    [27,30,27,320,28].flatMap(frame=>['PassFrame '+frame,'PassFrame '+frame]));
  await search.fill('test_ppu_read_buffer');
  await expect(details.locator('tbody td')).toHaveText(['PassFrame 1,272','PassFrame 1,308']);
});
