import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import recording from '../../../lib/switchback';

// Publish only the images named by the two runs. Other game files stay out of dist.
export function getStaticPaths() {
  return Object.values(recording.runs).flatMap(run => run.sheets.map(path => {
    const file = path.split('/').at(-1)!;
    if (!/^(delayed|immediate)-[1-9][0-9]*\.webp$/.test(file)) throw new Error('Invalid frame sheet: '+path);
    return { params: { file: file.replace(/\.webp$/, '') } };
  }));
}

export async function GET({params}: {params:{file:string}}) {
  if (!getStaticPaths().some(path => path.params.file === params.file)) {
    return new Response('Not found', { status: 404 });
  }
  const bytes = await readFile(join('../Lemurs/NES/Games/Switchback/frames',params.file+'.webp'));
  return new Response(new Uint8Array(bytes), {headers:{'Content-Type':'image/webp'}});
}
