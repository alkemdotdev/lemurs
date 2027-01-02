// Clap checks the three command trees and the example argument lists in cargo test.
import { z } from 'astro/zod';
import root from './cli/lemurs.json';
import benchmark from './cli/bench-nesemu.json';
import differential from './cli/difftest.json';
import recipes from './cli/examples.json';

const names = z.array(z.string());
const option = z.object({
  id: z.string().regex(/^[\w-]+$/), label: z.string(), hint: z.string(),
  required: z.boolean().optional(), repeatable: z.boolean().optional(), positional: z.boolean().optional(),
  conflicts: names.optional(), aliases: names.optional(), defaults: names.optional(), values: names.optional(),
}).strict();
const command = z.object({
  name: z.string().regex(/^lemurs(?: [a-z0-9-]+)*$/),
  summary: z.string().min(1), usage: z.string(), aliases: names, args: z.array(option),
}).strict();
const examples = z.record(z.string(), z.array(z.object({
  run: z.string(), note: z.string().min(1),
}))).parse(recipes);

export function cliHref(name: string) {
  return '/docs/cli/' + (name === 'lemurs' ? '' : name.slice(7).replaceAll(' ', '/') + '/');
}

function source(name: string) {
  const topic = name.split(' ')[1];
  if (topic === 'difftest') return 'Lemurs/NES/crates/cpucheck/src/bin/difftest.rs';
  if (topic === 'bench-nesemu') return 'Lemurs/NES/crates/bench-nesemu/src/main.rs';
  const module = ['verify', 'submit'].includes(topic) ? 'submission'
    : ['media','movie','grade','playback','search','history'].includes(topic) ? topic : 'main';
  return 'crates/lemurs-cli/src/' + module + '.rs';
}

// Examples are data, never executable shell fragments. Quote only the file
// placeholders, so a path with spaces stays a single argument.
function shellToken(token: string) {
  if (/^\$[A-Z_]+$/.test(token)) return '"' + token + '"';
  if (!/^[a-zA-Z0-9_.:,/=-]+$/.test(token)) throw Error('Invalid CLI example token ' + token);
  return token;
}
export const commands = z.array(command).parse([...root, ...benchmark, ...differential]).map(c => {
  const parts = c.name.split(' ');
  const samples = (examples[c.name] ?? []).map(({run,note}) => {
    const argv = [...parts, ...run.split(' ').filter(Boolean)];
    return { argv, shell: 'cargo ' + argv.map(shellToken).join(' '), note };
  });
  return { ...c, examples:samples, source:source(c.name), href:cliHref(c.name),
    topic:parts[1], depth:parts.length - 1,
    parent:parts.length > 1 ? parts.slice(0,-1).join(' ') : undefined,
    keywords:[c.name, ...c.aliases, c.summary, ...c.args.flatMap(a => [a.label, ...(a.aliases ?? []), a.hint])].join(' ').toLowerCase(),
  };
});
export type Command = typeof commands[number];
export const rootCommand = commands.find(c => c.name === 'lemurs')!;

const ids = new Set(commands.map(c => c.name));
if (ids.size !== commands.length) throw Error('Repeated CLI command');
for (const c of commands) {
  if (c.parent && !ids.has(c.parent)) throw Error('Missing CLI parent ' + c.parent);
}
const topics = [
  ['Get started', ['list', 'engines', 'check', 'identify']],
  ['Recordings', ['movie', 'playback', 'replay', 'grade', 'verify', 'submit', 'search']],
  ['Measurements', ['compare', 'difftest', 'bench-nesemu', 'history']],
  ['Media', ['media']],
] as const;
const grouped = new Set<string>(topics.flatMap(([,keys]) => [...keys]));
export const sections = [...topics, ['Other commands', commands.filter(c => c.depth === 1 && !grouped.has(c.topic)).map(c => c.topic)] as const]
  .map(([label, keys]) => ({label, items:keys.flatMap(topic => commands.filter(c => c.topic === topic))}))
  .filter(section => section.items.length);

// The machine-readable export is also available to local developer tools.
export const catalog = {
  version: 1,
  commands: commands.map(({name,summary,aliases,usage,args,examples,source,href}) =>
    ({name,summary,aliases,usage,args,examples,source,href})),
};
