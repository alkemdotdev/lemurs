// Include the URL so a short game ID such as "smb1" finds its full title.
export function linkMatches(query: string) {
  const words = query.trim().toLowerCase().split(/\s+/);
  return (link: HTMLAnchorElement) => {
    const text = (link.textContent + ' ' + link.pathname).toLowerCase();
    return words.every(word => text.includes(word));
  };
}

// The user can type a whole name or a suffix beginning at a namespace boundary.
// Equal ranks preserve the compiler's source order.
export function declarationRank(name: string, query: string) {
  const key = name.toLowerCase();
  if (key === query) return 0;
  if (key.endsWith('.' + query)) return 1;
  return key.includes(query) ? 2 : 3;
}
