import type { AstroComponentFactory } from 'astro/runtime/server/index.js';
import { z } from 'astro/zod';

export const gameA = {
  href: '/nes/games/kungfu/articles/kungfu-tas-gamea-3m29s372ms/',
  date: '2027-01-02',
  title: 'Walkthrough of Kung Fu (NES) — Game A TAS in 3:29.372',
  summary: 'Airborne knife hits on floors 1 and 3 helped us clear Game A 220 frames faster than the published TAS by eien86 and Phil.',
};

export const wizardTime = {
  href: '/blog/kung-fu-wizard-time/',
  title: 'Kung Fu — Skip the Wizard and finish in 3:58.840',
  summary: 'Run right as the double vanishes and jump over the last fireball to finish 528 frames ahead of our first Wizard skip.',
};

export const firstSub = {
  href: '/blog/kung-fu-sub-330/',
  title: 'Kung Fu — How a knife jump broke 3:30',
  summary: 'We waited 22 frames on floor 3, took a lethal hit in midair and finished our first sub-3:30 tool-assisted run in 3:29.921.',
};

export const series = {
  href: '/blog/kung-fu/',
  title: 'Taking apart Kung Fu on the NES',
  summary: 'We traced a five-floor speedrun back to the instructions that read the controller, move Thomas and decide when a hit lands.',
};
const record = z.object({
  title: z.string().min(1), summary: z.string().min(1),
  frame: z.number().int().min(1).max(14256), alt: z.string().min(1),
});
type Part = { chapter: z.infer<typeof record>; default: AstroComponentFactory };
const content = import.meta.glob<Part>('../../../Lemurs/NES/Games/KungFu/Book/[a-z]*.astro', { eager: true });
const order = ['program', 'boot', 'display', 'inputs', 'jump', 'spacing', 'spawns', 'knife', 'bosses', 'score', 'stairs', 'proof', 'barrier', 'pass'];
export const chapters = order.map((slug, i) => {
  const entry = Object.entries(content).find(([path]) => path.endsWith('/' + slug + '.astro'))?.[1];
  if (!entry) throw new Error('Missing Kung Fu chapter ' + slug);
  const chapter = record.parse(entry.chapter);
  return { ...chapter, slug, id: 'kung-fu-' + slug, part: i+1,
    href: '/blog/kung-fu-' + slug + '/', Body: entry.default };
});
