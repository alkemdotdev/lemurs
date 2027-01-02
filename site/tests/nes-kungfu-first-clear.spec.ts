import { test, expect } from '@playwright/test';

const path='/blog/kung-fu-sub-330/';
test('replay the 3:29.921 input through the hit, final clock and rescue',async ({page})=>{
  await page.goto('/blog/');
  await page.locator('main a[href="'+path+'"]').click();
  const r=page.locator('[data-first330]');
  await expect(r.locator('[data-current]')).toHaveText('Frame 7,551');
  for(const [row,caption] of [[487,'0:00.000'],[7533,'Left + Up'],[13103,'3:29.921'],[13843,'3:29.921']] as const){
    await r.locator('[data-seek="'+row+'"]').click();
    await expect(r.locator('[data-current]')).toHaveText('Frame '+row.toLocaleString('en-US'));
    await expect(r.locator(row===7533?'[data-held]':'[data-time]')).toHaveText(caption);
    const ready=await r.locator('img').evaluate(async (el: HTMLImageElement)=>{await el.decode();return el.naturalWidth;});
    expect(ready).toBe(2048);
  }
  await r.locator('[data-start]').click();
  await expect(r.locator('[data-play]')).toHaveText('Pause');
  await r.locator('[data-play]').click();
  expect(Number(await r.locator('input').inputValue())).toBeLessThan(487);
  await r.locator('[data-seek="7551"]').click();
  await r.locator('[data-prev]').click();
  await expect(r.locator('[data-current]')).toHaveText('Frame 7,550');
  await r.locator('[data-next]').click();
  await expect(r.locator('[data-current]')).toHaveText('Frame 7,551');
  await page.locator('button[data-y="143"]').click();
  await expect(page.locator('[data-total]')).toHaveText('10 rises to 63 px. 24 frames slower than walking.');
  await page.locator('button[data-y="116"]').click();
  await expect(page.locator('[data-total]')).toHaveText('7 rises to 60 px. 48 frames faster than walking.');
  await expect(page.locator('#single-inputs')).toHaveCount(1);
  await page.goto(path+'?frame=7533#first330');
  await expect(r.locator('[data-current]')).toHaveText('Frame 7,533');
  await expect(r.locator('svg [data-key].held')).toHaveCount(2);
});
test('read the first finish and all controller holds on a phone without scripts',async ({browser})=>{
  const page=await browser.newPage({javaScriptEnabled:false,viewport:{width:320,height:820}});
  try {
    await page.goto(path);
    await expect(page.locator('[data-first330] img')).toBeVisible();
    await expect(page.locator('[data-first330] [data-current]')).toHaveText('Frame 7,551');
    await page.locator('#single-inputs details summary').first().click();
    await expect(page.locator('#single-inputs tbody tr')).toHaveCount(275);
    expect(await page.evaluate(()=>document.documentElement.scrollWidth-innerWidth)).toBeLessThanOrEqual(1);
  } finally {await page.close();}
});
