import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { codeToTokens, type ThemeRegistration } from 'shiki';
import generated from './dash-docs.json';
import { dashSource } from './library';

const folder = 'Lemurs/Toy/Games/Dash/';
const modules = [
  ['Model', 'a246d509cccc23d7a1544a70889b1502a767b1f9e8b255ab036ef2f58d902fb0'],
  ['TraceExample', 'd45ae3870599a7b3039c91679ea18ea6c334fe7df061c9ecb3f70d1036867a2c'],
] as const;

// Highlight at build time. The reader needs no editor runtime or network request.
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

type Declaration = typeof generated.declarations[number];

async function readModule([file, expected]: typeof modules[number]) {
  const path = folder + file + '.lean';
  const text = readFileSync('../' + path, 'utf8').replaceAll('\r\n', '\n');
  if (createHash('sha256').update(text).digest('hex') !== expected) {
    throw new Error(`${path} changed. Check the source revision and regenerate the Lean reference.`);
  }
  const lines = text.split('\n');
  const entries = generated.declarations.filter(d => d.file === file).sort((a, b) => a.line - b.line);
  for (const d of entries) {
    const signature = lines[d.line - 1];
    if (!signature || !new RegExp(`^(?:@\\[csimp\\] )?(structure|def|theorem) ${d.name}\\b`).test(signature)
        || d.end < d.line || d.end > lines.length) {
      throw new Error(`Check the Lean source range for ${d.name} in ${path}.`);
    }
  }
  const { tokens } = await codeToTokens(text, { lang: 'lean4', theme: ember });
  // Keep whitespace, module comments, attributes and imports exactly as checked in.
  if (tokens.map(row => row.map(t => t.content).join('')).join('\n') !== text) {
    throw new Error(`Highlighting changed ${path}.`);
  }
  const rows = tokens.slice(0, lines.length - Number(text.endsWith('\n'))).map((row, i) => {
    const number = i + 1;
    const entry = entries.find(d => d.line <= number && number <= d.end);
    const pieces = row.flatMap(token => {
      // Restrict jumps to references Lean found in this declaration. A declaration's
      // own name links to the corresponding lines in the pinned GitHub source.
      const parts = entry ? token.content.split(/(\b[A-Za-z_]\w*\b)/).filter(Boolean) : [token.content];
      return parts.map(value => {
        const color = token.color;
        if (entry && entry.line === number && value === entry.name) {
          const callers = generated.declarations.filter(d => d.uses.includes(value)).map(d => d.name);
          const title = 'View ' + value + ' on GitHub' + (callers.length ? ' · Used by ' + callers.join(', ') : '');
          return { value, color, href: `${dashSource}${path}#L${entry.line}-L${entry.end}`, title };
        }
        if (entry?.uses.includes(value)) {
          return { value, color, href: '#' + value, title: 'Go to ' + value };
        }
        return { value, color, href: undefined, title: undefined };
      });
    });
    return { number, pieces, newline: number < lines.length };
  });

  // Each definition is a fragment target. Lines between definitions still belong to the file.
  const groups: { declaration?: Declaration; rows: typeof rows }[] = [];
  let next = 0;
  for (const d of entries) {
    if (d.line - 1 > next) groups.push({ rows: rows.slice(next, d.line - 1) });
    groups.push({ declaration: d, rows: rows.slice(d.line - 1, d.end) });
    next = d.end;
  }
  if (next < rows.length) groups.push({ rows: rows.slice(next) });
  return { file, path, entries, groups, source: dashSource + path };
}

export const files = await Promise.all(modules.map(readModule));
