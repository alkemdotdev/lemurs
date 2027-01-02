import { expect, test } from '@playwright/test';

test('align the jumps at the kick, then scrub through landing in both directions', async ({ page }) => {
  await page.goto('/blog/kung-fu-jump/');
  const jumps = page.getByRole('figure', { name: /Compare the two jumps/ });
  const slider = jumps.getByRole('slider', { name: 'Elapsed frames' });
  const frames = jumps.getByRole('link');
  const heights = jumps.getByText(/^[0-9]+ px high$/).filter({ visible: true });
  await expect(heights).toHaveText(['27 px high', '15 px high']);
  await expect(frames).toHaveText([/7,277/, /12,971/]);
  await jumps.getByRole('button', { name: 'From the kick' }).click();
  await expect(slider).toHaveAttribute('aria-valuetext', '2 frames after the kick');
  await expect(frames).toHaveText([/7,277/, /12,961/]);
  await expect(heights).toHaveText(['27 px high', '27 px high']);
  await slider.press('End');
  await expect(jumps.getByRole('button', { name: 'Next frame' })).toBeDisabled();
  await expect(jumps.getByRole('img', { name: /on the floor/ })).toHaveCount(2);
  await jumps.getByRole('button', { name: 'Previous frame' }).click();
  await slider.press('ArrowLeft');
  await expect(jumps.getByRole('status')).toHaveText('17 frames after the kick');
  await expect(heights).toHaveText(['0 px high', '0 px high']);
  await expect(jumps.getByRole('img', { name: /in the air/ })).toHaveCount(2);
  await slider.press('ArrowLeft');
  await expect(heights).toHaveText(['3 px high', '3 px high']);
  await slider.press('Home');
  await expect(jumps.getByRole('button', { name: 'Previous frame' })).toBeDisabled();
  await jumps.getByRole('button', { name: 'From takeoff' }).click();
  await expect(slider).toHaveValue('23');
});

test('the spacing calculator distinguishes byte wrap, facing and boss reach', async ({ page }) => {
  await page.goto('/blog/kung-fu-spacing/');
  const lab = page.getByRole('figure', { name: /walking test/ });
  const bytes = lab.getByRole('row', { name: /^Stored/ }).getByRole('cell');
  const status = lab.getByRole('status');
  await expect(bytes).toHaveText(['01', 'FF', '511']);
  await lab.getByRole('combobox', { name: 'Side' }).selectOption('Left');
  await expect(bytes).toHaveText(['00', 'FF', '255']);
  await lab.getByRole('button', { name: '8 px', exact: true }).click();
  await expect(status).toContainText('Right clear');
  await lab.getByRole('combobox', { name: 'Saved step' }).selectOption('Left');
  await expect(status).toContainText('Left blocked');
  await lab.getByRole('slider', { name: /Gap/ }).press('ArrowRight');
  await expect(status).toContainText('Left clear');
  await lab.getByRole('combobox', { name: 'Opponent' }).selectOption({ label: 'Mr. X' });
  await lab.getByRole('button', { name: '18 px' }).click();
  await expect(status).toContainText('Left blocked');
  await lab.getByRole('slider', { name: /Gap/ }).press('ArrowRight');
  await expect(status).toContainText('Left clear');
});

test('the first B alone opens the missed kick at the selected frame', async ({ page }) => {
  await page.goto('/blog/kung-fu-inputs/');
  const trio = page.getByRole('group', { name: /three timings/ });
  const health = trio.locator('.health:visible');
  await expect(health).toHaveText(['KO', '24 HP', 'KO']);
  await trio.getByText('Frame 12,959').click();
  await expect(health).toHaveText(['24 HP', '24 HP', '24 HP']);
  await trio.getByRole('radio', { name: 'Frame 12,959' }).press('ArrowRight');
  await expect(health).toHaveText(['KO', '24 HP', 'KO']);
  await trio.getByRole('link', { name: /first frame only.*12,961/ }).click();
  await expect(page.locator('#watch')).toHaveAttribute('data-scene', 'final');
  await expect(page.locator('#watch')).toHaveAttribute('data-frame', '12961');
  await expect(page.locator('#watch .boss')).toHaveText(['KO', '24 HP']);
});

test.describe('Kung Fu without JavaScript', () => {
  test.use({ javaScriptEnabled: false });

  test('the jump stills and spacing example survive without their sliders', async ({ page }) => {
    await page.goto('/blog/kung-fu-jump/');
    const jumps = page.getByRole('figure', { name: /Compare the two jumps/ });
    await expect(jumps.getByRole('slider')).toHaveCount(0);
    await expect(jumps.getByRole('link')).toHaveText([/7,277/, /12,971/]);
    await page.goto('/blog/kung-fu-spacing/');
    const lab = page.getByRole('figure', { name: /walking test/ });
    await expect(lab.getByRole('slider')).toHaveCount(0);
    await expect(lab).toContainText('Boomerang thrower 256 px to the right', { useInnerText: true });
    await expect(lab.getByRole('status')).toContainText('511');
  });

  test('the floor loads 500 frames later after floor 2 than after floor 3', async ({ page }) => {
    await page.goto('/blog/kung-fu-boot/');
    const exit = page.getByRole('group', { name: /50 frames after/ }).getByRole('figure');
    await expect(exit.locator('dd')).toHaveText(['Floor 3', 'Floor 2']);
    await expect(exit).toContainText('523 frames later');
    await page.getByRole('radio', { name: 'After floor 2' }).press('ArrowRight');
    await expect(exit.locator('dd')).toHaveText(['Floor 4', 'Floor 4']);
    await expect(exit).toContainText('loads 23 frames later');
    await expect(page.getByRole('radio', { name: 'Play', exact: true })).toBeChecked();
    await expect(page.locator('pre:visible')).toContainText('def advanceFloor');
  });

  test('the gold width matches the native enemy bar crop from kick to redraw', async ({ page }) => {
    await page.goto('/blog/kung-fu-display/');
    const strip = page.getByRole('group', { name: /Follow the kick/ });
    await strip.getByText('Kick', { exact: true }).click();
    for (const [index, gold] of [25, 24, 24, 24, 24, 0].entries()) {
      if (index) await strip.getByRole('radio', { checked: true }).press('ArrowRight');
      await expect(strip.getByRole('figure')).toContainText(`Gold width · ${gold} px`);
      const bar = strip.locator('figcaption:visible img');
      await bar.scrollIntoViewIfNeeded();
      // Sample the actual sheet offset and scale applied by the page, using the Pixellate palette.
      const pixels = await bar.evaluate(async (image: HTMLImageElement) => {
        await image.decode();
        const sheet = image.getBoundingClientRect();
        const crop = image.parentElement!.getBoundingClientRect();
        const scale = sheet.width / image.naturalWidth;
        const ctx = document.createElement('canvas').getContext('2d')!;
        ctx.drawImage(image, (crop.x - sheet.x) / scale, (crop.y - sheet.y) / scale, 48, 8, 0, 0, 48, 8);
        return Array.from(ctx.getImageData(0, 0, 48, 8).data);
      });
      const row = Array.from({ length: 48 }, (_, x) => x < gold ? [237, 152, 31, 255] : [140, 137, 255, 255]);
      expect(pixels, `frame ${12961 + index}`).toEqual(Array(8).fill(row).flat(2));
    }
    await page.getByText(/Check the five updates/).click();
    await expect(page.locator('pre:visible')).toContainText('theorem mrX');
  });

  test('slot 3 refills while slot 2 stays free', async ({ page }) => {
    await page.goto('/blog/kung-fu-spawns/');
    await page.getByText('Fall', { exact: true }).click();
    await expect(page.getByRole('row', { name: /Falling.*215 px/ })).toHaveCount(2);
    await page.getByRole('radio', { name: 'Fall' }).press('ArrowRight');
    const slots = page.getByRole('table', { name: /6,664/ });
    await expect(slots.getByRole('row', { name: /2 Free/ })).toBeVisible();
    await expect(slots.getByRole('row', { name: /3 New 1,132 px 135 px/ })).toBeVisible();
    await expect(page.getByText('Wave · 3 fighters waiting')).toBeVisible();
  });

  test('the knife guide can be hidden on the miss and restored on the hit', async ({ page }) => {
    await page.goto('/blog/kung-fu-knife/');
    const scene = page.getByRole('group', { name: /knife catches/ });
    await scene.getByText('Miss', { exact: true }).click();
    await scene.getByRole('checkbox', { name: 'Show guide' }).uncheck();
    await expect(scene.locator('.guide:visible')).toHaveCount(0);
    await scene.getByRole('radio', { name: 'Miss' }).press('ArrowRight');
    await expect(scene.locator('.guide:visible')).toHaveCount(1);
    await expect(scene.getByRole('figure')).toContainText('1 health point');
    await expect(scene.getByRole('link')).toHaveAttribute('href', /scene=full&frame=7356#watch$/);
    await expect(page.getByRole('img', { name: /Both cover 132 px/ })).toBeVisible();
  });

  test('the red bar lags behind both hits from the Giant', async ({ page }) => {
    await page.goto('/blog/kung-fu-bosses/');
    const hits = page.getByRole('group', { name: /red bar/ });
    const values = hits.getByRole('figure').locator('dd');
    await expect(values).toHaveText(['25 HP', '47 px']);
    for (const [frame, hp, red] of [['7,313', '25', '26'], ['7,315', '13', '26'], ['7,316', '13', '14']]) {
      await hits.getByText(frame, { exact: true }).click();
      await expect(values).toHaveText([hp + ' HP', red + ' px']);
    }
  });

  test('the carry awards a life before the screen skips 50,000', async ({ page }) => {
    await page.goto('/blog/kung-fu-score/');
    await page.getByRole('radio', { name: 'Reserve appears' }).press('ArrowRight');
    await expect(page.getByRole('figure')).toContainText('49,920 points to 50,080 points');
    const digit = page.getByRole('radio', { name: 'Ten-thousands at $0532' });
    await expect(digit).toHaveAccessibleDescription(/4 \+ 0 \+ 1 = 5/);
    await digit.press('ArrowRight');
    await expect(page.locator('.result:visible')).toContainText('9 + 0 + 1 = 10');
    await expect(page.locator('pre:visible')).toContainText('theorem first_award (score : Nat) (low : score < 100000)');
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(page.viewportSize()!.width);
  });

  test('a tighter deadline admits the later stair window after four misses', async ({ page }) => {
    await page.goto('/blog/kung-fu-stairs/');
    const forecast = page.getByRole('group', { name: /Finish before/ });
    const early = forecast.getByRole('row', { name: /7,486–7,489/ });
    await expect(early).toContainText('Pass');
    await forecast.getByRole('radio', { name: '3:30.000' }).press('ArrowRight');
    await expect(early).toContainText('Miss');
    await expect(forecast.getByRole('row', { name: /7,490–7,496 frame 8,411 3:29.738 Pass/ })).toBeVisible();
  });
});
