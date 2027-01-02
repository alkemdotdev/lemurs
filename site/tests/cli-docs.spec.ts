import { expect, test } from '@playwright/test';
import root from '../src/lib/cli/lemurs.json' with {type:'json'};
import benchmark from '../src/lib/cli/bench-nesemu.json' with {type:'json'};
import difftest from '../src/lib/cli/difftest.json' with {type:'json'};

const home = '/docs/cli/';

test('the downloads match all public parser commands and have usable examples', async ({request}) => {
  const endpoint = await request.get(home+'commands.json');
  expect(endpoint.ok()).toBeTruthy();
  const data = await endpoint.json();
  expect(data.version).toBe(1);
  const parsers = [...root,...benchmark,...difftest];
  expect(data.commands).toHaveLength(parsers.length);
  for (const route of parsers) {
    const page = data.commands.find((c:{name:string})=>c.name===route.name);
    expect(page).toMatchObject(route);
    expect(page.href).toBe(home+route.name.slice(7).replaceAll(' ','/')+(route.name==='lemurs'?'':'/'));
    expect(page.examples.length,route.name).toBeGreaterThan(0);
    expect(page.examples[0].shell).toContain('cargo '+route.name);
  }
  expect(JSON.stringify(data)).not.toMatch(/\.local\/|\/Users\/|\/home\/|--oracle|bench-nesemu sample/);
});

test('find a nested command by flag, copy its example and follow the API link',async({page,context})=>{
  await context.grantPermissions(['clipboard-read','clipboard-write']);
  await page.goto('/docs/');
  await page.locator('main a[href="/docs/cli/"]').click();
  const nav=page.getByRole('navigation',{name:'CLI reference'});
  const details=nav.locator('details');
  if (!await details.evaluate(el=>el.hasAttribute('open'))) await nav.locator('summary').click();
  const input=nav.getByRole('searchbox');
  await input.fill('unknown-flag');
  await expect(nav.getByRole('status')).toBeVisible();
  await input.fill('movie --authors');
  await expect(nav.getByRole('link')).toHaveCount(1);
  await input.press('Enter');
  await expect(page).toHaveURL(/\/docs\/cli\/movie\/inspect\/$/);
  await expect(page.locator('#option-authors')).toContainText('author credits');
  const sample=page.locator('.terminal').first();
  await sample.getByRole('button',{name:'Copy'}).click();
  expect(await page.evaluate(()=>navigator.clipboard.readText())).toBe(
    'cargo lemurs movie inspect Lemurs/NES/crates/movie/examples/two-pads.fm2 --frame 1');
  await page.locator('main footer a[href*="/docs/rust/api/"]').click();
  await expect(page).toHaveURL(/\/docs\/rust\/api\/lemurs_nes_movie\/struct\/Movie\/$/);
});

test('a reproducible grade follows game, category and engine choices across reloads', async({page,context})=>{
  await context.grantPermissions(['clipboard-read','clipboard-write']);
  await page.goto(home+'grade/');
  const panel=page.getByRole('region',{name:'Build a command'});
  const line=panel.locator('code');
  await panel.getByRole('combobox',{name:'Game'}).selectOption('nes/smb1');
  await panel.getByRole('combobox',{name:'Category'}).selectOption('warpless');
  await panel.getByRole('combobox',{name:'Replay engine'}).selectOption('lemurs-nes-rust');
  await panel.getByRole('combobox',{name:'Run from'}).selectOption({label:'Installed CLI'});
  await panel.getByRole('checkbox',{name:/Compare with/}).check();
  await panel.getByRole('checkbox',{name:'Headless'}).check();
  const expected='lemurs grade nes/smb1 --rom "$ROM" --input "$MOVIE" --category warpless --engine lemurs-nes-rust --compare-with lemurs-nes-lean --headless';
  await expect(line).toHaveText(expected);
  await page.reload();
  await expect(line).toHaveText(expected);
  await panel.getByRole('button',{name:'Copy'}).click();
  expect(await page.evaluate(()=>navigator.clipboard.readText())).toBe(expected);
  await panel.getByRole('combobox',{name:'Replay engine'}).selectOption('lemurs-nes-lean');
  await expect(line).not.toContainText('--compare-with');
  await expect(panel.getByRole('checkbox',{name:/Compare with/})).toHaveCount(0);
  await panel.getByRole('button',{name:'Reset'}).click();
  await expect(page).toHaveURL(/\/docs\/cli\/grade\/$/);
  await expect(line).toHaveText('cargo lemurs grade nes/smb1 --rom "$ROM" --input "$MOVIE" --category any --engine lemurs-nes-lean');
  await page.goto(home+'grade/?game=invalid&engine=missing&category=invalid&compare=1');
  await expect(line).toHaveText('cargo lemurs grade nes/smb1 --rom "$ROM" --input "$MOVIE" --category any --engine lemurs-nes-lean');
});

test('the CLI remains readable without JavaScript at 320px',async({browser})=>{
  const page=await browser.newPage({javaScriptEnabled:false, viewport:{width:320,height:760}});
  try {
    for(const slug of ['', 'replay/', 'difftest/vectors/', 'bench-nesemu/', 'grade/', 'search/']){
      await page.goto(home+slug);
      await expect(page.locator('main h1')).toBeVisible();
      await expect(page.locator('main .body')).toContainText('cargo lemurs');
      expect(await page.evaluate(()=>document.documentElement.scrollWidth-innerWidth),slug).toBeLessThanOrEqual(1);
    }
    await page.locator('main #option-delete-row a[href="#option-buttons"]').click();
    await expect(page.locator('#option-buttons')).toBeInViewport();
  } finally {await page.close()}
});

test('a Kung Fu grade leads to the original receipt, verification and review template', async ({page})=>{
  await page.goto(home+'grade/?game=nes%2Fkungfu&category=game-a&engine=lemurs-nes-rust&compare=1');
  await expect(page.locator('[data-command]')).toHaveText(
    'cargo lemurs grade nes/kungfu --rom "$ROM" --input "$MOVIE" --category game-a --engine lemurs-nes-rust --compare-with lemurs-nes-lean');
  const workflow = page.locator('aside.workflow');
  await expect(workflow).toContainText('> receipt.json');
  await workflow.getByRole('link',{name:'Verify the receipt'}).click();
  await workflow.getByRole('link',{name:'lemurs submit'}).click();
  await expect(workflow.getByRole('link',{name:'review.toml file'})).toHaveAttribute(
    'href',/github\.com\/alkemdotdev\/lemurs\/blob\/[a-f0-9]{40}\/docs\/submitting-runs\.md#review-a-new-recording$/);
  await expect(page.locator('main')).toContainText('--metadata review.toml');
  await page.goto(home+'history/');
  await expect(page.locator('main a[href="/docs/benchmarks/"]')).toBeVisible();
});
