import { getCollection } from 'astro:content';
import { gamePages } from './game-pages';
import { platformPages } from './platforms';

export const repo = 'https://github.com/alkemdotdev/lemurs';
export const game = '/nes/games/switchback/';
export const story = game + 'boost-timing/';
export const sections = [
  ['/games/', 'Games'], ['/blog/', 'Blog'], ['/guide/', 'Guide'], ['/docs/', 'Docs'],
];
export const pageLinks = [
  ...platformPages.flatMap(p => [
    [p.href, p.title, p.summary],
    ...p.articles.map(a => [a.href, a.title, a.summary]),
  ]),
  ...gamePages.flatMap(g => [
    [g.href, g.title, g.summary],
    ...(g.Replay ? [[g.href + 'replay/', g.title + ' replay', 'Watch both controllers and scrub a recorded movie.']] : []),
    ...(g.canCompare ? [[g.href + 'replay/compare/', 'Compare ' + g.title + ' runs', 'Synchronize two recordings, step through input differences and inspect RAM.']] : []),
    ...g.articles.map(a => [a.href, a.title, a.summary]),
    ...(g.ledger?.results.length ? [[g.href + 'runs/', g.title + ' runs', 'Category rules, authors and sources.']] : []),
  ]),
  [game, 'Switchback for the NES', 'Compare both routes, replay the race and inspect controller inputs.'],
  [story, 'Switchback — Boost past all three hazards', 'See how one racing tick changes the first landing.'],
  ['/guide/', 'Get started with Lemurs', 'Step through a replay and compare two runs.'],
  ['/guide/nes-measurements/', 'Measure the NES video latch', 'Run the test cartridge and compare eight readings from your TV with two emulators.'],
  ['/guide/contribute/', 'Contribute to Lemurs', 'Check a change and get a pull request reviewed.'],
  ['/docs/', 'Lemurs reference', 'Explore the tools, clock conventions and models.'],
  ['/docs/benchmarks/', 'Benchmark history', 'Compare commit timings and trial ranges for Lean, Rust and NES emulator workloads.'],
  ['/docs/nes-benchmarks/', 'NES emulator benchmarks', 'Compare Lemurs, BloodNES, TetaNES, QuickNES, FCEUmm, Mesen, Nestopia, Monsoon, x-nes, YANE and nes-sim with bench-nesemu.'],
  ['/docs/nes-benchmarks/patched/', 'Patched NES emulator benchmarks', 'Compare experimental builds for outputs missing from the stock NES speed tests.'],
  ['/docs/nes/', 'NES debugger', 'Run a local cartridge, step through instructions and watch RAM change.'],
  ['/docs/replay/', 'Switchback replay data', 'Inspect a recorded frame, input masks, progress and timer values.'],
  ['/docs/lean/', 'Lean reference', 'Search the source for hardware, game models, algorithms and proofs.'],
  ['/docs/lean/dash/', 'Dash in Lean', 'Read Model.lean and TraceExample.lean with links to the definitions and proofs.'],
  ['/docs/cli/', 'Lemurs command line', 'Search commands and flags, build a replay or grading command and download the catalog.'],
  ['/docs/rust/api/', 'Rust API', 'Browse the public libraries, types, methods and source for developers.'],
  ['/docs/rust/', 'Check Dash with Rust and Lean', 'Run two complete examples and see which change breaks the result.'],
  ['/style/', 'Lemurs style manual', 'Explore the Ember palette, type, game art and writing.'],
  ['/style/reference/', 'Ember quick reference', 'Print the one-page reference for Lemurs.'],
] as const;
export async function posts() {
  return (await getCollection('blog')).sort((a,b) => b.data.date.valueOf() - a.data.date.valueOf());
}
export function dateLabel(date: Date) {
  return date.toLocaleDateString('en-US', { month: 'long', day: 'numeric', year:'numeric', timeZone: 'UTC' });
}

// Link the exact Dash example described in the reference, as the CLI evolves.
export const dashRevision = 'a3bf47fbec5ff19fd5f1c864878d75ff8a923252';
export const dashSource = repo + '/blob/' + dashRevision + '/';
