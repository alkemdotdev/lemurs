import { execFileSync } from 'node:child_process';
import { z } from 'astro/zod';
import { checkLeaders, readRecords } from '../src/lib/records.ts';

const digest = z.string().regex(/^[a-f0-9]{64}$/);
const cartridge = z.object({
  file_sha256: digest, payload_sha256: digest.optional(), mapper: z.number().int().nonnegative().optional(),
}).optional();

type Entry = { runs?: string; cartridge?: string };
type Catalog = { runs: unknown; cartridge?: unknown };

export function checkGame(before?: Catalog, after?: Catalog) {
  const previous = before ? readRecords(before.runs).records : [];
  const current = after ? readRecords(after.runs).records : [];
  checkLeaders(previous, current);
  if (!previous.some(m => m.seeds.length)) return;
  const a = cartridge.parse(before?.cartridge);
  const b = cartridge.parse(after?.cartridge);
  for (const field of ['file_sha256', 'payload_sha256', 'mapper'] as const) {
    if (a?.[field] !== b?.[field]) throw new Error('Cartridge changed ' + field);
  }
}

function git(...args: string[]) {
  return execFileSync('git', args, { encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });
}

// The site discovers Lemurs/<platform>/Games/<game>/runs.json. Read both
// trees so a removed catalog or a cartridge-only edit cannot escape the check.
function games(revision: string) {
  const result = new Map<string, Entry>();
  if (!revision || /^0{40}$/.test(revision)) return result;
  const commit = git('rev-parse', '--verify', '--end-of-options', revision + '^{commit}').trim();
  const files = git('ls-tree', '--full-tree', '-rz', '--format=%(objectname)%x09%(path)', commit, '--', 'Lemurs');
  for (const entry of files.split('\0')) {
    const match = entry.match(/^([a-f0-9]+)\t(Lemurs\/[^/]+\/Games\/[^/]+)\/(runs|cartridge)\.json$/);
    if (!match) continue;
    const [, oid, path, kind] = match;
    result.set(path, { ...result.get(path), [kind]: oid });
  }
  return result;
}

function catalog(entry?: Entry): Catalog | undefined {
  if (!entry?.runs) return;
  const read = (oid: string) => JSON.parse(git('cat-file', 'blob', oid));
  return { runs: read(entry.runs), cartridge: entry.cartridge && read(entry.cartridge) };
}

if (import.meta.main) {
  const base = process.argv[2];
  if (base === undefined) throw new Error('Usage: node scripts/check-records.ts <base commit>');
  const previous = games(base);
  const current = games('HEAD');
  for (const path of new Set([...previous.keys(), ...current.keys()])) {
    const before = previous.get(path);
    const after = current.get(path);
    if (before?.runs === after?.runs && before?.cartridge === after?.cartridge) continue;
    if (!before?.runs && !after?.runs) continue;
    try {
      checkGame(catalog(before), catalog(after));
      console.log(path + ': reviewed records passed');
    } catch (error) {
      throw new Error(path + ': ' + (error instanceof Error ? error.message : error));
    }
  }
}
