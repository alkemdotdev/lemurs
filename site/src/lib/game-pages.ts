import type { AstroComponentFactory } from 'astro/runtime/server/index.js';
import { z } from 'astro/zod';
import { readRecords } from './records';

const slug = z.string().regex(/^[a-z0-9]+(?:-[a-z0-9]+)*$/);
const text = z.string().trim().min(1);
const overview = z.object({
  title: text, summary: text, system: text, publisher: text, year: z.number().int(),
  articles: z.record(slug, text),
  legacyFrameArticle: slug.optional(),
  links: z.record(text, z.string().regex(/^(https:\/\/|\/[a-z])/)),
}).strict();
type Article = { default: AstroComponentFactory; title?: string; summary: string; wide?: boolean };

const info = import.meta.glob('../../../Lemurs/*/Games/*/overview.json', { eager: true, import: 'default' });
const tables = import.meta.glob('../../../Lemurs/*/Games/*/runs.json', { eager: true, import: 'default' });
const replays = import.meta.glob<AstroComponentFactory | undefined>('../../../Lemurs/*/Games/*/replay.astro', { eager: true, import: 'default' });
const covers = import.meta.glob<AstroComponentFactory>('../../../Lemurs/*/Games/*/cover.astro', { eager: true, import: 'default' });
const features = import.meta.glob<AstroComponentFactory | undefined>('../../../Lemurs/*/Games/*/Feature.astro', { eager: true, import: 'default' });
const articles = import.meta.glob<Article>('../../../Lemurs/*/Games/*/articles/*.astro', { eager: true });

export const gamePages = Object.entries(info).map(([path, raw]) => {
  const folder = path.slice(0, -'overview.json'.length);
  const [platform, , gameId] = folder.split('/').slice(-4);
  const params = { platform: slug.parse(platform.toLowerCase()), game: slug.parse(gameId.toLowerCase()) };
  const href = '/games/' + params.platform + '/' + params.game + '/';
  const game = overview.parse(raw);
  const entries = Object.entries(game.articles).map(([key, label]) => {
    const article = articles[folder + 'articles/' + key + '.astro'];
    if (!article?.summary?.trim()) throw new Error(path + ': missing article summary for ' + key);
    const title = text.parse(article.title ?? game.title + ' — ' + label);
    return { key, label, href: href + 'articles/' + key + '/', title,
      summary: article.summary, wide: article.wide, Body: article.default };
  });
  const legacy = entries.find(a => a.key === game.legacyFrameArticle);
  if (game.legacyFrameArticle && !legacy) throw new Error(path + ': unknown frame article');
  const rawTable = tables[folder + 'runs.json'];
  const ledger = rawTable === undefined ? undefined : readRecords(rawTable);
  return { ...game, params, href, articles: entries, legacy, ledger,
    Replay: replays[folder + 'replay.astro'],
    Cover: covers[folder + 'cover.astro'], Feature: features[folder + 'Feature.astro'] };
});
