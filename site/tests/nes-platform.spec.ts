import { expect, test } from '@playwright/test';

test('NES hardware, clock, games and proof share one platform page', async ({ page }) => {
  await page.goto('/nes/');
  await expect(page.locator('h1')).toHaveText('Nintendo Entertainment System');
  await expect(page.getByRole('heading', {name:'One NTSC frame'})).toBeVisible();
  await expect(page.locator('.games a')).toHaveCount(3);
  await page.getByRole('button',{name:'Vblank'}).click();
  const clock = page.getByRole('slider');
  await expect(clock).toHaveAttribute('aria-valuetext','Vblank, line 241, dot 1');
  await page.getByRole('button',{name:'Pre-render'}).click();
  await expect(clock).toHaveAttribute('aria-valuetext','Pre-render, line 261, dot 1');
  await page.getByRole('button',{name:'Last dot'}).click();
  await expect(clock).toHaveValue('89341');
  await page.getByRole('checkbox').check();
  await expect(clock).toHaveValue('89340');
  await expect(clock).toHaveAttribute('aria-valuetext','Pre-render, line 261, dot 339');
  await page.getByRole('button',{name:'First line'}).click();
  await expect(clock).toHaveValue('0');
  await expect(page.locator('.screen i')).toBeVisible();
  await page.getByRole('link',{name:'Read the proof'}).click();
  await expect(page.locator('pre .block:target')).toContainText('odd_render_frame_length');
  await page.getByRole('link',{name:'NES',exact:true}).click();
  await page.getByRole('link',{name:/Console Run a frame/}).click();
  await expect(page.locator('pre .block:target')).toContainText('def runFrame ');
});

test('hardware articles compare measured samples without JavaScript', async ({browser})=>{
  const page=await browser.newPage({javaScriptEnabled:false,viewport:{width:320,height:780}});
  for (const [article,control] of [['mmc2','Read $0FE9'],['ppu-latch','Within blanking']]) {
    await page.goto('/nes/');
    await page.locator('main a[href="/nes/articles/'+article+'/"]').click();
    const option=page.getByRole('radio',{name:control});
    await page.getByText(control,{exact:true}).first().click();
    await expect(option).toBeChecked();
    expect(await page.evaluate(()=>document.documentElement.scrollWidth-innerWidth)).toBeLessThanOrEqual(1);
  }
  await page.close();
});
