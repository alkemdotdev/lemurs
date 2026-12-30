import { defineConfig } from 'astro/config';

export default defineConfig({
  site: 'https://lemurs.alkem.dev',
  output: 'static',
  trailingSlash: 'always',
  vite: { server: { fs: { allow: ['.', '../Lemurs/NES/Games/Switchback'] } } },
  devToolbar: { enabled: false },
  build: { inlineStylesheets: 'never' },
});
