import { defineConfig } from 'astro/config';

export default defineConfig({
  site: 'https://lemurs.alkem.dev',
  output: 'static',
  image: { service: { entrypoint: 'astro/assets/services/sharp', config: { webp: { smartSubsample: true } } } },
  trailingSlash: 'always',
  vite: { server: { fs: { allow: ['.', '../Lemurs/NES/Games/Switchback', '../Lemurs/NES/Instruments/Latch'] } } },
  devToolbar: { enabled: false },
  build: { inlineStylesheets: 'never' },
});
