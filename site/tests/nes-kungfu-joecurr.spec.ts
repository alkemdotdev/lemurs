import {expect,test} from '@playwright/test';

const route='/nes/games/kungfu/articles/kungfu-tas-gamea-3m29s372ms/';
const fmt=(n:number)=>n.toLocaleString('en-US');

test('each floor matches the visible counter and accounts for its part of 132 frames',async({page})=>{
  const errors:string[]=[];
  page.on('pageerror',err=>errors.push(err.message));
  await page.goto(route+'#joecurr');
  await expect(page.locator('.intro-run li')).toHaveCount(5);
  await expect(page.locator('.intro-run a.btn')).toHaveAttribute('href','https://www.youtube.com/watch?v=0nUgPEYsKjY');
  const root=page.locator('[data-joecurr]');
  await expect(root.locator('[data-match="3"]')).toBeVisible();
  await expect(page.locator('[data-joe-splits] tbody tr').last()).toContainText('12,715f');
  await expect(page.locator('[data-joe-splits] tbody td:last-child')).toHaveText(['55f','55f','121f','132f','132f','132f']);
  // Independent readings of READY, first score award, empty hall, then next READY.
  const rows=[
    [[489,1802,2016,3090],[487,1772,1998,3033],['Saved 28f','Lost 12f','Saved 39f','Saved 55f']],
    [[3090,4358,4529,6103],[3033,4301,4472,6046],['Tied','Tied','Tied','Tied']],
    [[6103,7383,7593,8671],[6046,7326,7517,8548],['Tied','Saved 19f','Saved 47f','Saved 66f']],
    [[8671,9959,10153,11739],[8548,9836,10032,11605],['Tied','Lost 2f','Saved 13f','Saved 11f']],
    [[11739,13043,13204,13204],[11605,12909,13070,13070],['Tied','Tied','Tied']],
  ] as const;
  for (const [i,[left,right,values]] of rows.entries()){
    const floor=i+1;
    await root.locator('label[for="match-'+floor+'"]').click();
    const panel=root.locator('[data-match="'+floor+'"]');
    await expect(panel).toBeVisible();
    await expect(panel.locator('tbody td:last-child')).toHaveText([...values]);
    const rail=panel.locator('input[type=range]');
    for(const elapsed of new Set([left[1]-left[0],right[1]-right[0],left[2]-left[0],right[2]-right[0]])){
      await rail.fill(String(elapsed));
      await expect(panel.locator('[data-reading]')).toHaveText([fmt(left[0]+elapsed),fmt(right[0]+elapsed)]);
      await expect(panel.locator('.crop img')).toHaveCount(2);
      const sizes=await panel.locator('.crop img').evaluateAll(async images=>Promise.all(images.map(async el=>{
        const image=el as HTMLImageElement;
        await image.decode();
        return [image.naturalWidth,image.naturalHeight];
      })));
      expect(sizes).toEqual([[2048,1792],[2048,1920]]);
    }
    if(floor!==5){
      const end=left[3]-left[0];
      await panel.locator('[data-moment="'+end+'"]').click();
      await expect(panel.locator('[data-reading]')).toHaveText([fmt(left[3]),fmt(right[0]+end)]);
      await expect(rail).toBeHidden();
      await panel.locator('.cues button').first().click();
      await expect(rail).toBeVisible();
    }
  }
  await page.locator('.proof summary').click();
  await expect(page.locator('.counts tbody tr').nth(2)).toContainText('7,593 / 7,517');
  expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);
  expect(errors).toEqual([]);
});

test('the comparison steps across a missing counter without substituting a picture',async({page})=>{
  await page.goto(route+'#joecurr');
  const root=page.locator('[data-joecurr]');
  await root.locator('label[for="match-4"]').click();
  const panel=root.locator('[data-match="4"]');
  const rail=panel.locator('input[type=range]');
  await rail.fill('1394');
  await expect(panel.locator('[data-reading]')).toHaveText(['10,065','9,942']);
  await expect(panel.locator('.missing').first()).toBeVisible();
  await expect(panel.locator('.crop img')).toHaveCount(1);
  await panel.locator('[data-next]').click();
  await expect(panel.locator('[data-reading]')).toHaveText(['10,066','9,943']);
  await expect(panel.locator('[data-note]')).toContainText('repeats');
  await expect(panel.locator('.crop img')).toHaveCount(2);
  await panel.locator('[data-prev]').click();
  await expect(rail).toHaveValue('1394');
  await panel.locator('[data-moment="2137"]').click();
  await expect(panel.locator('[data-reading]')).toHaveText(['10,808','10,685']);
  await expect(panel.locator('[data-note]')).toContainText('74,110');
  await panel.locator('[data-restart]').click();
  await expect(panel.locator('[data-play]')).toHaveText('Pause');
  await expect.poll(async()=>Number(await rail.inputValue())).toBeGreaterThan(1090);
  await panel.locator('[data-play]').click();
  const paused=await rail.inputValue();
  await page.waitForTimeout(180);
  await expect(rail).toHaveValue(paused);
  await expect(panel.locator('[role=alert]')).toBeHidden();
});

test('all five pairs, score splits and credits are readable with scripts off',async({browser,baseURL})=>{
  const page=await browser.newPage({baseURL,javaScriptEnabled:false,viewport:{width:320,height:780}});
  try{
    await page.goto(route+'#joecurr');
    const root=page.locator('[data-joecurr]');
    for(let floor=1;floor<=5;floor++){
      await root.locator('label[for="match-'+floor+'"]').click();
      const panel=root.locator('[data-match="'+floor+'"]');
      await expect(panel.locator('.lane:visible img')).toHaveCount(2);
      await expect(panel.locator('.playback')).toBeHidden();
      await expect(panel.locator('table')).toBeVisible();
    }
    await expect(root.locator('legend a').first()).toHaveAttribute('href','https://www.youtube.com/watch?v=yenPEP7UOTw');
    expect(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth)).toBe(true);
  }finally{await page.close();}
});
