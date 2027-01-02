// Use the pinned stable compiler's public API, including re-exports and methods.
// Only normalized article content reaches Astro. Nothing from target/doc is served.
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { dirname, join, posix, relative } from 'node:path';
import { decodeHTML } from 'entities';
import { parse, ELEMENT_NODE, TEXT_NODE, type ElementNode, type Node } from 'ultrahtml';
import { querySelector, querySelectorAll } from 'ultrahtml/selector';
import { revision } from './debugger-build.ts';

type Package = {
  name: string; version: string; targets: { name: string; kind: string[]; src_path: string }[];
  dependencies: { name: string; kind: string | null }[];
};
type Metadata = { packages: Package[]; target_directory: string };
export type Library = { name: string; crate: string; version: string; source: string };
export type Member = { name: string; kind: string; anchor: string };
export type RustPage = {
  crate: string; name: string; kind: string; path: string; route: string;
  summary: string; source: string; body: string; members: Member[];
  sections: { id: string; label: string }[];
};
export type RustApi = { libraries: Library[]; pages: RustPage[] };

const root = '/docs/rust/api/';
const repo = 'https://github.com/alkemdotdev/lemurs/blob/';
const allowed = new Set('p dl dt dd ul ol li section span div code pre strong em blockquote a br wbr h2 h3 h4 h5 h6 table thead tbody tr th td sub sup hr details summary'.split(' '));
const escape = (s: string) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
const hasClass = (node: ElementNode, cls: string) => node.attributes.class?.split(' ').includes(cls);
const text = (node: Node): string => node.type === TEXT_NODE ? decodeHTML(node.value) :
  node.type === ELEMENT_NODE ? node.children.map(text).join('') : '';

function article(file: string) {
  const [crate, ...parts] = file.split('/');
  const filename = parts.pop()!;
  if (!/^(?:\w+\/)+(?:index|\w+\.\w+)\.html$/.test(file)) throw Error('Invalid rustdoc file ' + file);
  if (filename === 'index.html') return {
    crate, kind: parts.length ? 'module' : 'crate', name: parts.at(-1) ?? crate,
    route: [crate, ...parts].join('/'), path: [crate, ...parts].join('::'),
  };
  const [kind, name] = filename.split('.');
  return { crate, kind, name, path: [crate, ...parts, name].join('::'), route: [crate, ...parts, kind, name].join('/') };
}

// Rustdoc links a type of another crate at the module that defines it. If that
// module is private, the file there only redirects to the public page.
function publicFile(docRoot: string, file: string) {
  const path = join(docRoot, file);
  if (!existsSync(path)) return '';
  const to = readFileSync(path, 'utf8').match(/<meta http-equiv="refresh" content="0;URL=([^"#]+)/);
  return to ? posix.join(posix.dirname(file), to[1]) : file;
}

function pagesFor(docRoot: string, libraries: Library[], sha: string) {
  const published: RustPage[] = [];
  const known = new Map(libraries.map(l => [l.crate, l]));
  // Crawl current module indexes only. Stale Cargo output from a removed item
  // or package must never become a route on a later incremental build.
  const files = new Set(libraries.map(l => l.crate + '/index.html'));
  for (const file of files) {
    const item = article(file);
    const lib = known.get(item.crate)!;
    const html = readFileSync(join(docRoot, file), 'utf8');
    const doc = parse(html);
    const main = querySelector(doc, '#main-content') as ElementNode;
    if (!main) throw Error('Missing rustdoc main content in ' + file);
    const resolve = (path: string) => posix.join(posix.dirname(file), path);
    if (file.endsWith('/index.html')) {
      for (const element of querySelectorAll(main, 'a')) {
        if (element.type !== ELEMENT_NODE || element.parent?.name !== 'dt') continue;
        const target = resolve(element.attributes.href.split('#')[0]);
        if (target.startsWith(item.crate + '/') && target.endsWith('.html')) files.add(target);
      }
    }

    function link(raw: string) {
      const url = decodeHTML(raw);
      if (url.startsWith('https://')) return url;
      const [base, fragment] = url.split('#');
      const hash = fragment ? '#' + encodeURIComponent(fragment) : '';
      if (!base) return hash;
      const name = resolve(base);
      const source = name.match(/^src\/(\w+)\/([\w/.-]+\.rs)\.html$/);
      if (source) {
        const owner = known.get(source[1]);
        if (!owner) return '';
        const path = posix.join(posix.dirname(owner.source), source[2]);
        if (!existsSync(path) || !path.startsWith(posix.dirname(owner.source) + '/')) throw Error('Invalid Rust source link in ' + file);
        const lines = fragment?.match(/^(\d+)(?:-(\d+))?$/);
        return repo + sha + '/' + path + (lines ? '#L' + lines[1] + (lines[2] ? '-L' + lines[2] : '') : '');
      }
      if (base.endsWith('.html') && known.has(name.split('/')[0])) {
        const page = publicFile(docRoot, name);
        return page && root + article(page).route + '/' + hash;
      }
      // Relative links in crate-level README examples refer to the crate root.
      if (/^[\w/.-]+\.(rs|md|json)$/.test(base)) {
        const path = posix.join(posix.dirname(posix.dirname(lib.source)), base);
        if (!path.startsWith('../') && existsSync(path)) return repo + sha + '/' + path + hash;
      }
      return '';
    }

    const sourceLink = querySelector(main, '.main-heading a.src');
    if (sourceLink?.type !== ELEMENT_NODE) throw Error('Missing source for ' + item.path);
    const source = link(sourceLink.attributes.href);
    if (!source.startsWith(repo + sha + '/')) throw Error('Unresolved source for ' + item.path);
    const meta = querySelector(doc, 'meta[name=description]');
    const summary = meta?.type === ELEMENT_NODE ? decodeHTML(meta.attributes.content) : '';
    const members: Member[] = [], sections: RustPage['sections'] = [];

    // Rebuild a small allowlisted HTML subset. Rustdoc includes controls, scripts,
    // and private IDs from its own reader. Never forward raw markup or handlers.
    function render(n: Node): string {
      if (n.type === TEXT_NODE) return escape(decodeHTML(n.value));
      if (n.type !== ELEMENT_NODE) return '';
      const {id, href} = n.attributes;
      if (n.name === 'script' || n.name === 'style' || n.name === 'button' ||
          hasClass(n,'main-heading') || hasClass(n,'hideme') ||
          hasClass(n,'notable-trait-badge-container') || hasClass(n,'doc-anchor') || hasClass(n,'anchor')) return '';
      if (n.name === 'h2' && hasClass(n,'section-header')) sections.push({id, label:text(n).replaceAll('§','').trim()});
      const member = id?.match(/^(method|tymethod|structfield|associatedtype|associatedconstant|variant)\.(\w+)$/);
      if (member && !hasClass(n,'trait-impl')) {
        const kind = ({tymethod:'method',structfield:'field',associatedtype:'type',associatedconstant:'constant'} as Record<string,string>)[member[1]] ?? member[1];
        members.push({ name: member[2], kind, anchor:id });
      }
      const body = n.children.map(render).join('');
      if (!allowed.has(n.name) || hasClass(n,'top-doc')) return body;
      const target = n.name === 'a' && href && link(href);
      if (n.name === 'a' && !target) return body;
      const attrs = [
        id && 'id="' + escape(id) + '"',
        target && 'href="' + escape(target) + '"',
        n.attributes.class && 'class="' + escape(n.attributes.class) + '"',
        n.name === 'details' && 'open' in n.attributes && 'open',
      ].filter(Boolean).join(' ');
      const tag = '<' + n.name + (attrs ? ' ' + attrs : '') + '>';
      if (['br','hr','wbr'].includes(n.name)) return tag;
      return tag + body + '</' + n.name + '>';
    }

    const content: string[] = [];
    for (const node of main.children) {
      // Keep explicit trait impls; omit identical automatic and blanket impls
      // inherited by all types from dependencies and the standard library.
      if (node.type === ELEMENT_NODE && /^(synthetic|blanket)-implementations/.test(node.attributes.id ?? '')) continue;
      content.push(render(node));
    }
    const body = content.join('');
    if (!body || (!file.endsWith('/index.html') && !body.includes('item-decl'))) throw Error('Missing public API in ' + file);
    published.push({...item, source, summary, members, sections, body});
  }
  // Fail if a changed rustdoc layout silently dropped a public item from
  // the module tables. The compiler also emits a flat inventory per crate.
  for (const lib of libraries) {
    const all = parse(readFileSync(join(docRoot, lib.crate, 'all.html'), 'utf8'));
    for (const a of querySelectorAll(all, '.all-items a')) {
      if (a.type !== ELEMENT_NODE) continue;
      const name = lib.crate + '/' + a.attributes.href;
      if (!files.has(name)) throw Error('Public Rust item missing from the site: ' + name);
    }
  }
  return published.sort((a,b) => a.route.localeCompare(b.route,'en'));
}

if (import.meta.main) {
  const meta: Metadata = JSON.parse(execFileSync('cargo', ['metadata','--locked','--format-version=1','--no-deps'], {encoding:'utf8'}));
  const libraries = meta.packages.flatMap(pkg => pkg.targets.filter(t => t.kind.some(k => k === 'lib' || k === 'rlib'))
    .map(t => ({name:pkg.name, crate:t.name, version:pkg.version, source:relative('.',t.src_path).replaceAll('\\','/')})))
    .sort((a,b)=>a.name.localeCompare(b.name, 'en'));
  if (!libraries.length || libraries.some(l => !/^(?:\w[\w-]*\/)+[\w-]+\.rs$/.test(l.source))) throw Error('Invalid Cargo library inventory');
  // Rustdoc links to another crate only if that crate's pages exist by then, and
  // Cargo deletes them before it writes them again. So document each library
  // after the ones that it uses.
  const uses = new Map(meta.packages.map(pkg => [pkg.name, pkg.dependencies.filter(d => d.kind === null).map(d => d.name)]));
  let waiting = libraries.map(lib => lib.name);
  while (waiting.length) {
    const later = waiting.filter(name => uses.get(name)!.some(used => waiting.includes(used)));
    const ready = waiting.filter(name => !later.includes(name));
    if (!ready.length) throw Error('Rust libraries use each other: ' + later.join(', '));
    execFileSync('cargo', ['doc','--locked',...ready.flatMap(name => ['-p',name]),'--lib','--no-deps','--quiet'],
      {stdio:'inherit', env:{...process.env, LEMURS_RUSTDOC:'1'}});
    waiting = later;
  }
  const pages = pagesFor(join(meta.target_directory,'doc'),libraries,revision());
  const catalog: RustApi = {libraries, pages};
  const data = JSON.stringify(catalog);
  const output = 'site/src/generated/rust-api.json';
  mkdirSync(dirname(output),{recursive:true});
  writeFileSync(output + '.tmp', data);
  renameSync(output + '.tmp', output);
  console.log('Indexed ' + pages.length + ' public Rust pages in ' + libraries.length + ' libraries.');
}
