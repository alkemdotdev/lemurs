import { expect, test, type Page } from '@playwright/test';

const home = '/nes/games/smb1/';
const header = `version 3
emuVersion 20700
romFilename synthetic
romChecksum base64:jjYwGG411HcjG/j9UOVM3Q==
guid 00000000-0000-4000-8000-000000000001
port0 1
port1 1
port2 0
`;
const neutral = '|0|........|........||\n';
const both = '|0|R......A|....T.B.||\n';
const tape = header + neutral + both + neutral.repeat(100) + '|0|........|.......A||\n';
const source = 'https://gist.githubusercontent.com/**';

async function openFile(page: Page, content: string) {
  await page.locator('[data-file]').setInputFiles({
    name:'synthetic.fm2', mimeType:'application/octet-stream', buffer:Buffer.from(content),
  });
}

test('a changed recording never receives the published score and local input stays local', async ({ page }) => {
  await page.route(source, route => route.fulfill({body:tape, headers:{'Access-Control-Allow-Origin':'*'}}));
  await page.goto(home);
  await page.getByRole('link',{name:'Watch a replay'}).click();
  await expect(page.locator('[data-error]')).toContainText('SHA-256');
  await expect(page.locator('[data-play]')).toBeDisabled();
  const sent: string[] = [];
  page.on('request', r => { if (r.method() !== 'GET' || !new URL(r.url()).pathname.startsWith('/_astro/')) sent.push(r.url()); });
  await openFile(page,tape);
  const pads = page.locator('[data-held]');
  await expect(pads).toHaveText(['No buttons held','No buttons held']);
  await expect(page.locator('[data-link]')).toBeHidden();
  await expect(page.locator('[data-jump=victory]')).toBeHidden();
  await page.getByRole('button',{name:'First P2 input'}).click();
  await expect(pads).toHaveText(['A + Right','B + Start']);
  await expect(page.locator('.port .held')).toHaveCount(4);
  const row = page.getByLabel('Go to frame');
  await expect(row).toHaveValue('2');
  await page.getByRole('button',{name:'Next frame'}).click();
  await expect(pads).toHaveText(['No buttons held','No buttons held']);
  await page.getByRole('button',{name:'Previous frame'}).click();
  await expect(pads).toHaveText(['A + Right','B + Start']);
  await page.getByRole('slider').press('End');
  await expect(row).toHaveValue('103');
  await expect(pads).toHaveText(['No buttons held','A']);
  await page.getByRole('button',{name:'Play',exact:true}).click();
  await expect.poll(async () => Number(await row.inputValue())).toBeLessThan(103);
  await page.getByRole('button',{name:'Pause'}).click();
  await page.getByRole('button',{name:'Restart'}).click();
  await expect(row).toHaveValue('1');
  await openFile(page,tape.replace('jjYw','AAAA'));
  await expect(page.locator('[data-error]')).toContainText('different cartridge');
  await expect(row).toHaveValue('1');
  expect(sent).toEqual([]);
});

test('a local movie supersedes a slow remote load and can use an empty second port', async ({ page }) => {
  let done!: () => void;
  const held = new Promise<void>(resolve => { done=resolve; });
  await page.route(source, async route => {
    await held;
    await route.fulfill({ body:tape, headers:{'Access-Control-Allow-Origin':'*'} });
  });
  const request = page.waitForRequest(source);
  await page.goto(home+'replay/',{waitUntil:'domcontentloaded'});
  await request;
  await openFile(page,header.replace('port1 1','port1 0')+'|0|........|||\n'.repeat(67117));
  await expect(page.locator('[data-held]')).toHaveText(['No buttons held','Disconnected']);
  done();
  await expect(page.locator('[data-jump=second]')).toBeHidden();
  const row = page.getByLabel('Go to frame');
  await row.fill('67116');
  await row.press('Enter');
  await page.getByRole('button',{name:'Next frame'}).click();
  await expect(row).toHaveValue('67117');
  await expect(page.locator('[data-error]')).toBeHidden();
  expect(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth)).toBeLessThanOrEqual(0);
});
