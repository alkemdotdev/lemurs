import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import recording from '../../../lib/switchback';

// Publish only the images named by the two runs. Other game files stay out of dist.
export function getStaticPaths() {
  return Object.values(recording.runs).flatMap(run => run.sheets.map(path => {
    const file = path.split('/').at(-1)!;
    if (!/^(delayed|immediate)-[1-9][0-9]*\.png$/.test(file)) throw new Error('Invalid frame sheet: '+path);
    return { params: { file: file.slice(0,-4) } };
  }));
}

export async function GET({params}: {params:{file:string}}) {
  const bytes = await readFile(join('../Lemurs/NES/Games/Switchback/frames',params.file+'.png'));
  return new Response(new Uint8Array(bytes), {headers:{'Content-Type':'image/png'}});
}
