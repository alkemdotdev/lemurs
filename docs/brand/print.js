// Keep chapter destinations in the PDF, but never export local asset paths.
const assets = Array.from(document.querySelectorAll('a[href^="assets/"]'),
  a => [a, a.getAttribute('href')])
window.addEventListener('beforeprint', () => {
  for (const [a] of assets) a.removeAttribute('href')
})
window.addEventListener('afterprint', () => {
  for (const [a, href] of assets) a.setAttribute('href', href)
})
