import {test,expect} from '@playwright/test';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';

const wizard='/blog/kung-fu-pass/';
const jumps='/nes/games/kungfu/articles/air-stairs/';
const runs = [
  [wizard,'wizard',17200,'6318c3e21609f145b9b1e5b689cc4d2a552d573f11a6817f076ed4cac1b54d05',11798,'Left','Down'],
  [jumps,'double',14256,'97dce51ecbafd4dc807ff930daf20d704e9387c184af5834993299a56f59918f',1978,'Left + Up','Left'],
  [jumps,'single',14256,'13f867dc0d36d704b922aebb0ade8380d63c25ccdbafeec3e117b690367d3310',7533,'Left + Up','Left'],
  [jumps,'reverse',14234,'e46655e7808ef08e9f990561997392db9ac8449c4d83b87b076144a32a2a0f49',7493,'Up + Right','Left'],
] as const;

for(const [url,name,length,digest,change,held,prior] of runs) {
  test('rebuild the full '+name+' recording from its button list',async({page})=>{
    await page.goto(url);
    const root=page.locator('[data-inputs="'+name+'"]');
    await root.evaluate(node=>{
      const section=node.closest('details');
      if(section)section.open=true;
    });
    await expect(root).toBeVisible();
    await expect(root.locator('a[download]')).toHaveAttribute('download','kung-fu-'+name+'.csv');
    const csv=await root.locator('a[download]').getAttribute('href');
    const intervals=decodeURIComponent(csv!.split(',').slice(1).join(',')).trim().split('\n');
    expect(intervals.shift()).toBe('first,last,frames,buttons');
    const expanded:number[]=[];
    for(const line of intervals){
      const [first,last,frames,labels]=line.split(',');
      expect(Number(first)).toBe(expanded.length+1);
      const keys=['A','B','Select','Start','Up','Down','Left','Right'];
      const mask=labels==='None'?0:labels.split(' + ').reduce((a,k)=>a|(1<<keys.indexOf(k)),0);
      expanded.push(...Array(Number(frames)).fill(mask));
      expect(Number(last)).toBe(expanded.length);
    }
    const file=page.waitForEvent('download');
    await root.locator('[data-save]').click();
    const download=await file;
    expect(download.suggestedFilename()).toBe('kung-fu-'+name+'.pads');
    const bytes=await readFile(await download.path());
    expect(bytes.length).toBe(length);
    expect(bytes.equals(Buffer.from(expanded))).toBe(true);
    expect(createHash('sha256').update(bytes).digest('hex')).toBe(digest);
    const range=root.locator('input[type=range]');
    await range.focus();
    await page.keyboard.press('Home');
    await expect(root.locator('[data-held]')).toHaveText('No buttons');
    await root.locator('[data-next]').click();
    await expect(range).toHaveValue('9');
    await expect(root.locator('[data-held]')).toHaveText('Start');
    await root.locator('[data-jump="'+change+'"]').click();
    await expect(range).toHaveValue(String(change));
    await expect(root.locator('[data-held]')).toHaveText(held);
    await expect(root.locator('[data-key].held')).toHaveCount(held.split(' + ').length);
    await root.locator('[data-step="-1"]').click();
    await expect(root.locator('[data-held]')).toHaveText(prior);
    const frame=root.locator('input[type=number]');
    await frame.fill(String(change));
    await frame.press('Enter');
    await expect(range).toHaveValue(String(change));
    await expect(root.locator('[data-held]')).toHaveText(held);
    expect(await page.evaluate(()=>document.documentElement.scrollWidth-innerWidth)).toBeLessThanOrEqual(1);
  });
}

test('the last leftward step moves the front figure off the screen',async({page})=>{
  await page.goto(wizard);
  const calc=page.locator('[data-steps]');
  const range=calc.locator('input[type=range]');
  await expect(range).toBeVisible();
  await expect(calc.locator('tr').last().locator('td')).toHaveText(['0','255']);
  await range.focus();
  await page.keyboard.press('ArrowLeft');
  await expect(calc.locator('tr').last().locator('td')).toHaveText(['254','254']);
  await page.keyboard.press('End');
  await expect(calc.locator('output')).toHaveText('Frame 11,832');
  await expect(calc.locator('tr').last().locator('td')).toHaveText(['0','255']);
});
