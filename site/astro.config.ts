import { defineConfig } from 'astro/config';
import registry from './src/generated/registry.json';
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
    '.', '../benchmarks/nesemu', '../Lemurs/NES/Instruments/Latch',
    ...Object.values(registry.platforms).flatMap(p => [
      ...('site' in p ? ['../' + p.directory + '/articles', '../' + p.directory + '/Hardware.astro'] : []),
      ...Object.values(p.games).map(g => '../' + g.directory),
    ]),
  ] } } },
  devToolbar: { enabled: false },
  build: { inlineStylesheets: 'never' },
});
