import type { AstroComponentFactory } from 'astro/runtime/server/index.js';
import registry from '../generated/registry.json';

type Article = { default: AstroComponentFactory; title: string; summary: string };
type Platform = {
  directory: string;
  display_name: string;
  site?: { summary: string; articles: string[] };
  engines: Record<string, { display_name: string; adapter: string; aliases: string[] }>;
};
const bodies = import.meta.glob<Article>('../../../Lemurs/*/articles/*.astro', { eager: true });
const hardware = import.meta.glob<AstroComponentFactory>('../../../Lemurs/*/Hardware.astro', { eager: true, import: 'default' });
const platforms: Record<string, Platform> = registry.platforms;

export const platformPages = Object.entries(platforms).flatMap(([slug, p]) => {
  if (!p.site) return [];
  const href = '/' + slug + '/';
  const root = '../../../' + p.directory + '/';
  const articles = p.site.articles.map(key => {
    const body = bodies[root + 'articles/' + key + '.astro'];
    if (!body?.title || !body.summary) throw Error('Missing platform article metadata for ' + slug + '/' + key);
    return { key, href: href + 'articles/' + key + '/', title: body.title, summary: body.summary, Body: body.default };
  });
  return [{ slug, href, title: p.display_name, summary: p.site.summary, articles, engines: p.engines, Hardware: hardware[root + 'Hardware.astro'] }];
});
