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

test('the 3:29.372 replay matches capture pixels, P1 and the rescue clock',async({page})=>{
  await page.goto('/nes/games/kungfu/articles/air-stairs/');
  const player=page.locator('#reverse-jump');
  const frame=player.locator('[data-current]');
  await expect(frame).toHaveText('Frame 7,515');
  // SHA-256 of the native 256 × 240 RGBA frame before WebP packing.
  for(const [row,digest] of [
    [7493,'637c8b6cb89a479c1234aab15aeecb471af0b91d3229b200695a58de09ddb837'],[7515,'de670a99e96c4f0229827176c3845e95fa6e0746641d551d538b878d7fa894f0'],[13070,'37561e4d076addc04bb3ecaa5f774268e7e75d656ebb967ecbaf9f140212d26f'],[13810,'a0f7644ab38712edbff6319f65bc94cc3192a5b357c90ac2f3e9dc8ed78bd62c']
  ] as const){
    await player.locator('[data-seek="'+row+'"]').click();
    await expect(frame).toHaveText('Frame '+row.toLocaleString('en-US'));
    const hash=await player.locator('img').evaluate(async (img:HTMLImageElement)=>{
      await img.decode();
      const crop=img.parentElement!.getBoundingClientRect(), sheet=img.getBoundingClientRect();
      const canvas=document.createElement('canvas');
      canvas.width=256;canvas.height=240;
      const ctx=canvas.getContext('2d')!;
      const scale=256/crop.width;
      ctx.drawImage(img,Math.round((crop.left-sheet.left)*scale),Math.round((crop.top-sheet.top)*scale),256,240,0,0,256,240);
      const bytes=await crypto.subtle.digest('SHA-256',ctx.getImageData(0,0,256,240).data);
      return Array.from(new Uint8Array(bytes),b=>b.toString(16).padStart(2,'0')).join('');
    });
    expect(hash).toBe(digest);
    if(row===7493){
      await expect(player.locator('[data-held]')).toHaveText('Up + Right');
      await expect(player.locator('[data-key].held')).toHaveCount(2);
    }
    if(row>=13070)await expect(player.locator('[data-time]')).toHaveText('3:29.372');
  }
  await player.getByRole('slider').press('End');
  await expect(frame).toHaveText('Frame 14,234');
  await expect(player.locator('[data-next]')).toBeDisabled();
  await player.locator('[data-seek="487"]').click();
  await expect(player.locator('[data-time]')).toHaveText('0:00.000');
  expect(await page.evaluate(()=>document.documentElement.scrollWidth-innerWidth)).toBeLessThanOrEqual(1);
});
