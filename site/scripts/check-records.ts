import { execFileSync } from 'node:child_process';
import { dirname } from 'node:path/posix';
import { z } from 'astro/zod';
import { parse } from 'smol-toml';
import { checkLeaders, readRecords, withCategories } from '../src/lib/records.ts';

const digest = z.string().regex(/^[a-f0-9]{64}$/);
const cartridge = z.object({
  file_sha256: digest, payload_sha256: digest.optional(), mapper: z.number().int().nonnegative().optional(),
}).optional();

type Catalog = { id?: string; runs: unknown; cartridge?: unknown; revisions?: Map<string, unknown> };

function image(game: Catalog | undefined, revision?: string) {
  return cartridge.parse(revision ? game?.revisions?.get(revision) : game?.cartridge);
}

export function checkGame(before?: Catalog, after?: Catalog) {
  const previous = before ? readRecords(before.runs).records : [];
  const current = after ? readRecords(after.runs).records : [];
  checkLeaders(previous, current);
  for (const board of previous) {
    if (!board.seeds.length) continue;
    if (before?.id !== after?.id) throw new Error('Reassigned game ' + before?.id + ' to ' + after?.id);
    const a = image(before, board.revision);
    const b = image(after, current.find(m => m.id === board.id)?.revision);
    for (const field of ['file_sha256', 'payload_sha256', 'mapper'] as const) {
      if (a?.[field] !== b?.[field]) throw new Error('Cartridge changed ' + field);
    }
  }
}

const root = 'Lemurs/platforms.toml';
const references = z.record(z.string(), z.object({ manifest: z.string() }));

// Resolve both revisions from Git blobs only. The checked-out registry cannot
// tell us who owned a slug or which clock applied at the base commit.
export function catalogs(files: ReadonlyMap<string, () => string>) {
  function read(path: string) {
    const blob = files.get(path);
    if (!blob) throw new Error('Missing ' + path);
    return blob();
  }
  const ids = new Map<string, string>();
  if (files.has(root)) {
    for (const [platform, ref] of Object.entries(references.parse(parse(read(root)).platforms))) {
      const file = 'Lemurs/' + ref.manifest;
      const games = references.parse(parse(read(file)).games ?? {});
      for (const [slug, game] of Object.entries(games)) {
        const path = dirname(file) + '/' + game.manifest;
        if (ids.has(path)) throw new Error('Duplicate registration for ' + path);
        ids.set(path, platform + '/' + slug);
      }
    }
  }

  const result = new Map<string, Catalog>();
  for (const path of files.keys()) {
    const match = path.match(/^(Lemurs\/([^/]+)\/Games\/([^/]+))\/runs\.json$/);
    if (!match) continue;
    const [, folder, platform, game] = match;
    const runs = JSON.parse(read(path));
    if (!files.has(root)) {
      // Before the registry, Astro derived both slugs from the directory names.
      const descriptor = files.get(folder + '/cartridge.json');
      result.set(folder, { id: (platform + '/' + game).toLowerCase(), runs,
        cartridge: descriptor && JSON.parse(descriptor()) });
      continue;
    }
    const file = folder + '/game.toml';
    const id = ids.get(file);
    if (!id) throw new Error('Unregistered record ledger ' + path);
    const manifest = parse(read(file));
    const revisions = new Map<string, unknown>();
    for (const [name, file] of Object.entries(z.record(z.string(), z.string()).parse(manifest.revisions))) {
      revisions.set(name, JSON.parse(read(folder + '/' + file)));
    }
    const ledger = withCategories(runs, manifest);
    for (const rule of ledger.metrics) {
      if (!revisions.has(rule.revision)) throw new Error(id + ': unknown revision ' + rule.revision);
    }
    result.set(folder, { id, runs: ledger, revisions });
  }
  return result;
}

function git(...args: string[]) {
  return execFileSync('git', args, { encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });
}

function games(revision: string) {
  const files = new Map<string, () => string>();
  if (revision && !/^0{40}$/.test(revision)) {
    const commit = git('rev-parse', '--verify', '--end-of-options', revision + '^{commit}').trim();
    const tree = git('ls-tree', '--full-tree', '-rz', '--format=%(objectname)%x09%(path)', commit, '--', ':(top)Lemurs');
    for (const entry of tree.split('\0')) {
      const separator = entry.indexOf('\t');
      if (separator < 0) continue;
      const oid = entry.slice(0, separator);
      files.set(entry.slice(separator + 1), () => git('cat-file', 'blob', oid));
    }
  }
  return catalogs(files);
}

if (import.meta.main) {
  const base = process.argv[2];
  if (base === undefined) throw new Error('Usage: node scripts/check-records.ts <base commit>');
  const previous = games(base);
  const current = games('HEAD');
  for (const path of new Set([...previous.keys(), ...current.keys()])) {
    try {
      checkGame(previous.get(path), current.get(path));
      console.log(path + ': reviewed records passed');
    } catch (error) {
      throw new Error(path + ': ' + (error instanceof Error ? error.message : error));
    }
  }
}
