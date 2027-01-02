import { readFileSync } from 'node:fs';
import type { RustApi, RustPage } from '../../scripts/rust-api';
export type { RustPage };

export const root = '/docs/rust/api/';
export const { libraries, pages }: RustApi = JSON.parse(readFileSync('src/generated/rust-api.json', 'utf8'));
export const href = (p: RustPage) => root + p.route + '/';
export const index = pages.flatMap(p => [
  { path: p.path, kind: p.kind, href: href(p) },
  ...p.members.map(m => ({ path: p.path + '::' + m.name, kind: m.kind, href: href(p) + '#' + m.anchor })),
]);
export const byPath = new Map(pages.map(p => [p.path, p]));
export const cratePages = pages.filter(p => p.kind === 'crate');

export function summary(p: RustPage) {
  // Rustdoc falls back to repeating the crate and item name for undocumented items.
  return p.summary.startsWith('API documentation for ') ? '' : p.summary;
}
