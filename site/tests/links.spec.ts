import { expect, test, type APIResponse } from '@playwright/test';
import { readdir } from 'node:fs/promises';
import { join, relative, sep } from 'node:path';

// Discover every built page, including pages outside the main navigation.
async function builtPages(dir: string, root = dir): Promise<string[]> {
  const entries = await readdir(dir, { withFileTypes: true });
  const pages = await Promise.all(entries.map(async entry => {
    const file = join(dir, entry.name);
    if (entry.isDirectory()) return builtPages(file, root);
    if (entry.name !== 'index.html') return [];
    const path = relative(root, dir).split(sep).join('/');
    return [`/${path}${path ? '/' : ''}`];
  }));
  return pages.flat();
}

test('built pages have working local links and fragments', async ({ page, request, baseURL }) => {
  test.setTimeout(60_000);
  const routes = await builtPages('dist');
  expect(routes).toContain('/');
  const origin = new URL(baseURL!).origin;
  const documents = new Map<string, { links: string[]; ids: string[] }>();
  const failures: string[] = [];
  // Most of the reference pages are both a route and a link target.
  // Fetch each unique URL once, including its query string.
  const checked = new Map<string, Promise<APIResponse>>();
  function fetchRoute(path: string) {
    let pending = checked.get(path);
    if (!pending) {
      pending = request.get(new URL(path,origin).href);
      checked.set(path,pending);
    }
    return pending;
  }
  const queue = [...routes];
  while (queue.length) {
    const route = queue.shift()!;
    if (documents.has(route)) continue;
    const response = await fetchRoute(route);
    if (!response.ok()) { failures.push(`${route}: HTTP ${response.status()}`); continue; }
    const html = await response.text();
    const document = await page.evaluate(text => {
      const doc = new DOMParser().parseFromString(text, 'text/html');
      return {
        links: Array.from(doc.querySelectorAll('a[href]'), a => a.getAttribute('href')!),
        ids: Array.from(doc.querySelectorAll('[id], a[name]'), el => el.id || el.getAttribute('name')!),
      };
    }, html);
    documents.set(route, document);
    for (const href of document.links) {
      const url = new URL(href, new URL(route, origin));
      if (url.origin !== origin || !['http:', 'https:'].includes(url.protocol)) continue;
      const target = url.pathname + url.search;
      const status = (await fetchRoute(target)).status();
      if (status < 200 || status >= 400) failures.push(`${route} -> ${href}: HTTP ${status}`);
      else if (url.hash && !documents.has(url.pathname)) queue.push(url.pathname);
    }
  }
  for (const [route, document] of documents) {
    for (const href of document.links) {
      const url = new URL(href, new URL(route, origin));
      if (url.origin !== origin || !url.hash) continue;
      const target = documents.get(url.pathname);
      const id = decodeURIComponent(url.hash.slice(1));
      if (target && !target.ids.includes(id)) failures.push(`${route} -> ${href}: missing fragment`);
    }
  }
  expect(failures, failures.join('\n')).toEqual([]);
});
