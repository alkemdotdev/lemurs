import { expect, test } from '@playwright/test';

for (const width of [320, 1110]) {
  test(`Kung Fu fight assumptions at ${width} pixels without scripts`, async ({browser}) => {
    const page = await browser.newPage({javaScriptEnabled:false,viewport:{width,height:900}});
    try {
      await page.goto('/nes/games/kungfu/articles/limits/');
      const selector = page.getByRole('group', {name:'Required fight sequences'});
      const output = selector.locator('.result:visible');
      await expect(output).toContainText('12,468 frames');
      for (const [label, cost, gap] of [
        ['Free passage', '12,418', '220'], ['Wizard only', '12,451', '187'],
        ['Mr. X only', '12,435', '203'], ['Both fights', '12,468', '170'],
      ]) {
        await selector.locator('label').filter({hasText:label}).click();
        await expect(output).toHaveCount(1);
        await expect(output.locator('strong')).toHaveText(cost+' frames');
        await expect(output.locator('dd').last()).toHaveText(gap+' frames');
        expect(await page.evaluate(()=>document.documentElement.scrollWidth-innerWidth)).toBeLessThanOrEqual(1);
      }
      for (const frame of [9860,12933]) {
        const link=page.locator('.duel a[href*="frame='+frame+'#watch"]');
        await expect(link).toHaveCount(1);
      }
      await page.locator('summary').filter({hasText:'two-fight'}).click();
      await expect(page.locator('details pre code')).toContainText('12468 ≤ elapsed');
      for(const link of await page.locator('main a[href*="/Route/"]').all()) {
        const href=await link.getAttribute('href');
        const response=await page.request.get(href!);
        expect(response.status(),href!).toBe(200);
        expect(await response.text()).toContain('id="'+href!.split('#')[1]+'"');
      }
    } finally { await page.close(); }
  });
}
