import { defineConfig } from 'astro/config';
import { fileURLToPath } from 'node:url';
import { checkOutput } from './scripts/public-output';

export default defineConfig({
  site: 'https://lemurs.alkem.dev',
  output: 'static',
  integrations: [{
    name: 'lemurs-public-output',
    hooks: { 'astro:build:done': ({ dir }) => checkOutput(fileURLToPath(dir)) },
  }],
  image: { service: { entrypoint: 'astro/assets/services/sharp', config: { webp: { smartSubsample: true } } } },
  trailingSlash: 'always',
  vite: { server: { fs: { allow: ['.', '../Lemurs/NES/Games/Switchback', '../Lemurs/NES/Games/SMB1', '../Lemurs/NES/Instruments/Latch'] } } },
  devToolbar: { enabled: false },
  build: { inlineStylesheets: 'never' },
});
