import { defineConfig, devices } from '@playwright/test';

const origin = process.env.LEMURS_TEST_ORIGIN;
const port = process.env.LEMURS_TEST_PORT || '4321';

export default defineConfig({
  testDir: './tests',
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  retries: process.env.CI ? 1 : 0,
  reporter: process.env.CI ? 'github' : 'list',
  use: { baseURL: origin || `http://127.0.0.1:${port}`, trace: 'retain-on-failure' },
  projects: [
    { name: 'desktop', use: { ...devices['Desktop Chrome'] } },
    { name: 'mobile', testMatch: ['**/nes*.spec.ts', '**/smb1/overview.spec.ts', '**/interactions.spec.ts', '**/lean-docs.spec.ts', '**/cli-docs.spec.ts', '**/rust-api.spec.ts'], use: { ...devices['iPhone 13'], defaultBrowserType: 'chromium' } },
  ],
  // Serve the already-built output in the foreground, so Playwright owns its lifetime.
  webServer: origin ? undefined : {
    command: `npm run serve -- --host 127.0.0.1 --port ${port} --ignore-lock`,
    url: `http://127.0.0.1:${port}/`,
    reuseExistingServer: false,
  },
});
