import { expect, test } from '@playwright/test';

const home = '/games/nes/kungfu/';

test('the first clear uses visible edges and keeps the three tied inputs', async ({ page }) => {
  await page.goto('/games/');
  await page.getByRole('searchbox', { name: 'Find a game' }).fill('kung');
  await page.getByRole('link', { name: /^Kung Fu/ }).click();
  await expect(page).toHaveURL(new RegExp(home + '$'));
  await expect(page.locator('#board tbody data')).toHaveText('3:30.287');
  await page.getByRole('link', { name: 'All 24 runs' }).click();
  const rows = page.locator('#game-a tbody tr');
  await expect(rows).toHaveCount(24);
  await expect(page.locator('#game-a summary').filter({ hasText: 'Starting input' })).toHaveCount(3);
  await expect(page.locator('#M6908')).toContainText('Reference only');
  for (const id of ['Skim', 'Tap', 'LateTurn']) {
    await page.locator('#'+id+' summary').click();
    await expect(page.locator('#'+id+' dd')).toHaveText(['487','13,125','12,638 frames','13,091 frames','814 frames']);
  }
  await page.locator('#M1358 summary').click();
  await expect(page.locator('#M1358 dd')).toHaveText(['489','13,325','12,836 frames','13,290 frames','815 frames']);
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(page.viewportSize()!.width);
});

test('the comparison keeps leg times and cumulative leads separate', async ({ page }) => {
  await page.goto(home+'articles/first-clear/');
  const legs = page.locator('.leg strong');
  await expect(legs).toHaveText(['77f ahead','99f ahead','154f ahead','165f ahead','165f ahead']);
  await expect(page.locator('.bar').last()).toHaveText('Tied');
  const compare = page.getByRole('combobox', { name: 'Compare Skim with' });
  await compare.selectOption('Cross');
  await expect(legs).toHaveText(['Tied','Tied','Tied','Tied','14f ahead']);
  await compare.selectOption('Tap');
  await expect(legs).toHaveText(Array(5).fill('Tied'));
  await compare.selectOption('M1358');
  await expect(legs.last()).toHaveText('198f ahead');
  await expect(page.locator('figure img')).toHaveJSProperty('naturalWidth', 800);
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(page.viewportSize()!.width);
});

test('the position and bonus diagrams work with the keyboard and no script', async ({ browser }) => {
  const page = await browser.newPage({ javaScriptEnabled:false, viewport:{width:320,height:800} });
  try {
    await page.goto(home+'articles/technique/');
    const prior = page.getByRole('radio', { name:/Frame 1,968/ });
    await expect(prior).toBeChecked();
    await prior.press('ArrowRight');
    await expect(page.locator('.readout:visible')).toContainText('Skim · 8 px · Stairs');
    await expect(page.locator('.readout:visible')).toContainText('Left only · 8 px · Blocked');
    await page.goto(home+'articles/bonus/');
    await expect(page.locator('.selected:visible')).toContainText('frame 8,477');
    await page.getByRole('radio', {name:'192 / 256'}).press('ArrowRight');
    await expect(page.locator('.selected:visible')).toContainText('frame 8,488');
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  } finally {
    await page.close();
  }
});

test('article links name the move or result and supply the page title', async ({ page }) => {
  await page.goto(home);
  const links = page.locator('main a.story');
  const items = await links.evaluateAll(nodes => nodes.map(a => ({
    label: a.textContent!.trim(), href: (a as HTMLAnchorElement).href,
  })));
  expect(items.map(i=>i.label)).toEqual([
    'Skim clears Game A in 3:30.287',
    'Skim gains 165 frames before floor 5',
    'Turn right for 2 frames to pass the knife thrower',
    'One late step costs 11 frames on floor 3',
  ]);
  for (const {label,href} of items) {
    await page.goto(href);
    await expect(page.getByRole('heading', {level:1})).toHaveText('Kung Fu — '+label);
    await expect(page).toHaveTitle(new RegExp('Kung Fu — '+label));
  }
});

test('the public article explains the fights without shipping the private recording', async ({ page }) => {
  await page.goto(home+'articles/fights/');
  await expect(page.locator('#film-data')).toHaveCount(0);
  await expect(page.locator('#watch')).toBeHidden();
  await expect(page.locator('#floor-5 h2')).toHaveText('Press B on frame 12,959 to beat Mr. X');
  await expect(page.locator('#timing h2')).toHaveText('The timer stops 164 frames after Mr. X falls');
  await expect(page.locator('.chapter figure')).toHaveCount(18);
  await page.locator('#film-load input').setInputFiles({
    name: 'invalid.json', mimeType: 'application/json', buffer: Buffer.from('{}'),
  });
  await expect(page.getByRole('alert')).toContainText('Expected the verified skim recording');
  await expect(page.locator('#watch')).toBeHidden();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(page.viewportSize()!.width);
});

// This test opts into the running loopback server with the original captures.
// The public build above stays independent of the cartridge and private movie.
if (process.env.LEMURS_KUNGFU_CAPTURE && process.env.LEMURS_TEST_ORIGIN?.startsWith('http://127.0.0.1:')) {
  test('compare the private fights at the exact edited inputs', async ({ page }) => {
    const reply = await page.goto(home+'articles/fights/#watch');
    expect(reply?.headers()['cache-control']).toContain('no-store');
    const viewer = page.locator('#watch');
    await expect(page.locator('#kung-film')).toHaveAttribute('data-ready','true');
    for (const [scene, row, original, edited] of [
      ['turn', '1799', 'Right', 'Left'],
      ['boomerang', '4278', 'Right + B', 'Right'],
      ['giant', '7340', 'Left + B', 'Left'],
      ['wizard', '9858', 'A', 'Released'],
      ['final', '12959', 'Left + B', 'Left'],
    ]) {
      await viewer.locator('.film-nav [data-scene="'+scene+'"]').click();
      await viewer.locator('#bookmarks button').first().click();
      await expect(viewer).toHaveAttribute('data-frame',row);
      await expect(viewer.locator('.held')).toHaveText([original,edited]);
    }
    await viewer.getByRole('button',{name:'Remove the first B'}).click();
    await expect(viewer).toHaveAttribute('data-scene','early');
    await expect(viewer).toHaveAttribute('data-frame','12964');
    await expect(viewer.locator('.boss')).toHaveText(['KO','KO']);
    await viewer.getByRole('button',{name:'Remove the second B'}).click();
    await expect(viewer).toHaveAttribute('data-scene','final');
    await expect(viewer.locator('.boss')).toHaveText(['KO','24 HP']);
    await viewer.getByRole('button',{name:'Finish',exact:true}).click();
    await expect(viewer.locator('.pace')).toContainText('3:30.287');
    await viewer.getByRole('button',{name:'Previous frame'}).click();
    await expect(viewer).toHaveAttribute('data-frame','13124');
    await viewer.getByRole('button',{name:'Next frame'}).click();
    await expect(viewer).toHaveAttribute('data-frame','13125');
  });
}
