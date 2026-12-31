// Include the URL so a short game ID such as "smb1" finds its full title.
export function linkMatches(query: string) {
  const words = query.trim().toLowerCase().split(/\s+/);
  return (link: HTMLAnchorElement) => {
    const text = (link.textContent + ' ' + link.pathname).toLowerCase();
    return words.every(word => text.includes(word));
  };
}
