import { expect, test } from '@playwright/test';
import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import lean from '../../Lemurs/NES/Instruments/Latch/lean.json' with { type: 'json' };
import tetanes from '../../Lemurs/NES/Instruments/Latch/tetanes.json' with { type: 'json' };

const route = '/guide/nes-measurements/';

test('guide serves the original Latch build and native emulator frame', async ({ page }) => {
  await page.goto('/guide/');
  await page.getByRole('link', { name: /Measure the NES video latch/ }).click();
  await expect(page).toHaveURL(new RegExp(route + '$'));
  const dimensions = await page.locator('figure img').evaluate(async (img: HTMLImageElement) => {
    await img.decode();
    return [img.naturalWidth, img.naturalHeight, img.width, img.height];
  });
  expect([[256, 240, 256, 240], [256, 240, 512, 480]]).toContainEqual(dimensions);
  const frame = await page.request.get(route + 'screen.webp');
  expect((await frame.body()).equals(await readFile('../Lemurs/NES/Instruments/Latch/screen.webp'))).toBe(true);

  const pending = page.waitForEvent('download');
  await page.getByRole('link', { name: 'Download latch.nes' }).click();
  const download = await pending;
  expect(download.suggestedFilename()).toBe('latch.nes');
  const rom = await readFile(await download.path());
  expect(rom.length).toBe(40976);
  expect(createHash('sha256').update(rom).digest('hex')).toBe(lean.sha256);
  expect(lean.sha256).toBe(tetanes.sha256);
});

test('record a synthetic run and open it offline', async ({ page, context }) => {
  await page.goto(route + '#record');
  await context.setOffline(true);
  const requests: string[] = [];
  page.on('request', request => requests.push(request.url()));
  const form = page.locator('#latch');
  await form.getByLabel('Model or emulator version').fill('Test bench');
  await form.getByLabel('Launch').selectOption('menu');
  await form.getByLabel('Cartridge or loader').fill('Test loader');
  const save = form.getByRole('button', { name: 'Download JSON' });
  await save.click();
  await expect(form.getByLabel('BOOT')).toBeFocused();

  for (const [name, value] of Object.entries(tetanes.readings)) {
    const field = form.getByLabel(name, { exact: true });
    if (name === 'PLP' || name === 'RTI') await field.fill(value);
    else await field.selectOption(value);
  }
  const result = form.getByRole('status');
  await expect(result).toHaveText('Differs from Lean at POST, LATE, CROSS. Matches TetaNES.');
  await form.getByLabel('RTI').fill('GG');
  await save.click();
  await expect(form.getByLabel('RTI')).toBeFocused();
  await expect(result).toHaveText('7 of 8 readings entered.');
  await form.getByLabel('RTI').fill('a0');
  const pending = page.waitForEvent('download');
  await save.click();
  const download = await pending;
  const path = await download.path();
  const saved = JSON.parse(await readFile(path, 'utf8'));
  expect(saved).toEqual({
    ...tetanes,
    profile: {
      kind: 'hardware', model: 'Test bench', loader: 'Test loader', start: 'menu',
      cpu: 'unknown', ppu: 'unknown', phase: 'unknown', warmupSeconds: null,
    },
    readings: { ...tetanes.readings, RTI: 'A0' },
  });

  await form.getByLabel('Launch').selectOption('power');
  await form.getByLabel('RTI').fill('34');
  const chooser = page.waitForEvent('filechooser');
  await form.getByRole('button', { name: 'Open saved JSON' }).click();
  await (await chooser).setFiles(path);
  await expect(form.getByLabel('Launch')).toHaveValue('menu');
  await expect(form.getByLabel('RTI')).toHaveValue('A0');
  await expect(result).toContainText('Differs from TetaNES at RTI.');
  expect(requests).toEqual([]);
  await expect(page).toHaveURL(new RegExp(route + '#record$'));
});

test('reject a different cartridge, partial readings and unexpected fields without replacing a run', async ({ page }) => {
  await page.goto(route);
  const open = async (data: string) => page.locator('#file').setInputFiles({
    name: 'run.json', mimeType: 'application/json', buffer: Buffer.from(data),
  });
  await open(JSON.stringify(lean));
  await expect(page.getByLabel('Model or emulator version')).toHaveValue(lean.profile.model);
  await expect(page.locator('#comparison')).toContainText('Matches Lean.');
  for (const [value, problem] of [
    [{ ...tetanes, sha256: '0'.repeat(64) }, 'sha256'],
    [{ ...tetanes, readings: { ...tetanes.readings, PRE: 'FF' } }, 'readings.PRE'],
    [{ ...tetanes, readings: { BOOT: '00', PRE: '00' } }, 'readings.POST'],
    [{ ...tetanes, profile: { ...tetanes.profile, warmupSeconds: -1 } }, 'profile.warmupSeconds'],
    [{ ...tetanes, profile: { ...tetanes.profile, loader: ' ' } }, 'profile.loader'],
    [{ ...tetanes, extra: true }, 'record'],
  ] as const) {
    await open(JSON.stringify(value));
    await expect(page.getByRole('alert')).toContainText('Check ' + problem + '.');
    await expect(page.getByLabel('Model or emulator version')).toHaveValue(lean.profile.model);
  }
  const json = JSON.stringify(lean);
  await open(json.replace('"BOOT":', '"BOOT":"00","BOOT":'));
  await expect(page.getByRole('alert')).toContainText('unique keys');
  await open(json.replace('"warmupSeconds":0', '"warmupSeconds":1.0000000000000001'));
  await expect(page.getByRole('alert')).toContainText('whole seconds');
  await open('{');
  await expect(page.getByRole('alert')).toContainText('Could not read');
  await open(' '.repeat(16 * 1024 + 1));
  await expect(page.getByRole('alert')).toContainText('16 KiB');
  for (const width of [320, 390, 821, 1180, 1280]) {
    await page.setViewportSize({ width, height: 880 });
    const displayed = await page.locator('figure img').evaluate((img: HTMLImageElement) => img.width);
    expect([256, 512]).toContain(displayed);
    expect(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth), String(width)).toBe(0);
  }
});

test('read the reference runs and verify the cartridge without JavaScript', async ({ browser, baseURL }) => {
  const page = await browser.newPage({ baseURL, javaScriptEnabled: false });
  await page.goto(route);
  await expect(page.getByRole('link', { name: 'Download latch.nes' })).toBeVisible();
  await page.getByText('Verify the cartridge').click();
  await expect(page.getByText(lean.sha256)).toBeVisible();
  await expect(page.getByLabel('Launch')).toBeDisabled();
  const row = page.getByRole('row').filter({ hasText: 'CROSS' });
  await expect(row.getByRole('cell').nth(1)).toHaveText('10');
  await expect(row.getByRole('cell').nth(2)).toHaveText('00');
  await page.close();
});

test('require whole warm-up seconds before converting either input or JSON', async ({ page }) => {
  await page.goto(route);
  const open = (json: string) => page.locator('#file').setInputFiles({
    name: 'run.json', mimeType: 'application/json', buffer: Buffer.from(json),
  });
  const json = JSON.stringify(lean);
  await open(json);
  const seconds = page.getByLabel('Warm-up (seconds)');
  await expect(seconds).toHaveValue('0');
  const save = page.getByRole('button', { name: 'Download JSON' });
  const alert = page.getByRole('alert');
  for (const raw of ['1.0000000000000001', '1e-500', '2147483648', '9007199254740993']) {
    await seconds.fill(raw);
    await save.click();
    await expect(seconds).toBeFocused();
    await expect(alert).toContainText('whole seconds');
    await seconds.fill('12');
    await open(json.replace('"warmupSeconds":0', '"warmupSeconds":' + raw));
    await expect(alert).toContainText(/whole seconds|profile.warmupSeconds/);
    await expect(seconds).toHaveValue('12');
  }
  await open('\uFEFF' + json);
  await expect(alert).toContainText('Could not read');
  await expect(seconds).toHaveValue('12');

  await seconds.fill('2147483647');
  const download = page.waitForEvent('download');
  await save.click();
  const saved = JSON.parse(await readFile(await (await download).path(), 'utf8'));
  expect(saved.profile.warmupSeconds).toBe(2147483647);
});
