// Do not export local asset links into the printable PDF.
const assetLinks = Array.from(document.querySelectorAll<HTMLAnchorElement>('a[href^="/brand/assets/"], a[href^="/_astro/"]'),
  link => [link, link.getAttribute('href')] as const);
window.addEventListener('beforeprint', () => {
  for (const [link] of assetLinks) link.removeAttribute('href');
});
window.addEventListener('afterprint', () => {
  for (const [link, href] of assetLinks) if (href !== null) link.setAttribute('href', href);
});
document.querySelector<HTMLButtonElement>('[data-print]')?.addEventListener('click', () => window.print());
