import { expect, test } from '@playwright/test';

test.beforeEach(async ({ page }) => {
  await page.goto('/docs/nes/');
  await expect(page.locator('#nes-debugger')).toHaveAttribute('data-frame', '8');
  await page.locator('#nes-memory').click();
});

test('RAM watches track the demo and pause on one address at a time', async ({ page }) => {
  const panel = page.locator('#nes-ram');
  const address = panel.getByLabel('Address', { exact: true });
  await address.fill('$0800');
  await address.press('Enter');
  await expect(panel.getByRole('alert').filter({ hasText: 'hex address' })).toBeVisible();
  await expect(panel.getByRole('checkbox')).toHaveCount(0);

  await address.fill('0x07ff');
  await address.press('Enter');
  await expect(panel.getByRole('button', { name: /\$07FF \$/ })).toHaveAttribute('aria-pressed', 'true');
  const last = panel.getByLabel('Pause on change at $07FF');
  await last.check();
  await panel.getByRole('button', { name: 'Watch $0000' }).click();
  const name = panel.getByLabel('Name for $0000');
  await name.fill('Clock');
  const counter = panel.locator('.ram-watch').filter({ has: page.getByLabel('Name for $0000') });
  const value = counter.locator('code');
  const initial = Number((await value.innerText()).split(' · ')[1]);
  await panel.getByLabel('Pause on change at $0000').check();
  await expect(last).not.toBeChecked();
  await page.locator('#nes-play').click();
  await expect(page.locator('#nes-reason')).toContainText('RAM changed at $0000');
  await expect(value).toContainText(' · ' + (initial + 1));
  await expect(name).toHaveValue('Clock');
  await panel.getByRole('button', { name: 'Remove watch $0000' }).click();
  await expect(name).toHaveCount(0);
  await expect(panel.getByRole('checkbox')).toHaveCount(1);
  expect(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth)).toBeLessThanOrEqual(1);
});

test('RAM filters use a frozen snapshot and narrow only the previous matches', async ({ page }) => {
  const panel = page.locator('#nes-ram');
  const click = (name: string) => panel.getByRole('button', { name, exact: true }).click();
  const matches = panel.getByRole('status');
  const filter = panel.getByLabel('RAM filter');
  await click('New search');
  await click('Next');
  await expect(matches).toHaveText('6–10 of 2,048');
  await click('Previous');
  await filter.selectOption('Exact value');
  const byte = panel.getByLabel('Exact byte');
  await byte.fill('256');
  await click('Filter');
  await expect(panel.getByRole('alert').filter({ hasText: '0–255' })).toBeVisible();
  await expect(matches).toHaveText('1–5 of 2,048');
  await byte.fill('$78');
  await click('Filter');
  const ship = panel.getByRole('button', { name: 'Watch $0001' });
  await expect(ship).toBeVisible();
  await page.locator('#nes-next').click();
  await expect(page.locator('#nes-debugger')).toHaveAttribute('data-frame', '9');
  await filter.selectOption('Unchanged');
  await click('Filter');
  await expect(ship).toBeVisible();
  await filter.selectOption('Changed');
  await click('Filter');
  await expect(matches).toHaveText('No matches');

  await click('New search');
  await page.locator('#nes-next').click();
  await expect(page.locator('#nes-debugger')).toHaveAttribute('data-frame', '10');
  await filter.selectOption('Increased');
  await click('Filter');
  await expect(matches).toHaveText('1–1 of 1');
  const counter = panel.getByRole('button', { name: 'Watch $0000' });
  await expect(counter).toBeVisible();
  await page.locator('#nes-previous').click();
  await expect(page.locator('#nes-debugger')).toHaveAttribute('data-frame', '9');
  await filter.selectOption('Decreased');
  await click('Filter');
  await expect(counter).toBeVisible();
});

test('a single press updates live RAM without moving the saved reference', async ({ page }) => {
  const panel = page.locator('#nes-ram');
  const ship = panel.getByRole('row').filter({ hasText: '$0001' });
  const apply = panel.getByRole('button', { name: 'Filter', exact: true });
  await panel.getByLabel('RAM filter').selectOption('Exact value');
  await panel.getByLabel('Exact byte').fill('120');
  await apply.click();
  await page.locator('#nes-screen').focus();
  await page.keyboard.down('ArrowRight');
  await page.locator('#nes-next').click();
  await expect(page.locator('#nes-debugger')).toHaveAttribute('data-frame', '9');
  await page.keyboard.up('ArrowRight');
  await expect(ship.getByRole('cell')).toHaveText(['$0001', '$78', '$78', '$79', '+']);
  await panel.getByLabel('RAM filter').selectOption('Changed');
  await apply.click();
  await expect(ship.getByRole('cell')).toHaveText(['$0001', '$78', '$79', '$79', '+']);
  await expect(panel.getByRole('button', { name: 'Watch $0000' })).toHaveCount(0);
});

test('RAM labels distinguish two instruction boundaries inside the same frame', async ({ page }) => {
  const panel = page.locator('#nes-ram');
  await panel.getByRole('button', { name:'Watch $0001' }).click();
  await panel.getByLabel('Pause on change at $0001').check();
  await page.locator('#nes-screen').focus();
  await page.keyboard.down('ArrowRight');
  await page.locator('#nes-next').click();
  await page.keyboard.up('ArrowRight');
  await expect(page.locator('#nes-reason')).toContainText('RAM changed at $0001');
  await expect(page.locator('#nes-debugger')).toHaveAttribute('data-frame','8');
  await expect(page.locator('#nes-clock')).toHaveText('236,024 CPU cycles');
  await panel.getByRole('button', { name:'Filter', exact:true }).click();
  const times = panel.locator('[data-baseline]');
  await expect(times).toContainText('Before · frame 8 at 235,745 CPU cycles');
  await expect(times).toContainText('Saved · frame 8 at 236,024 CPU cycles');
  const ship = panel.getByRole('row').filter({ hasText:'$0001' });
  await expect(ship.getByRole('cell')).toHaveText(['$0001','$78','$79','$79','✓']);
  await page.locator('#nes-step').click();
  await expect(page.locator('#nes-clock')).not.toHaveText('236,024 CPU cycles');
  const clock = await page.locator('#nes-clock').textContent();
  await expect(times).toContainText('Saved · frame 8 at 236,024 CPU cycles');
  await expect(times).toContainText('Live · frame 8 at ' + clock);
});

test('a focused frame field follows the breakpoint after tabbing away', async ({ page }) => {
  await page.locator('#nes-reset').click();
  await expect(page.locator('#nes-frame')).toHaveValue('0');
  const panel = page.locator('#nes-ram');
  await panel.getByRole('button', {name:'Watch $0001'}).click();
  await panel.getByLabel('Pause on change at $0001').check();
  await page.locator('#nes-speed').selectOption('0.125');
  const field = page.locator('#nes-frame');
  await page.locator('#nes-play').click();
  await field.focus();
  await expect(page.locator('#nes-reason')).toContainText('RAM changed at $0001');
  await expect(page.locator('#nes-scrub')).toHaveValue('2');
  await expect(field).toBeFocused();
  await field.press('Tab');
  await expect(field).toHaveValue('2');
  await expect(page.locator('#nes-clock')).toHaveText('73,388 CPU cycles');
});

test('adding a watch leaves the controller ready for the demo instructions', async ({ page }) => {
  const panel = page.locator('#nes-ram');
  await panel.getByLabel('Address', {exact:true}).fill('$0001');
  await panel.getByRole('button', {name:'Watch', exact:true}).click();
  await page.keyboard.down('ArrowRight');
  await page.locator('#nes-next').click();
  await page.keyboard.up('ArrowRight');
  await expect(panel.locator('.ram-watch code')).toHaveText('$79 · 121');
  const name = panel.getByLabel('Name for $0001');
  await name.fill('Ship X');
  await name.press('Enter');
  await expect(page.locator('#nes-screen')).toBeFocused();
  await page.keyboard.down('ArrowRight');
  await page.keyboard.press('.');
  await page.keyboard.up('ArrowRight');
  await expect(panel.locator('.ram-watch code')).toHaveText('$7A · 122');
});
