import { expect, test, type Page } from '@playwright/test';

const url = '/docs/nes/';
const still = '13e702226cab5e033a8c2ab358ce341cb15a9393cb305bf3502d99cdfe53351f';
const moved = '265b11be4859fd576d2b32713d60ce8168a363c0fc1e0af9211ed3de9ee8c275';

async function frame(page: Page, value: number) {
  await expect(page.locator('#nes-debugger')).toHaveAttribute('data-frame', String(value));
}

function rgba(page: Page, source = '#nes-screen') {
  return page.locator(source).evaluate(async element => {
    const canvas = document.createElement('canvas');
    canvas.width = 256;
    canvas.height = 240;
    const ctx = canvas.getContext('2d')!;
    ctx.drawImage(element as HTMLCanvasElement | HTMLImageElement, 0, 0);
    const pixels = ctx.getImageData(0,0,256,240).data;
    const hash = await crypto.subtle.digest('SHA-256', pixels);
    return Array.from(new Uint8Array(hash), b => b.toString(16).padStart(2,'0')).join('');
  });
}

test('a one-frame press changes the screen, replays and can be replaced', async ({ page }) => {
  await page.goto(url);
  await frame(page,8);
  await expect(page.locator('#nes-state')).toHaveText('Paused');
  expect(await rgba(page)).toBe(still);
  expect(await rgba(page, '#nes-fallback img')).toBe(still);
  const right = page.getByRole('button',{name:'Right', exact:true});
  await page.keyboard.down('ArrowRight');
  await expect(right).toHaveAttribute('aria-pressed','true');
  await page.keyboard.press('.');
  await page.keyboard.up('ArrowRight');
  await frame(page,9);
  await expect(right).toHaveAttribute('aria-pressed','false');
  await expect(page.locator('#nes-pad-state')).toContainText('Right');
  expect(await rgba(page)).toBe(moved);
  await page.keyboard.press(',');
  await frame(page,8);
  await page.locator('#nes-next').click();
  await frame(page,9);
  expect(await rgba(page)).toBe(moved);
  await page.locator('#nes-scrub').fill('8');
  await frame(page,8);
  await page.locator('#nes-neutral').click();
  await page.locator('#nes-next').click();
  await frame(page,9);
  expect(await rgba(page)).toBe(still);
});

test('instruction, breakpoint, playback, seek and reset share one clock', async ({ page }) => {
  await page.goto(url);
  await frame(page,8);
  await page.locator('#nes-reset').click();
  await frame(page,0);
  await expect(page.locator('#nes-previous')).toBeDisabled();
  await expect(page.locator('#nes-pc')).toHaveText('$8000');
  await expect(page.locator('#nes-assembly')).toContainText('SEI');
  await page.locator('#nes-step').click();
  await expect(page.locator('#nes-pc')).toHaveText('$8001');
  await frame(page,0);
  const address = page.locator('#nes-address');
  await address.fill('$10000');
  await address.press('Enter');
  await expect(page.locator('#nes-break-status')).toContainText('hex');
  await address.fill('8002');
  await address.press('Enter');
  await page.locator('#nes-play').click();
  await expect(page.locator('#nes-reason')).toContainText('PC reached $8002');
  await expect(page.locator('#nes-pc')).toHaveText('$8002');
  await page.locator('#nes-clear').click();
  await page.locator('#nes-speed').selectOption('0.5');
  await page.locator('#nes-play').click();
  await expect(page.locator('#nes-state')).toHaveText('Playing');
  await expect.poll(() => page.locator('#nes-frame').inputValue()).not.toBe('0');
  await page.locator('#nes-play').click();
  await expect(page.locator('#nes-state')).toHaveText('Paused');
  const number = page.locator('#nes-frame');
  await number.fill('75');
  await number.press('Enter');
  await frame(page,75);
  await page.locator('#nes-scrub').fill('0');
  await frame(page,0);
  await page.locator('#nes-scrub').fill('75');
  await frame(page,75);
  await page.locator('#nes-reset').click();
  await frame(page,0);
  await expect(page.locator('#nes-length')).toHaveText('0f');
});

test('pixel coordinates use native pixels on both screen sizes', async ({ page }) => {
  await page.goto(url);
  await frame(page,8);
  const screen = page.locator('#nes-screen');
  await page.evaluate(() => document.fonts.ready);
  await screen.scrollIntoViewIfNeeded();
  const { x, y, width } = (await screen.boundingBox())!;
  expect([256,512]).toContain(width);
  await page.mouse.click(Math.ceil(x+width/2), Math.ceil(y+width/4));
  await expect(page.locator('#nes-sample')).toHaveText('128 px, 64 px · #FFFFFF');
  await page.locator('#nes-x-pixel').fill('255');
  await page.locator('#nes-y-pixel').fill('0');
  await expect(page.locator('#nes-sample')).toHaveText('255 px, 0 px · #030303');
  await expect(page.locator('#nes-zoom')).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth)).toBeLessThanOrEqual(1);
});

test('holding a button drives only the selected controller', async ({ page }) => {
  await page.goto(url);
  await frame(page,8);
  await page.locator('#nes-port').selectOption('1');
  const button = page.getByRole('button',{name:'Right', exact:true});
  await button.hover();
  await page.mouse.down();
  await expect(button).toHaveAttribute('aria-pressed','true');
  await page.keyboard.press('.');
  await frame(page,9);
  await page.mouse.up();
  await expect(button).toHaveAttribute('aria-pressed','false');
  await expect(page.locator('#nes-pad-state')).toContainText('Right');
  expect(await rgba(page)).toBe(still);
  await page.locator('#nes-port').selectOption('0');
  await expect(page.locator('#nes-pad-state')).toContainText('None');
});

test.describe('Two-finger controls', () => {
  test.use({ hasTouch:true });
  test('touch input survives a second finger advancing the frame', async ({ page }) => {
    const width = page.viewportSize()!.width;
    if (width > 1080) await page.setViewportSize({width, height:1100});
    await page.goto(url);
    await frame(page,8);
    await page.locator('.nes-pad').scrollIntoViewIfNeeded();
    const client = await page.context().newCDPSession(page);
    async function point(selector: string, id: number) {
      const box = (await page.locator(selector).boundingBox())!;
      return {x:box.x + box.width/2, y:box.y + box.height/2, id};
    }
    const right = await point('[data-pad=Right]', 1);
    const step = await point('#nes-next', 2);
    await client.send('Input.dispatchTouchEvent', {type:'touchStart',touchPoints:[right]});
    await expect(page.locator('[data-pad=Right]')).toHaveAttribute('aria-pressed','true');
    await client.send('Input.dispatchTouchEvent', {type:'touchStart',touchPoints:[right, step]});
    await client.send('Input.dispatchTouchEvent', {type:'touchEnd',touchPoints:[]});
    await expect(page.locator('[data-pad=Right]')).toHaveAttribute('aria-pressed','false');
    await frame(page,9);
    expect(await rgba(page)).toBe(moved);
  });
});

test.describe('Static reference', () => {
  test.use({ javaScriptEnabled:false });
  test('the docs link opens the still without scripts', async ({ page }) => {
    await page.goto('/docs/');
    await page.locator('main a[href="/docs/nes/"]').click();
    await expect(page.locator('#nes-fallback img')).toBeVisible();
    await expect(page.locator('#nes-fallback')).toContainText('Sunset flight, frame 8');
    await expect(page.locator('.nes-work')).toBeHidden();
  });
});

test('keyboard navigation preserves a recorded future until a pad button changes it', async ({ page }) => {
  await page.goto(url);
  await frame(page,8);
  await page.keyboard.down('ArrowRight');
  await page.keyboard.press('.');
  await frame(page,9);
  await page.keyboard.press('.');
  await page.keyboard.up('ArrowRight');
  await frame(page,10);
  const length = page.locator('#nes-length');
  await expect(length).toHaveText('10f');
  const select = page.locator('[data-pad=Select]');
  const input = page.locator('#nes-pad-state');
  await page.locator('#nes-scrub').fill('8');
  await frame(page,8);
  await page.locator('#nes-next').focus();
  await page.keyboard.press('Shift+Tab');
  await expect(page.locator('#nes-previous')).toBeFocused();
  await page.keyboard.press('.');
  await frame(page,9);
  await expect(length).toHaveText('10f');
  await expect(input).toContainText('Right');
  expect(await rgba(page)).toBe(moved);

  await page.keyboard.press('Shift+ArrowRight');
  await page.keyboard.press('Control+x');
  await page.keyboard.press('Alt+s');
  await page.keyboard.press('Shift+z');
  await page.keyboard.press('/');
  const search = page.getByRole('searchbox');
  await search.pressSequentially('sxz.');
  await expect(search).toHaveValue('sxz.');
  await search.press('Escape');
  await page.keyboard.press('Escape');
  await frame(page,9);
  await page.keyboard.press('.');
  await frame(page,10);
  await expect(input).toContainText('Right');

  await page.locator('#nes-scrub').fill('8');
  await frame(page,8);
  await page.locator('#nes-screen').focus();
  await page.keyboard.down('s');
  await expect(select).toHaveAttribute('aria-pressed','true');
  await page.keyboard.press('.');
  await page.keyboard.up('s');
  await frame(page,9);
  await expect(input).toContainText('Select');
  await expect(length).toHaveText('9f');
  expect(await rgba(page)).toBe(still);
});

test('an invalid pixel coordinate cannot leave a stale color or magnified frame', async ({ page }) => {
  await page.goto(url);
  await frame(page,8);
  await page.locator('#nes-video').click();
  const x = page.locator('#nes-x-pixel');
  const y = page.locator('#nes-y-pixel');
  const sample = page.locator('#nes-sample');
  const lens = page.locator('#nes-zoom');
  const center = () => lens.evaluate(canvas => Array.from(
    (canvas as HTMLCanvasElement).getContext('2d')!.getImageData(12,9,1,1).data,
  ));
  await x.fill('128');
  await y.fill('64');
  await expect(sample).toHaveText('128 px, 64 px · #FFFFFF');
  await x.fill('');
  await page.locator('#nes-reset').click();
  await frame(page,0);
  await expect(sample).not.toContainText('#FFFFFF');
  expect(await center()).toEqual([0,0,0,0]);
  await expect(page.locator('.nes-color span')).toBeHidden();
  await x.fill('128');
  await expect(sample).toHaveText('128 px, 64 px · #5B5B5B');
  expect(await center()).toEqual([91,91,91,255]);
  await y.fill('240');
  await expect(sample).not.toContainText('#5B5B5B');
  expect(await center()).toEqual([0,0,0,0]);
});

test.describe('Native pixel hit testing on a fractional display origin', () => {
  test.use({ viewport:{ width:375, height:1000 }, deviceScaleFactor:3, hasTouch:true });
  test('touch selects the star at 4 px on both axes', async ({ page }) => {
    await page.goto(url);
    await frame(page,8);
    await page.evaluate(() => document.fonts.ready);
    const screen = page.locator('#nes-screen');
    const box = (await screen.boundingBox())!;
    expect(box.x % 1).toBeCloseTo(0.5);
    await page.touchscreen.tap(Math.ceil(box.x+4),Math.ceil(box.y+4));
    await expect(page.locator('#nes-sample')).toHaveText('4 px, 4 px · #FFFFFF');
  });
});
