import { readFileSync } from 'node:fs';
import { codeToTokens, type ThemeRegistration } from 'shiki';
import { revision } from '../../scripts/debugger-build';

export type Declaration = { name: string; line: number; end: number; kind: string; uses: string[] };
export type LeanModule = {
  path: string;
  imports: string[];
  declarations: Declaration[];
  // Lean's source positions, converted by the generator to JavaScript string offsets.
  links: [line: number, start: number, end: number, name: string][];
};

export const modules: LeanModule[] = JSON.parse(readFileSync('src/lib/lean-index.json', 'utf8')).modules;
export const moduleName = (path: string) => path.replace(/\.lean$/, '').replaceAll('/', '.');
export const moduleHref = (path: string) => '/docs/lean/' + path.replace(/\.lean$/, '') + '/';
export const declarationHref = (path: string, name: string) => moduleHref(path) + '#' + encodeURIComponent(name);

const commit = revision();
const byName = new Map(modules.map(m => [moduleName(m.path), m]));
const definitions = new Map<string, { file: LeanModule; decl: Declaration }>();
const callers = new Map<string, string[]>();
for (const file of modules) {
  if (!/^(?:[\w-]+\/)*[\w-]+\.lean$/.test(file.path)) throw Error('Invalid Lean path ' + file.path);
  for (const decl of file.declarations) {
    if (definitions.has(decl.name)) throw Error('Duplicate Lean declaration ' + decl.name);
    definitions.set(decl.name, { file, decl });
    for (const name of decl.uses) {
      if (!callers.has(name)) callers.set(name, []);
      callers.get(name)!.push(decl.name);
    }
  }
}

function reference(name: string) {
  const target = definitions.get(name);
  if (!target) throw Error('Missing declaration for ' + name);
  return { name, href: declarationHref(target.file.path, name) };
}

const ember: ThemeRegistration = {
  name: 'ember', type: 'dark',
  colors: { 'editor.background': '#211b19', 'editor.foreground': '#f2ddbf' },
  tokenColors: [
    { scope: 'comment', settings: { foreground: '#b5b0a0' } },
    { scope: ['keyword', 'storage'], settings: { foreground: '#fa997b' } },
    { scope: 'entity.name', settings: { foreground: '#f5c379' } },
    { scope: 'constant', settings: { foreground: '#98cbd1' } },
  ],
};

type Jump = { start: number; end: number; href: string; title: string };
type Piece = { value: string; color?: string; href?: string; title?: string };

// A Lean reference can span several highlighted tokens. Emit one link for
// the actual source span and keep the original colors on either side.
function pieces(line: string, tokens: { content: string; color?: string }[], links: Jump[]) {
  const parts: Piece[] = [];
  let column = 0, index = 0, linkedUntil = 0;
  for (const token of tokens) {
    let start = Math.max(column, linkedUntil);
    column += token.content.length;
    while (index < links.length && links[index].start < column) {
      const link = links[index++];
      if (link.start < start || link.end <= link.start || link.end > line.length) {
        throw Error('Invalid Lean source link for ' + link.title);
      }
      if (start < link.start) parts.push({ value: line.slice(start, link.start), color: token.color });
      parts.push({ value: line.slice(link.start, link.end), href: link.href, title: link.title });
      start = linkedUntil = link.end;
    }
    if (start < column) parts.push({ value: line.slice(start, column), color: token.color });
  }
  if (index !== links.length || parts.map(p => p.value).join('') !== line) {
    throw Error('Lean highlighting changed the source. Regenerate the declaration index.');
  }
  return parts;
}

export async function readModule(file: LeanModule, repo: string) {
  const source = readFileSync('../' + file.path, 'utf8').replaceAll('\r\n', '\n');
  const github = repo + '/blob/' + commit + '/' + file.path;
  const imports = file.imports.flatMap(name => {
    const target = byName.get(name);
    return target ? [{ name, href: moduleHref(target.path) }] : [];
  });
  const importedBy = modules.filter(m => m.imports.includes(moduleName(file.path)))
    .map(m => ({ name: moduleName(m.path), href: moduleHref(m.path) }));
  const links = new Map<number, Jump[]>();
  for (const [line, start, end, name] of file.links) {
    const target = definitions.get(name);
    if (!target) throw Error(file.path + ' references missing ' + name);
    const { decl } = target;
    const own = target.file.path === file.path && decl.line === line;
    if (!links.has(line)) links.set(line, []);
    links.get(line)!.push({
      start, end,
      href: own ? github + '#L' + line + '-L' + decl.end : declarationHref(target.file.path, name),
      title: own ? 'View ' + name + ' on GitHub' : 'Go to ' + name,
    });
  }

  const lines = source.split('\n');
  const { tokens } = await codeToTokens(source, { lang: 'lean4', theme: ember });
  const rows = tokens.slice(0, lines.length - Number(source.endsWith('\n'))).map((row, i) => {
    const number = i + 1;
    const jumps = links.get(number) ?? [];
    const line = lines[i];
    const match = /^\s*(?:public\s+)?import\s+(\S+)/.exec(line);
    if (match && !jumps.length) {
      const target = imports.find(m => m.name === match[1]);
      if (target) {
        const start = line.indexOf(target.name);
        jumps.push({ start, end: start + target.name.length, href: target.href, title: 'Open ' + target.name });
      }
    }
    return { number, pieces: pieces(line, row, jumps), newline: number < lines.length };
  });
  const entries = file.declarations.map(d => ({
    ...d, href: '#' + encodeURIComponent(d.name), github: github + '#L' + d.line + '-L' + d.end,
    uses: d.uses.map(reference), usedBy: (callers.get(d.name) ?? []).map(reference),
  }));

  // Keep every comment, blank line and proof in its original position.
  const groups: { name?: string; rows: typeof rows }[] = [];
  let next = 0;
  for (const d of entries) {
    if (d.line <= next || d.end < d.line || d.end > rows.length) {
      throw Error('Invalid declaration range for ' + d.name + ' in ' + file.path);
    }
    if (next < d.line - 1) groups.push({ rows: rows.slice(next, d.line - 1) });
    groups.push({ name: d.name, rows: rows.slice(d.line - 1, d.end) });
    next = d.end;
  }
  if (next < rows.length) groups.push({ rows: rows.slice(next) });
  return { github, imports, importedBy, entries, groups };
}
