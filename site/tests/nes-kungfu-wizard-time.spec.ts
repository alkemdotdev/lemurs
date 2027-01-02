import { test, expect } from '@playwright/test';
import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';

const url = '/blog/kung-fu-wizard-time/';
test('follow the full Wizard skip and replay the one-button miss', async ({page}) => {
  await page.goto('/blog/');
  await page.locator('main a[href="'+url+'"]').click();
  const movie = page.locator('[data-quick-pass]');
  await expect(movie.locator('[data-current]')).toHaveText('Frame 11,789');
  for (const [frame, pad] of [[11729,'Right'], [11791,'Right + Up'], [11890,'Right']] as const) {
    await movie.locator('[data-seek="'+frame+'"]').click();
    await expect(movie.locator('[data-current]')).toHaveText('Frame '+frame.toLocaleString('en-US'));
    await expect(movie.locator('[data-held]')).toHaveText(pad);
    await expect(movie.locator('svg [data-key].held')).toHaveCount(frame===11791?2:1);
  }
  await movie.locator('[data-seek="14863"]').click();
  await expect(movie.locator('[data-time]')).toHaveText('3:59.206');
  await movie.locator('[data-seek="15603"]').click();
  await expect(movie.locator('[data-time]')).toHaveText('3:59.206');
  const pair = page.locator('[data-no-jump]');
  await pair.locator('label').filter({hasText:'Life lost'}).click();
  await expect(pair.locator('.comparison:visible img')).toHaveCount(2);
  await expect(page.getByText('Read the lower bound and the matching example in Lean')).toBeVisible();
  await movie.locator('[data-start]').click();
  await expect(movie.locator('[data-play]')).toHaveText('Pause');
  await movie.locator('[data-play]').click();
  expect(Number(await movie.locator('input').inputValue())).toBeLessThan(487);
});

test('both verified Wizard inputs are available from the article',async ({page})=>{
  await page.goto(url);
  for(const [name,digest] of [
    ['fast-wizard','57a818c5cc6c26d2c88f80cc86469865da21692c48b6e6b4e5b536f57d949026'],
    ['early-wizard','a46261b7774dda3fa91cb9772a5ab7609824c3368af3c4b2e6aa80123d7f9b88'],
  ]){
    if(name==='early-wizard')await page.getByText('Try the tied route without the jump').click();
    const root=page.locator('#'+name+'-inputs');
    const download=page.waitForEvent('download');
    await root.locator('[data-save]').click();
    const bytes=await readFile(await (await download).path());
    expect(bytes.length).toBe(16027);
    expect(createHash('sha256').update(bytes).digest('hex')).toBe(digest);
    expect(bytes[11791-1]).toBe(name==='fast-wizard'?144:128);
  }
});

test('read both routes on a narrow screen without scripts',async ({browser})=>{
  const page=await browser.newPage({viewport:{width:320,height:820},javaScriptEnabled:false});
  try{
    await page.goto(url);
    await expect(page.locator('[data-quick-pass] img')).toBeVisible();
    await expect(page.locator('[data-no-jump] .comparison:visible img')).toHaveCount(2);
    await expect(page.locator('main a[download]')).toHaveCount(2);
    expect(await page.evaluate(()=>document.documentElement.scrollWidth-innerWidth)).toBeLessThanOrEqual(1);
  }finally{await page.close();}
});
