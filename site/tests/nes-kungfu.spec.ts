import { expect, test } from '@playwright/test';

const home = '/nes/games/kungfu/';

test('the right turn leads the previous two-knife clears on visible timing', async ({ page }) => {
  await page.goto('/games/');
  await page.getByRole('searchbox', { name: 'Find a game' }).fill('kung');
  await page.getByRole('link', { name: /^Kung Fu/ }).click();
  await expect(page).toHaveURL(new RegExp(home + '$'));
  await expect(page.locator('#board tbody data')).toHaveText('3:29.372');
  await expect(page.locator('#board tbody a')).toHaveAttribute('href', home+'runs/#ReverseJump');
  await expect(page.locator('.count')).toHaveText('12,583 frames');
  await expect(page.getByRole('link', {name:'Watch the 3:29.372 run'})).toHaveAttribute('href', home+'articles/kungfu-tas-gamea-3m29s372ms/');
  await expect(page.getByRole('link', {name:'Download the inputs'})).toHaveAttribute('href', home+'articles/kungfu-tas-gamea-3m29s372ms/#download');
  await page.getByRole('link', { name: 'All 27 runs' }).click();
  const rows = page.locator('#game-a tbody tr');
  await expect(rows).toHaveCount(27);
  await expect(page.locator('#game-a summary').filter({ hasText: 'Starting input' })).toHaveCount(1);
  await expect(page.locator('#ReverseJump summary')).toContainText('Starting input');
  for (const [id, time, finish, frames, rows] of [
    ['ReverseJump', '3:29.372', '13,070', '12,583 frames', '14,234 frames'],
    ['DoubleStairs', '3:29.738', '13,092', '12,605 frames', '14,256 frames'],
    ['AirStairs', '3:29.921', '13,103', '12,616 frames', '14,256 frames'],
  ]) {
    const run = page.locator('#' + id);
    await expect(run).toContainText(time);
    await run.locator('summary').click();
    await expect(run.locator('dd')).toHaveText(['487', finish, frames, rows]);
  }
  await expect(page.locator('#M6908')).toContainText('Reference only');
  for (const id of ['Skim', 'Tap', 'LateTurn']) {
    await page.locator('#' + id + ' summary').click();
    await expect(page.locator('#' + id + ' dd')).toHaveText([
      '487',
      '13,125',
      '12,638 frames',
      '13,091 frames',
      '814 frames',
    ]);
  }
  await page.locator('#M1358 summary').click();
  await expect(page.locator('#M1358 dd')).toHaveText([
    '489',
    '13,325',
    '12,836 frames',
    '13,290 frames',
    '815 frames',
  ]);
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(
    page.viewportSize()!.width,
  );
});

test('the comparison keeps leg times and cumulative leads separate', async ({ page }) => {
  await page.goto(home + 'articles/first-clear/');
  const legs = page.locator('.leg strong');
  await expect(legs).toHaveText(['77f ahead', '99f ahead', '154f ahead', '165f ahead', '165f ahead']);
  await expect(page.locator('.bar').last()).toHaveText('Tied');
  const compare = page.getByRole('combobox', { name: 'Compare the 3:30.287 run with' });
  await compare.selectOption('ReverseJump');
  await expect(legs).toHaveText(['11f behind', '11f behind', '55f behind', '55f behind', '55f behind']);
  await compare.selectOption('DoubleStairs');
  await expect(legs).toHaveText(['11f behind', '11f behind', '33f behind', '33f behind', '33f behind']);
  await compare.selectOption('AirStairs');
  await expect(legs).toHaveText(['Tied', 'Tied', '22f behind', '22f behind', '22f behind']);
  await compare.selectOption('Cross');
  await expect(legs).toHaveText(['Tied', 'Tied', 'Tied', 'Tied', '14f ahead']);
  await compare.selectOption('Tap');
  await expect(legs).toHaveText(Array(5).fill('Tied'));
  await compare.selectOption('M1358');
  await expect(legs.last()).toHaveText('198f ahead');
  await expect(page.locator('figure img')).toHaveJSProperty('naturalWidth', 800);
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(
    page.viewportSize()!.width,
  );
});

test('the position and bonus diagrams work with the keyboard and no script', async ({ browser }) => {
  const page = await browser.newPage({
    javaScriptEnabled: false,
    viewport: { width: 320, height: 800 },
  });
  try {
    await page.goto(home + 'articles/technique/');
    const prior = page.getByRole('radio', { name: /Frame 1,968/ });
    await expect(prior).toBeChecked();
    await prior.press('ArrowRight');
    await expect(page.locator('.readout:visible')).toContainText('Turn right · 8 px · Stairs');
    await expect(page.locator('.readout:visible')).toContainText('Left only · 8 px · Blocked');
    await page.goto(home + 'articles/bonus/');
    await expect(page.locator('.selected:visible')).toContainText('frame 8,477');
    await page.getByRole('radio', { name: '192 / 256' }).press('ArrowRight');
    await expect(page.locator('.selected:visible')).toContainText('frame 8,488');
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  } finally {
    await page.close();
  }
});

test('article links name the move or result and supply the page title', async ({ page }) => {
  await page.goto(home);
  const links = page.locator('main a.story');
  const items = await links.evaluateAll((nodes) =>
    nodes.map((a) => ({
      label: a.textContent!.trim(),
      href: (a as HTMLAnchorElement).href,
    })),
  );
  expect(items.map((i) => i.label)).toEqual([
    'Game A TAS in 3:29.372',
    'Beat all five bosses in Game A',
    'The first four floors save 165 frames',
    'Turn right for 2 frames to pass the knife thrower',
    'One late step costs 11 frames on floor 3',
    'Thomas walks 9 pixels in 8 steps',
    'Aim for the floor 3 stairs by frame 7,507',
    'Mr. X stops Thomas from 18 pixels away',
    'One more pixel starts the stairs',
    'How the Wizard and Mr. X cost 50 frames on one route',
    'Turn right at the floor 3 stairs to clear Game A in 3:29.372',
  ]);
  for (const { label, href } of items) {
    await page.goto(href);
    const title = label === 'Game A TAS in 3:29.372' ? 'Walkthrough of Kung Fu (NES) — ' + label : 'Kung Fu — ' + label;
    await expect(page.getByRole('heading', { level: 1 })).toHaveText(title);
    await expect(page).toHaveTitle(title + ' · Lemurs');
  }
});

test('at 18 px only Mr. X blocks the step, even without JavaScript', async ({ browser }) => {
  const page = await browser.newPage({
    javaScriptEnabled: false,
    viewport: { width: 320, height: 800 },
  });
  try {
    await page.goto(home + 'articles/spacing/');
    const pair = page.locator('.pair:visible');
    const values = pair.locator('dd');
    await expect(values).toHaveText(['18 px', '299 px', '224 / 256', '18 px', '281 px', '224 / 256']);
    await page.getByRole('radio', { name: 'Before' }).press('ArrowRight');
    await expect(values).toHaveText(['16 px', '297 px', '0 / 256', '18 px', '281 px', '224 / 256']);
    await expect(pair.locator('a')).toHaveText(['Frame 7,318', 'Frame 12,912']);
    for (const image of await pair.locator('img').all()) {
      await expect(image).toHaveJSProperty('naturalWidth', 2048);
    }
    await page.getByRole('radio', { name: 'After 1 frame' }).press('ArrowRight');
    await expect(values).toHaveText(['15 px', '296 px', '32 / 256', '18 px', '281 px', '224 / 256']);
    await page.getByText('Follow the seven Left inputs').click();
    await expect(page.getByRole('link', { name: 'frame 7,315', exact: true })).toHaveAttribute(
      'href', '../fights/?scene=full&frame=7315#watch',
    );
    await page.getByText('Check the distance rule in Lean').click();
    await expect(page.locator('pre:visible')).toContainText('theorem permitted_eq');
    await page.getByText('Check what the cartridge proof covers').click();
    await expect(page.locator('pre:visible').last()).toContainText('theorem gate_exact');
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
    await pair.getByRole('link', { name: /Frame 12,913/ }).click();
    await expect(page).toHaveURL(/fights\/\?scene=full&frame=12913#watch$/);
  } finally {
    await page.close();
  }
});

test('only the extra pixel starts the stairs on arrival', async ({ browser }) => {
  const page = await browser.newPage({
    javaScriptEnabled: false,
    viewport: { width: 320, height: 800 },
  });
  try {
    await page.goto(home + 'articles/camera/');
    const pair = page.locator('.pair:visible');
    const values = pair.locator('dd');
    await expect(values).toHaveText([
      '64 px', '0 px', '192 px', '128 / 256', '1,472 px', '0 px', '1,600 px', '192 / 256',
    ]);
    await page.getByRole('radio', { name: '112 px' }).press('ArrowRight');
    await expect(values).toHaveText([
      '64 px', '64 px', '128 px', '160 / 256', '1,472 px', '−64 px', '1,664 px', '224 / 256',
    ]);
    await page.getByRole('radio', { name: '48 px' }).press('ArrowRight');
    await expect(values).toHaveText([
      '64 px', '111 px', '81 px', '224 / 256', '1,472 px', '−111 px', '1,711 px', '0 / 256',
    ]);
    await page.getByRole('radio', { name: '1 px', exact: true }).press('ArrowRight');
    await expect(values).toHaveText([
      '64 px', '112 px', '80 px', '0 / 256', '1,472 px', '−112 px', '1,712 px', '32 / 256',
    ]);
    await expect(pair.locator('b')).toHaveText(['Stairs started', 'Still in play']);
    await page.getByText('Check the camera rule in Lean').click();
    await expect(page.locator('pre:visible')).toContainText('theorem step_eq');
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
    await pair.getByRole('link', { name: /frame 10,084/ }).click();
    await expect(page).toHaveURL(/fights\/\?scene=full&frame=10084#watch$/);
  } finally {
    await page.close();
  }
});

test('step through the walking carry and the deadline without JavaScript', async ({ browser }) => {
  const page = await browser.newPage({
    javaScriptEnabled: false,
    viewport: { width: 320, height: 800 },
  });
  try {
    await page.goto(home + 'articles/movement/');
    const sample = page.locator('.reading:visible');
    const values = sample.locator('dd');
    await expect(values).toHaveText(['286 px', '0 / 256', '2 px', '3 px']);
    await page.getByRole('radio', { name: 'Step 2' }).press('ArrowLeft');
    await expect(values).toHaveText(['288 px', '224 / 256', '1 px', '1 px']);
    await page.locator('label[for=walk-7348]').click();
    await expect(values).toHaveText(['280 px', '192 / 256', '1 px', '9 px']);
    await expect(page.locator('tfoot td')).toHaveText(['12,418f', '12,638f', '220f']);
    await page.getByText('Read the clock and five-floor bound in Lean').click();
    await expect(page.locator('pre:visible')).toContainText('theorem five_floors');
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
    await page.goto(home + 'articles/giant/');
    await expect(values.last()).toHaveText('frame 7,507');
    await page.getByRole('radio', { name: 'Frame 7,312' }).press('ArrowRight');
    await expect(values.last()).toHaveText('frame 7,508');
    await expect(sample).toContainText('1 frame too late');
    await expect(sample.locator('img')).toHaveJSProperty('naturalWidth', 2048);
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(320);
  } finally {
    await page.close();
  }
});

test('open the kick in the full replay at the exact movement sample', async ({ page }) => {
  await page.goto(home + 'articles/movement/');
  await page.getByRole('link', { name: 'Open the replay at frame 7,342' }).click();
  await expect(page.locator('#watch')).toHaveAttribute('data-frame', '7342');
  await expect(page.locator('#watch')).toHaveAttribute('data-scene', 'full');
});

test('choose which frame of the kick to compare from the game homepage', async ({ page }) => {
  await page.goto(home);
  await expect(page.locator('svg[data-cartridge="NES-SX-USA"] image')).toHaveAttribute(
    'href',
    /label.*webp/,
  );
  await expect(page.locator('.image img:visible')).toHaveAttribute(
    'src',
    '/replays/kungfu/still-12964.webp',
  );
  await page.getByText('Release B', { exact: true }).click();
  await expect(page.locator('.image img:visible')).toHaveAttribute(
    'src',
    '/replays/kungfu/miss-12964.webp',
  );
  await expect(page.locator('.outcome strong:visible')).toHaveText('Thomas misses');
  await expect(page.locator('.filmstrip img')).toHaveCount(5);
  await page.locator('.filmstrip a').nth(3).click();
  await expect(page.locator('#watch')).toHaveAttribute('data-frame', '9893');
  await expect(page.locator('#watch')).toHaveAttribute('data-scene', 'wizard');
});

test('the page shows gameplay without a file picker or private input stream', async ({ page }) => {
  await page.goto(home + 'articles/fights/');
  await expect(page.locator('#film-data,input[type=file]')).toHaveCount(0);
  await expect(page.locator('#watch')).toBeVisible();
  await expect(page.locator('#floor-5 h2')).toHaveText('Press B on frame 12,959 to beat Mr. X');
  await expect(page.locator('#timing h2')).toHaveText('The timer stops 164 frames after Mr. X falls');
  const pictures = page.locator('.chapter figure img');
  await expect(pictures).toHaveCount(18);
  // The browser loads these pictures only when a reader comes near them.
  await pictures.first().scrollIntoViewIfNeeded();
  await expect(pictures.first()).toHaveJSProperty('naturalWidth', 256);
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(
    page.viewportSize()!.width,
  );
});

test('compare the public fights at the exact edited inputs', async ({ page }) => {
  await page.goto(home + 'articles/fights/#watch');
  const viewer = page.locator('#watch');
  await expect(page.locator('#kung-film')).toHaveAttribute('data-ready', 'true');
  for (const [scene, row, original, edited] of [
    ['turn', '1799', 'Right', 'Left'],
    ['boomerang', '4278', 'Right + B', 'Right'],
    ['giant', '7340', 'Left + B', 'Left'],
    ['wizard', '9858', 'A', 'Released'],
    ['final', '12959', 'Left + B', 'Left'],
  ]) {
    await viewer.locator('.film-nav [data-scene="' + scene + '"]').click();
    await viewer.locator('#bookmarks button').first().click();
    await expect(viewer).toHaveAttribute('data-frame', row);
    await expect(viewer.locator('.held')).toHaveText([original, edited]);
  }
  await viewer.getByRole('button', { name: 'Remove the first B' }).click();
  await expect(viewer).toHaveAttribute('data-scene', 'early');
  await expect(viewer).toHaveAttribute('data-frame', '12964');
  await expect(viewer.locator('.boss')).toHaveText(['KO', 'KO']);
  await viewer.getByRole('button', { name: 'Remove the second B' }).click();
  await expect(viewer).toHaveAttribute('data-scene', 'final');
  await expect(viewer.locator('.boss')).toHaveText(['KO', '24 HP']);
  await viewer.getByRole('button', { name: 'Finish', exact: true }).click();
  await expect(viewer.locator('.pace')).toContainText('3:30.287');
  await viewer.getByRole('button', { name: 'Previous frame' }).click();
  await expect(viewer).toHaveAttribute('data-frame', '13124');
  await viewer.getByRole('button', { name: 'Next frame' }).click();
  await expect(viewer).toHaveAttribute('data-frame', '13125');
});

test('display run descriptions in links, menus, the player and search', async ({ page }) => {
  const names = /\b(Skim|LateTurn|Kestrel|Lapis|Onyx|EarlyHit|Joeref|Sable|Hinge|JumpLeft|DoubleStairs|AirStairs|ReverseJump)\b/i;
  for (const slug of [
    '',
    'runs/',
    'articles/first-clear/',
    'articles/technique/',
    'articles/fights/',
    'articles/movement/',
    'articles/giant/',
    'articles/spacing/',
    'articles/camera/',
    'articles/limits/',
    'articles/air-stairs/',
  ]) {
    await page.goto(home + slug);
    await expect(page.locator('main')).not.toContainText(names);
    expect(await page.title()).not.toMatch(names);
    for (const label of await page
      .locator('main [aria-label]')
      .evaluateAll((nodes) => nodes.map((n) => n.getAttribute('aria-label'))))
      expect(label).not.toMatch(names);
  }
  await page.getByRole('button', { name: 'Search Lemurs' }).click();
  const dialog = page.getByRole('dialog', { name: 'Search Lemurs' });
  await dialog.getByRole('searchbox').fill('Kung Fu');
  await expect(dialog.getByRole('link', { name: /Beat all five bosses/ })).toBeVisible();
  await expect(dialog).not.toContainText(names);
});

test('the front page links both original labels and the gameplay', async ({ page }) => {
  await page.goto('/');
  await expect(page.locator('.rack [data-cartridge]')).toHaveCount(2);
  await expect(page.locator('.rack [data-cartridge="NES-SM-USA"] image')).toHaveAttribute(
    'href',
    /label.*webp/,
  );
  await page.locator('a.watch').click();
  await expect(page.locator('#watch')).toHaveAttribute('data-frame', '12964');
});
