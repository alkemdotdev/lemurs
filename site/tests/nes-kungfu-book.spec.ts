import { expect, test } from '@playwright/test';

const index = '/blog/kung-fu/';
const parts = ['program','boot','display','inputs','jump','spacing','spawns','knife','bosses','score','stairs','proof','barrier','pass'];
const path = (part: string) => '/blog/kung-fu-' + part + '/';

test('the home page, blog and game point to one ordered series', async ({ page }) => {
  for (const url of ['/', '/blog/', '/nes/games/kungfu/']) {
    await page.goto(url);
    await expect(page.locator('main a[href="/blog/kung-fu/"]')).toBeVisible();
  }
  await page.locator('main a[href="/blog/kung-fu/"]').click();
  await expect(page).toHaveURL(new RegExp(index + '$'));
  const links = page.locator('#contents li a');
  await expect(links).toHaveCount(parts.length);
  const hrefs = await links.evaluateAll(anchors => anchors.map(a => a.getAttribute('href')));
  expect(hrefs).toEqual(parts.map(path));
  await page.getByRole('button', { name: 'Search Lemurs' }).click();
  const search = page.getByRole('dialog');
  await search.getByRole('searchbox').fill('last pixel');
  await expect(search.locator('a[href="'+path('proof')+'"]')).toBeVisible();
});

test('browse the address book and distinguish visits from memory labels', async ({ page }) => {
  await page.goto(path('program'));
  const box = page.locator('#symbols');
  const search = box.getByRole('searchbox');
  await expect(box.locator('[aria-live]')).toHaveText('1–7 of 1,046');
  await box.getByRole('button', { name: 'Next →' }).click();
  await expect(box.locator('[aria-live]')).toHaveText('8–14 of 1,046');
  for (const [value, symbol, count] of [
    ['a696','UpdateFloorScroll','85,498'], ['$0067','playerWalk','—'],
    ['0xD475','Boss5BlockPhase','0'], ['Reset','$8258','10'],
  ]) {
    await search.fill(value);
    const row = box.locator('tbody tr').filter({ hasText: symbol });
    await expect(row).toHaveCount(1);
    await expect(row.locator('td:last-child')).toHaveText(count);
  }
  await search.fill('not an address');
  await expect(box.locator('[aria-live]')).toHaveText('No matches');
  await expect(box.locator('tbody tr')).toHaveCount(0);
  await box.getByRole('button', { name: 'Knife', exact: true }).click();
  await expect(box.locator('tbody tr').first()).toContainText(/Knife/i);
  await expect(page.locator('main')).not.toContainText('REPLACE_');
});

test('the carry comparison matches the mathematical condition for all 256 bytes', async ({ page }) => {
  await page.goto(path('proof'));
  const output = page.locator('.trial .outcome');
  await page.getByRole('button', { name: '223', exact:true }).click();
  await expect(output).toContainText('stays in play');
  await page.locator('#byte').press('ArrowRight');
  await expect(output).toContainText('starts the stairs');
  const wrong = await page.locator('#byte').evaluate((slider: HTMLInputElement) => {
    const failures = [];
    for(let i=0;i<256;i++){
      slider.value = String(i);
      slider.dispatchEvent(new Event('input'));
      const climbs = document.querySelector('.trial .outcome')!.textContent!.includes('starts the stairs');
      if(climbs !== (i >= 224) || document.querySelector('[data-rem]')!.textContent !== ((i + 32) & 255) + ' / 256')
        failures.push(i);
    }
    return failures;
  });
  expect(wrong).toEqual([]);
  await expect(page.locator('main pre:visible')).toContainText('theorem last_pixel');
  await page.getByText('Follow the permitted walk through the final mode check').click();
  await expect(page.locator('main pre:visible').last()).toContainText('theorem walk_to_stairs');
});

test('read the full series on a narrow phone without scripts', async ({ browser }) => {
  const page = await browser.newPage({ javaScriptEnabled:false, viewport:{ width:320, height:840 }});
  try {
    await page.goto(index);
    await page.getByText('Start with the cartridge', { exact:false }).click();
    for(const [i,slug] of parts.entries()) {
      await expect(page).toHaveURL(new RegExp(path(slug)+'$'));
      const main = page.locator('main');
      await expect(main.locator('h1')).toHaveCount(1);
      await expect(main.locator('.intro p')).toContainText('TL;DR');
      await expect(main.locator('pre').first()).toBeAttached();
      await expect(main.locator('img').first()).toBeAttached();
      const contents = page.locator('.line details');
      await expect(contents.locator('summary')).toHaveText('Part '+(i+1)+' of '+parts.length);
      await contents.locator('summary').click();
      await expect(contents.locator('[aria-current="page"]')).toHaveAttribute('href',path(slug));
      expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
      await contents.locator('summary').click();
      if (i+1<parts.length) await page.locator('a.next').click();
    }
  } finally { await page.close(); }
});
