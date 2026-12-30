import { getCollection } from 'astro:content';

export const repo = 'https://github.com/alkemdotdev/lemurs';
export const game = '/games/nes/switchback/';
export const story = game + 'boost-timing/';
export const sections = [
  ['/games/', 'Games'], ['/blog/', 'Blog'], ['/guide/', 'Guide'], ['/docs/', 'Docs'],
];
export const pageLinks = [
  [game, 'Switchback for the NES', 'Compare both routes, replay the race and inspect controller inputs.'],
  [story, 'Switchback — Boost past all three hazards', 'See how one racing tick changes the first landing.'],
  ['/guide/', 'Get started with Lemurs', 'Step through a replay and compare two runs.'],
  ['/guide/contribute/', 'Contribute to Lemurs', 'Check a change and get a pull request reviewed.'],
  ['/docs/', 'Lemurs reference', 'Explore the tools, clock conventions and models.'],
  ['/docs/replay/', 'Switchback replay data', 'Inspect a recorded frame, input masks, progress and timer values.'],
  ['/docs/lean/', 'Lean — When can Dash skip drawing?', 'Inspect an executable model, a proof and a counterexample.'],
  ['/docs/rust/', 'Rust — Run a game check', 'Use the command line and the workspace library.'],
  ['/style/', 'Lemurs style manual', 'Explore the Ember palette, type, game art and writing.'],
  ['/style/reference/', 'Ember quick reference', 'Print the one-page reference for Lemurs.'],
] as const;
export async function posts() {
  return (await getCollection('blog')).sort((a,b) => b.data.date.valueOf() - a.data.date.valueOf());
}
export function dateLabel(date: Date) {
  return date.toLocaleDateString('en-US', { month: 'long', day: 'numeric', year:'numeric', timeZone: 'UTC' });
}

// Link the exact Dash example described in the reference, even if the proposal changes.
export const dashRevision = 'd834cd3e9e45d9bd955d56ada937f9216e75be6e';
export const dashSource = repo + '/blob/' + dashRevision + '/';
