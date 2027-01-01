import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import sheets from '../../../../../Lemurs/NES/Games/KungFu/frames/index.json';
import { chapters, ending } from '../../../../../Lemurs/NES/Games/KungFu/film/chapters';

// Publish named native pictures only. No raw captures or controller files.
const stills = [
  ...chapters.flatMap(c => [c.poster, ...c.stills.map(([frame]) => frame)]),
  ...ending.map(([frame]) => frame), 486, 487, 1771, 4312, 7343, 9893, 12961, 12964, 12966,
];
const files = new Set([
  ...Object.values(sheets).flat(),
  ...stills.map(frame => 'still-' + frame + '.webp'), 'miss-12964.webp',
]);
export function getStaticPaths() {
  return Array.from(files, name => {
    if (!/^[a-z]+-[0-9]+\.webp$/.test(name)) throw new Error('Unexpected Kung Fu sheet: '+name);
    return { params: { file: name.slice(0, -5) } };
  });
}

export async function GET({params}: {params:{file:string}}) {
  const file = params.file + '.webp';
  if (!files.has(file)) return new Response('Not found', { status: 404 });
  const bytes = await readFile(join('../Lemurs/NES/Games/KungFu/frames', file));
  return new Response(new Uint8Array(bytes), { headers:{'Content-Type':'image/webp'} });
}
