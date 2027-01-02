import { test, expect } from '@playwright/test';
import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { join } from 'node:path';

const path='/blog/kung-fu-329/';
const files='/replays/kungfu/329/';
const game=join(process.cwd(),'../Lemurs/NES/Games/KungFu');

test('the dated Game A report compares one changed frame on the 3:29.372 clock', async ({page})=>{
  await page.goto('/blog/');
  const link=page.locator('main a[href="'+path+'"]');
  await expect(link.locator('time')).toHaveText('January 2, 2027');
  await link.click();
  await expect(page.locator('h1')).toHaveText('Kung Fu — All five bosses in 3:29.372');
  await expect(page.locator('article time')).toHaveAttribute('datetime','2027-01-02');
  await expect(page.locator('meta[property="article:published_time"]')).toHaveAttribute('content','2027-01-02');
  const replay=page.locator('[data-first330="reverse"]');
  await replay.locator('[data-seek="7493"]').click();
  await expect(replay.locator('[data-held]')).toHaveText('Up + Right');
  await expect(replay.locator('[data-time]')).toHaveText('1:56.575');
  await replay.locator('[data-seek="13070"]').click();
  await expect(replay.locator('[data-time]')).toHaveText('3:29.372');
  await expect(page.locator('[data-turn-frame="7511"]')).toBeVisible();
  for(const frame of [7493,7511,7515,7728]) {
    await page.locator('label[for="jump-turn-'+frame+'"]').click();
    const pair=page.locator('[data-turn-frame="'+frame+'"]');
    await expect(pair).toBeVisible();
    await expect(pair.locator('img:visible')).toHaveCount(2);
    expect(await pair.locator('img').evaluateAll(async imgs=>Promise.all(imgs.map(async el=>{
      const image=el as HTMLImageElement;
      await image.decode();
      return [image.naturalWidth,image.naturalHeight];
    })))).toEqual([[512,960],[512,960]]);
  }
  await expect(page.locator('[data-turn-frame="7728"]')).toContainText('2 lives');
  expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);
});

test('a reader without scripts can download and rebuild the exact P1 recording',async ({browser,baseURL,request})=>{
  const page=await browser.newPage({baseURL,javaScriptEnabled:false});
  await page.goto(path);
  const direct=page.locator('.files a[download]');
  await expect(direct).toHaveCount(3);
  const [pads,csv,checker]=await Promise.all(['kung-fu-329.pads','kung-fu-329.csv','quicknes.py'].map(async name=>{
    await expect(page.locator('a[download="'+name+'"]')).toHaveAttribute('href',files+name);
    const res=await request.get(files+name);
    expect(res.status()).toBe(200);
    return res.body();
  }));
  expect(csv.equals(await readFile(join(game,'Book/Inputs/reverse.csv')))).toBe(true);
  expect(checker.equals(await readFile(join(game,'Independent/quicknes.py')))).toBe(true);
  const input:number[]=[];
  for (const line of csv.toString().trim().split('\n').slice(1)) {
    const [first,last,n,buttons]=line.split(',');
    expect(+first).toBe(input.length+1);
    const keys=['A','B','Select','Start','Up','Down','Left','Right'];
    const mask=buttons==='None'?0:buttons.split(' + ').reduce((p,k)=>p|(1<<keys.indexOf(k)),0);
    input.push(...Array(Number(n)).fill(mask));
    expect(input.length).toBe(+last);
  }
  expect(pads.length).toBe(14234);
  expect(pads.equals(Buffer.from(input))).toBe(true);
  expect(createHash('sha256').update(pads).digest('hex')).toBe('e46655e7808ef08e9f990561997392db9ac8449c4d83b87b076144a32a2a0f49');
  await page.locator('label[for="jump-turn-7728"]').click();
  await expect(page.locator('[data-turn-frame="7728"]')).toBeVisible();
  await page.close();
});
