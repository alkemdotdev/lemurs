import { execFileSync, spawnSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { readdir, readFile } from 'node:fs/promises';
import { dirname, join, relative, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const site = dirname(dirname(fileURLToPath(import.meta.url)));
const root = dirname(site);
const dist = join(site, 'dist');
const origins = new Set(['https://lemurs.alkem.dev', 'https://lemurs.pages.dev']);
const args = process.argv.slice(2);
const deploy = args.length === 1 && args[0] === '--deploy';
const verify = args.length === 2 && args[0] === '--verify' && origins.has(args[1]);
if (args.length && !deploy && !verify) {
  console.error('Usage: node scripts/release.mjs [--deploy | --verify https://lemurs.alkem.dev | --verify https://lemurs.pages.dev]');
  process.exit(1);
}

function git(...args) {
  return execFileSync('git', args, { cwd: root, encoding: 'utf8' }).trim();
}

async function filesIn(directory) {
  const files = [];
  for (const entry of await readdir(directory, { withFileTypes: true })) {
    const path = join(directory, entry.name);
    if (entry.isDirectory()) files.push(...await filesIn(path));
    else if (entry.isFile()) files.push(path);
    else throw new Error(`Unsupported build entry: ${relative(dist, path)}`);
  }
  return files;
}

function route(path) {
  const segments = path.split(sep).map(encodeURIComponent);
  const index = segments.at(-1) === 'index.html';
  if (index) segments.pop();
  return `/${segments.join('/')}${segments.length && index ? '/' : ''}`;
}

async function checkResponse(origin, path, expected, status) {
  const response = await fetch(new URL(path, origin), { redirect: 'manual' });
  if (response.status !== status) throw new Error(`${path}: expected HTTP ${status}, got ${response.status}`);
  const actual = Buffer.from(await response.arrayBuffer());
  if (!actual.equals(expected)) throw new Error(`${path}: deployed bytes differ from build`);
}

async function checkRedirect(origin, from, to) {
  const response = await fetch(new URL(from, origin), { redirect: 'manual' });
  const location = response.headers.get('location');
  if (![301, 302, 303, 307, 308].includes(response.status) || !location || new URL(location, origin).href !== new URL(to, origin).href) {
    throw new Error(`${from}: expected redirect to ${to}, got HTTP ${response.status} ${location ?? '(no location)'}`);
  }
}

try {
  const revision = git('rev-parse', 'HEAD');
  const files = (await filesIn(dist)).sort();
  const names = files.map((file) => relative(dist, file));
  if (!names.includes('index.html') || !names.includes('404.html')) throw new Error('Build must contain index.html and 404.html');
  const contents = await Promise.all(files.map((file) => readFile(file)));
  const bytes = contents.reduce((sum, content) => sum + content.length, 0);
  console.log(`Revision: ${revision}\nProject: lemurs (production, main)\nDestinations: https://lemurs.alkem.dev/ and https://lemurs.pages.dev/\nFiles: ${files.length}\nBytes: ${bytes}`);
  for (let i = 0; i < names.length; i++) console.log(`${contents[i].length} ${names[i]}`);

  if (deploy) {
    if (git('status', '--porcelain', '--untracked-files=normal')) throw new Error('Deploy requires a clean checkout');
    const token = process.env.CLOUDFLARE_API_TOKEN;
    const account = process.env.CLOUDFLARE_ACCOUNT_ID;
    if (!token || !account) throw new Error('Set CLOUDFLARE_API_TOKEN and CLOUDFLARE_ACCOUNT_ID for deployment');
    const result = spawnSync(join(site, 'node_modules', '.bin', 'wrangler'), [
      'pages', 'deploy', dist, '--project-name', 'lemurs', '--branch', 'main',
      '--commit-hash', revision, '--commit-dirty=false',
    ], { cwd: site, encoding: 'utf8' });
    const redact = (text) => (text ?? '').split(token).join('[redacted]').split(account).join('[redacted]');
    if (result.stdout) process.stdout.write(redact(result.stdout));
    if (result.stderr) process.stderr.write(redact(result.stderr));
    if (result.error) throw new Error(`Wrangler could not start: ${result.error.message}`);
    if (result.status !== 0) throw new Error(`Wrangler failed with status ${result.status}`);
  } else if (verify) {
    const origin = args[1];
    for (let i = 0; i < names.length; i++) {
      const name = names[i];
      if (name === '404.html') {
        await checkResponse(origin, `/__lemurs-release-verification-${randomUUID()}__`, contents[i], 404);
      } else {
        const target = route(name);
        await checkResponse(origin, target, contents[i], 200);
        if (name.split(sep).at(-1) === 'index.html') {
          await checkRedirect(origin, `/${name.split(sep).map(encodeURIComponent).join('/')}`, target);
        }
      }
    }
    console.log(`Verified ${files.length} files at ${origin}`);
  }
} catch (error) {
  console.error(`Release failed: ${error.message}`);
  process.exitCode = 1;
}
