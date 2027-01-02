import type { AstroComponentFactory } from 'astro/runtime/server/index.js';
import { z } from 'astro/zod';
import registry from '../generated/registry.json';
import { readRecords, withCategories } from './records';

const text = z.string().trim().min(1);
const resource = z.string().regex(/^(https:\/\/|\/[a-z])/);
const localPage = z.string().regex(/^\/(?:[a-z0-9]+(?:-[a-z0-9]+)*\/)+$/);
const overview = z.object({
  publisher: text, year: z.number().int(),
  articles: z.array(z.object({ slug: text, display_name: text })).default([]),
  site: z.object({ legacy_frame_article: text.optional() }),
  links: z.record(text, resource).default({}),
  credits: z.array(z.object({ name: text, role: text, source: resource.optional() })).default([]),
});
type Article = { default: AstroComponentFactory; title?: string; summary: string; wide?: boolean; published?: string; image?: string };

const tables = import.meta.glob('../../../Lemurs/*/Games/*/runs.json', { eager: true, import: 'default' });
type ReplayModule = { default: AstroComponentFactory; canCompare?: boolean };
const replays = import.meta.glob<ReplayModule | undefined>('../../../Lemurs/*/Games/*/replay.astro', { eager: true });
const covers = import.meta.glob<AstroComponentFactory>('../../../Lemurs/*/Games/*/cover.astro', { eager: true, import: 'default' });
const features = import.meta.glob<AstroComponentFactory | undefined>('../../../Lemurs/*/Games/*/Feature.astro', { eager: true, import: 'default' });
const articles = import.meta.glob<Article>('../../../Lemurs/*/Games/*/articles/*.astro', { eager: true });

// Registry keys own URLs. The directory only locates the game's components and evidence.
type Listing = { directory: string; display_name: string; summary?: string; site?: { page: string } };
const platforms: Record<string, { display_name: string; site?: object; games: Record<string, Listing> }> = registry.platforms;
export const platformLinks = new Map(Object.entries(platforms)
  .filter(([, platform]) => platform.site).map(([slug]) => [slug, '/' + slug + '/']));
export const gameDirectory = Object.entries(platforms).flatMap(([platform, system]) =>
  Object.entries(system.games).flatMap(([game, raw]) => {
    if (!raw.site) return [];
    const { page } = raw.site;
    const folder = '../../../' + raw.directory + '/';
    const href = page === 'overview' || page === 'custom'
      ? '/' + platform + '/games/' + game + '/' : localPage.parse(page);
    const platformHref = platformLinks.get(platform);
    return [{ params: { platform, game }, title: raw.display_name, system: system.display_name,
      summary: text.parse(raw.summary), href, platformHref, Cover: covers[folder + 'cover.astro'], folder, page, raw }];
  }),
);

// A custom game or a link to a proof has its own destination.
export const gamePages = gameDirectory.filter(g => g.page === 'overview').map(({ raw, folder, ...game }) => {
  const { publisher, year, site, articles: index, links, credits } = overview.parse(raw);
  const entries = index.map(({ slug: key, display_name: label }) => {
    const article = articles[folder + 'articles/' + key + '.astro'];
    if (!article?.summary?.trim()) throw new Error(raw.directory + ': missing article summary for ' + key);
    const title = text.parse(article.title ?? game.title + ' — ' + label);
    return { key, label, href: game.href + 'articles/' + key + '/', title,
      summary: article.summary, wide: article.wide, published: article.published, image: article.image, Body: article.default };
  });
  const legacy = entries.find(a => a.key === site.legacy_frame_article);
  if (site.legacy_frame_article && !legacy) throw new Error(raw.directory + ': unknown frame article');
  const rawTable = tables[folder + 'runs.json'];
  const ledger = rawTable === undefined ? undefined : readRecords(withCategories(rawTable, raw));
  return { ...game, publisher, year, links, credits, articles: entries, legacy, ledger,
    Replay: replays[folder + 'replay.astro']?.default, canCompare: replays[folder + 'replay.astro']?.canCompare,
    Feature: features[folder + 'Feature.astro'] };
});
