import { expect, test } from '@playwright/test';
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';
import type { RustApi } from '../scripts/rust-api.ts';
import { revision } from '../scripts/debugger-build.ts';

const root = '/docs/rust/api/';
const catalog: RustApi = JSON.parse(readFileSync('src/generated/rust-api.json','utf8'));
const workspace = root + 'lemurs_workspace/struct/Workspace/';
const model = root + 'lemurs_search/trait/Model/';

test('Rust pages follow the Cargo inventory and omit the build tree', async ({request}) => {
  const sha=revision();
  const res=await request.get(root+'index.json');
  expect(res.ok()).toBeTruthy();
  const json = await res.json();
  expect(json.version).toBe(1);
  expect(json.revision).toBe(sha);
  expect(json.items.filter((i:{kind:string})=>i.kind==='crate').length).toBe(catalog.libraries.length);
  expect(json.items).toContainEqual({path:'lemurs_workspace::Workspace::grade_candidate',kind:'method',
    href:workspace+'#method.grade_candidate'});
  expect(catalog.libraries.map(l=>l.name)).toEqual(expect.arrayContaining([
    'lemurs-search','lemurs-media','lemurs-workspace','lemurs-replay','lemurs-nes-movie',
    'lemurs-nes-accelerator','lemurs-nes-debugger','bench-nesemu',
  ]));
  for(const page of catalog.pages){
    expect(page.body, page.path).not.toMatch(/<(?:script|iframe|link|object|style)\b|\son\w+=|\.local\/|target\/doc\//i);
    expect(page.source).toContain('https://github.com/alkemdotdev/lemurs/blob/'+sha+'/');
    expect(page.source).toMatch(/\.rs#L\d+/);
  }
  if (!process.env.LEMURS_TEST_ORIGIN) {
    const dir='dist'+root;
    const files = readdirSync(dir,{recursive:true, encoding:'utf8'}).filter(f=>statSync(join(dir,f)).isFile());
    expect(files.length).toBe(catalog.pages.length+2);
    expect(files.filter(f=>!f.endsWith('index.html') && f !== 'index.json')).toEqual([]);
  }
});

test('types of another crate link to their public page', () => {
  const routes = new Set(catalog.pages.map(p => root + p.route + '/'));
  const links = catalog.pages.flatMap(p => [...p.body.matchAll(/href="(\/docs\/rust\/api\/[^"#]+)/g)].map(m => p.path + ' -> ' + m[1]));
  expect(links.filter(l => !routes.has(l.split(' -> ')[1]))).toEqual([]);
  // The accelerator defines Region in a private module and exports it again.
  expect(links).toContain('lemurs_libretro::console::Console -> ' + root + 'lemurs_nes_accelerator/enum/Region/');
});

test('Rust API search matches full names, filters by kind and links to exact methods', async ({page}) => {
  await page.goto(root);
  const search=page.getByRole('searchbox',{name:'Search the Rust API'});
  await search.fill('lemurs_workspace::Workspace::grade');
  const rows=page.locator('main .results a');
  await expect(rows.first()).toHaveText('lemurs_workspace::Workspace::grade');
  await page.getByLabel('Filter by Rust item kind').selectOption('struct');
  await expect(page.locator('main [role=status]')).toContainText('No matches');
  await page.getByLabel('Filter by Rust item kind').selectOption('method');
  await search.fill('lemurs-workspace::workspace::grade_candidate');
  await search.press('Enter');
  await expect(page).toHaveURL(new RegExp(workspace+'#method.grade_candidate$'));
  await expect(page.locator('.rustdoc :target .code-header')).toContainText('pub fn grade_candidate');
  await expect(page.locator('.rustdoc :target .src')).toHaveAttribute('href',/\/crates\/lemurs-workspace\/src\/lib\.rs#L\d+/);
  await page.goBack();
  await expect(search).toHaveValue('lemurs-workspace::workspace::grade_candidate');
  await expect(page.getByLabel('Filter by Rust item kind')).toHaveValue('method');
});

test('read a real example and follow cross-file types without JavaScript on a narrow phone',async ({browser})=>{
  const page=await browser.newPage({javaScriptEnabled:false, viewport:{width:320,height:810}});
  await page.goto(root);
  await expect(page.locator('.snippet code')).toContainText('assert_eq!(movie.frames[0].pads, [0x81, 0x0c])');
  await page.getByRole('link',{name:'Decode an FM2 movie'}).click();
  await expect(page.locator('.item-decl')).toContainText('pub fn decode');
  await page.locator('.item-decl').getByRole('link',{name:'Movie',exact:true}).click();
  await expect(page.locator('h1')).toHaveText('Movie');
  for (const path of [root,model,workspace,root+'lemurs_search/',root+'lemurs_replay/', root+'lemurs_nes_movie/']) {
    await page.goto(path);
    await expect(page.getByRole('heading',{level:1})).toBeVisible();
    expect(await page.evaluate(()=>document.documentElement.scrollWidth-innerWidth),path).toBeLessThanOrEqual(1);
  }
  await page.close();
});

test('copy a public Rust path and navigate to an associated item',async({page,context})=>{
  await context.grantPermissions(['clipboard-write','clipboard-read']);
  await page.goto(model);
  await page.getByRole('button',{name:'Copy path'}).click();
  await expect(page.getByRole('button',{name:'Copied'})).toBeVisible();
  expect(await page.evaluate(()=>navigator.clipboard.readText())).toBe('lemurs_search::Model');
  const outline=page.locator('.outline');
  if (!await outline.evaluate(el=>el.hasAttribute('open'))) await outline.locator(':scope > summary').click();
  const field=page.getByRole('searchbox',{name:'Find an item in this crate'});
  await field.fill('identity');
  await field.press('Enter');
  await expect(page.locator('.rustdoc :target')).toContainText('fn identity');
});
