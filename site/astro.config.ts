import { defineConfig } from 'astro/config';
import { globSync } from 'node:fs';
import { dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { writeDebuggerBuild } from './scripts/debugger-build';
import { checkOutput } from './scripts/public-output';

export default defineConfig({
  site: 'https://lemurs.alkem.dev',
  output: 'static',
  integrations: [{
    name: 'lemurs-public-output',
    hooks: {
      'astro:build:done': ({ dir }) => {
        const root = fileURLToPath(dir);
        checkOutput(root);
        writeDebuggerBuild(root);
      },
    },
  }],
  image: { service: { entrypoint: 'astro/assets/services/sharp', config: { webp: { smartSubsample: true } } } },
  trailingSlash: 'always',
  vite: { server: { fs: { allow: [
    '.', '../benchmarks/nesemu', '../Lemurs/NES/Games/Switchback', '../Lemurs/NES/Instruments/Latch',
    ...globSync('../Lemurs/*/Games/*/overview.json').map(file => dirname(file)),
  ] } } },
  devToolbar: { enabled: false },
  build: { inlineStylesheets: 'never' },
});
