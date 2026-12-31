import { createHash } from 'node:crypto';
import { expect, test, type Page } from '@playwright/test';
import { demo } from '../src/scripts/nes/demo';

async function ready(page: Page) {
  await page.goto('/docs/nes/');
  await expect(page.locator('#nes-debugger')).toHaveAttribute('data-frame', '8');
}

function rom() {
  const bytes = Buffer.from(demo());
  // Change a tile so the file digest differs from the bundled cartridge.
  bytes[bytes.length - 1] ^= 1;
  return bytes;
}

async function select(page: Page, buffer: Buffer) {
  const chooser = page.waitForEvent('filechooser');
  await page.getByRole('button', { name: 'Open ROM' }).click();
  await (await chooser).setFiles({ name: 'synthetic.nes', mimeType: 'application/octet-stream', buffer });
}

test('open a local ROM, reuse after refresh, then forget without saving it again', async ({ page }) => {
  const bytes = rom();
  const digest = createHash('sha256').update(bytes).digest('hex');
  // A new emulator worker can request its public script and WASM again.
  const requests: string[] = [];
  page.on('request', request => requests.push(request.method() + ' ' + request.url()));
  await ready(page);
  const initial = new Set(requests.filter(request => request.startsWith('GET ')));
  requests.length = 0;
  const remember = page.getByLabel('Remember on this device');
  const saved = page.getByRole('button', { name: /Open saved/ });
  const forget = page.getByRole('button', { name: 'Forget' });
  await expect(remember).toBeChecked();
  await expect(saved).toBeHidden();

  await remember.uncheck();
  await select(page, bytes);
  await expect(page.locator('.nes-picker [role=status]')).toContainText('not saved');
  await expect(saved).toBeHidden();
  await remember.check();

  await select(page, bytes);
  await expect(page.locator('#nes-digest')).toContainText(digest);
  await expect(saved).toContainText(digest.slice(0, 8));
  expect(requests.filter(request => !initial.has(request))).toEqual([]);

  await page.reload();
  await expect(page.locator('#nes-debugger')).toHaveAttribute('data-frame', '8');
  await expect(page.locator('#nes-digest')).not.toContainText(digest);
  await saved.click();
  await expect(page.locator('#nes-digest')).toContainText(digest);
  await forget.click();
  await expect(forget).toBeHidden();
  await expect(remember).not.toBeChecked();
  await expect(page.locator('#nes-digest')).toContainText(digest);

  await select(page, bytes);
  await expect(page.locator('.nes-picker [role=status]')).toContainText('not saved');
  await page.reload();
  await expect(page.getByRole('button', { name: 'Open ROM' })).toBeEnabled();
  await expect(saved).toBeHidden();
});

test('a stale tab cannot open or forget another tab’s replacement', async ({ page, context }) => {
  const other = await context.newPage();
  const first = rom(), second = Buffer.from(demo());
  const hash = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');
  const saved = (tab: Page) => tab.getByRole('button', { name: /Open saved/ });
  const forget = other.getByRole('button', { name: 'Forget' });
  await ready(page);
  await select(page, first);
  await expect(saved(page)).toContainText(hash(first).slice(0, 8));
  await ready(other);
  await select(other, second);
  await expect(saved(other)).toContainText(hash(second).slice(0, 8));

  await saved(page).click();
  await expect(page.locator('.nes-picker [role=status]')).toContainText('changed');
  await expect(saved(page)).toContainText(hash(second).slice(0, 8));
  await expect(page.locator('#nes-digest')).toHaveText(hash(first));
  await saved(page).click();
  await expect(page.locator('#nes-digest')).toHaveText(hash(second));

  await select(page, first);
  await expect(saved(page)).toContainText(hash(first).slice(0, 8));
  await forget.click();
  await expect(other.locator('.nes-picker [role=status]')).toContainText('changed');
  await expect(saved(other)).toContainText(hash(first).slice(0, 8));
  await saved(other).click();
  await expect(other.locator('#nes-digest')).toHaveText(hash(first));
  await forget.click();
  await expect(forget).toBeHidden();
  await saved(page).click();
  await expect(saved(page)).toBeHidden();
  await expect(page.locator('.nes-picker [role=status]')).toContainText('No saved ROM');
});

test('a rejected cartridge cannot replace the saved ROM', async ({ page }) => {
  await ready(page);
  const status = page.locator('.nes-picker [role=status]');
  await select(page, rom());
  const saved = page.getByRole('button', { name: /Open saved/ });
  await expect(saved).toBeVisible();
  const label = await saved.innerText();
  await select(page, Buffer.alloc(16));
  await expect(status).toContainText('header');
  await select(page, Buffer.alloc(8 * 1024 * 1024 + 1));
  await expect(status).toContainText('8 MiB');
  // A valid header alone passes the picker, but the core needs both banks.
  await select(page, rom().subarray(0, 16));
  await expect(status).toContainText('Missing cartridge data');
  await page.reload();
  await expect(saved).toHaveText(label);
});

async function damageCopy(page: Page, missingImage = false) {
  await page.evaluate(missingImage => new Promise<void>((resolve, reject) => {
    const open = indexedDB.open('lemurs-nes');
    open.onsuccess = () => {
      const db = open.result;
      const tx = db.transaction('cartridges', 'readwrite');
      const store = tx.objectStore('cartridges');
      const get = store.get('last');
      get.onsuccess = () => {
        const record = get.result;
        if (!(record.image instanceof Blob) || record.image instanceof File) {
          tx.abort();
          return;
        }
        // Keep the visible prefix unchanged to exercise the full digest check.
        const digest = record.digest.slice(0, 8) + '0'.repeat(56);
        store.put(missingImage ? { digest } : { ...record, digest }, 'last');
      };
      tx.oncomplete = () => resolve();
      tx.onabort = () => reject(tx.error);
      db.close();
    };
    open.onerror = () => reject(open.error);
  }), missingImage);
}

test('a damaged copy fails verification and can still be forgotten', async ({ page }) => {
  await ready(page);
  await select(page, rom());
  const saved = page.getByRole('button', { name: /Open saved/ });
  await expect(saved).toBeEnabled();
  await damageCopy(page);
  await saved.click();
  await expect(page.locator('.nes-picker [role=status]')).toContainText('changed');
  await saved.click();
  await expect(page.locator('.nes-picker [role=status]')).toContainText('SHA-256 does not match');
  await page.getByRole('button', { name: 'Forget' }).click();
  await expect(page.getByRole('button', { name: /Open saved/ })).toBeHidden();
});

test('a malformed record can be forgotten without deleting a later valid save', async ({ page, context }) => {
  await ready(page);
  await select(page, rom());
  await expect(page.getByRole('button', { name: /Open saved/ })).toBeEnabled();
  await damageCopy(page, true);
  const other = await context.newPage();
  await ready(other);
  const status = other.locator('.nes-picker [role=status]');
  const forget = other.getByRole('button', { name: 'Forget' });
  await expect(status).toContainText('damaged copy');
  const replacement = Buffer.from(demo());
  await select(page, replacement);
  const digest = createHash('sha256').update(replacement).digest('hex');
  await expect(page.getByRole('button', { name: /Open saved/ })).toContainText(digest.slice(0, 8));
  await forget.click();
  await expect(status).toContainText('changed');
  await damageCopy(other, true);
  await forget.click();
  await expect(status).toContainText('damaged copy');
  await forget.click();
  await expect(forget).toBeHidden();
});

test('a failed transaction leaves the ROM usable for this session', async ({ page }) => {
  await page.addInitScript(() => {
    const put = IDBObjectStore.prototype.put;
    IDBObjectStore.prototype.put = function (...args) {
      const request = put.apply(this, args);
      request.onsuccess = () => this.transaction.abort();
      return request;
    };
  });
  await ready(page);
  const bytes = rom();
  await select(page, bytes);
  await expect(page.locator('.nes-picker [role=status]')).toContainText('could not save');
  await expect(page.locator('#nes-digest')).toContainText(createHash('sha256').update(bytes).digest('hex'));
  await page.reload();
  await expect(page.getByRole('button', { name: 'Open ROM' })).toBeEnabled();
  await expect(page.getByRole('button', { name: /Open saved/ })).toBeHidden();
});

test('storage disabled by browser policy still allows a one-time load', async ({ page }) => {
  await page.addInitScript(() => {
    Object.defineProperty(window, 'indexedDB', {
      get() { throw new DOMException('Blocked', 'SecurityError'); },
    });
  });
  await ready(page);
  const status = page.locator('.nes-picker [role=status]');
  await expect(status).toContainText('could not read', { ignoreCase: true });
  await expect(page.getByLabel('Remember on this device')).toBeDisabled();
  await select(page, rom());
  await expect(status).toContainText('not saved');
  await expect(page.locator('#nes-digest')).toContainText(createHash('sha256').update(rom()).digest('hex'));
});
