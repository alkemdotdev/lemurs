import { test, expect } from '@playwright/test';
import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { join } from 'node:path';

const path='/nes/games/kungfu/articles/kungfu-tas-gamea-3m29s372ms/';
const files='/replays/kungfu/329/';
const game=join(process.cwd(),'../Lemurs/NES/Games/KungFu');

test('the dated Game A report compares one changed frame on the 3:29.372 clock', async ({page})=>{
  await page.goto('/blog/');
  const link=page.locator('main a[href="'+path+'"]');
  await expect(link.locator('time')).toHaveText('January 2, 2027');
  const cover=link.locator('img');
  await expect(cover).toBeVisible();
  const src=await cover.getAttribute('src');
  expect(await cover.evaluate(async el=>{
    const photo=el as HTMLImageElement;
    await photo.decode();
    return [photo.naturalWidth,photo.naturalHeight];
  })).toEqual([1280,720]);
  await link.click();
  await expect(page.locator('meta[property="og:image"]')).toHaveAttribute('content',new URL(src!,'https://lemurs.alkem.dev/').href);
  await expect(page.locator('h1')).toHaveText('Walkthrough of Kung Fu (NES) — Game A TAS in 3:29.372');
  await expect(page.locator('article time')).toHaveAttribute('datetime','2027-01-02');
  await expect(page.locator('meta[property="article:published_time"]')).toHaveAttribute('content','2027-01-02');
  const replay=page.locator('#reverse-jump');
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

test('the floor players keep the original clock and explain the measured moves',async ({page})=>{
  await page.goto(path+'?frame=493');
  await expect(page.locator('#reverse-jump [data-current]')).toHaveText('Frame 493');
  await expect(page.locator('[data-floor]')).toHaveCount(5);
  await expect(page.locator('.katex-display math')).toHaveCount(9);
  await expect(page.locator('.rivals')).toContainText('Joecurr');
  await expect(page.locator('.delta tbody td:nth-child(4)')).toHaveText(['88f','22f','99f','11f','Tied']);
  const moments=[[487,2874,1996],[3033,5887,4298],[6046,8389,7493],[8548,11446,9803],[11605,13810,12906]];
  for(const [i,[first,last,frame]] of moments.entries()){
    const player=page.locator('#scene-'+(i+1));
    const slider=player.locator('input[type=range]');
    await expect(player.locator('[data-seek]')).toHaveCount(9);
    await expect(player.locator('select')).toHaveValue('.25');
    await expect(slider).toHaveAttribute('min',String(first));
    await expect(slider).toHaveAttribute('max',String(last));
    await player.locator('[data-seek="'+frame+'"]').click();
    await expect(slider).toHaveValue(String(frame));
    await player.locator('[data-next]').click();
    await expect(slider).toHaveValue(String(frame+1));
    await player.locator('[data-prev]').click();
    await expect(slider).toHaveValue(String(frame));
    const rows=page.locator('[data-sequence="'+(i+1)+'"]');
    await rows.locator('summary').click();
    const jump=rows.locator('[data-cue]').first();
    const at=await jump.getAttribute('data-cue');
    await jump.click();
    await expect(slider).toHaveValue(at!);
    await page.locator('label[for="matched-floor-'+(i+1)+'"]').click();
    const compare=page.locator('[data-compare-floor="'+(i+1)+'"]');
    await expect(compare).toBeVisible();
    for(const tab of await compare.locator('label').all()) {
      await tab.click();
      await expect(compare.locator('[data-elapsed]:visible img')).toHaveCount(2);
    }
  }
  await page.locator('#scene-1 [data-seek="487"]').click();
  const first=page.locator('#scene-1 input[type=range]');
  await first.focus();
  for (const row of [488,489,490,491,492,493,494]){
    await first.press('ArrowRight');
    await expect(first).toHaveValue(String(row));
  }
  await expect(page.locator('#scene-1 [data-caption]')).toContainText('1,656 px with 0/256 px saved');
  await page.locator('label[for=vanish-9829]').click();
  await expect(page.locator('[data-vanish-frame="9829"]')).toBeVisible();
  await expect(page.locator('#reverse-jump [data-current]')).toHaveText('Frame 493');
  expect(await page.evaluate(()=>[...document.querySelectorAll('.equation')].every(e=>e.scrollWidth<=e.clientWidth+1))).toBe(true);
});
