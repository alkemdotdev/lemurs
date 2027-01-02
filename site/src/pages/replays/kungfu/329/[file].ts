import type { APIRoute } from 'astro';
import { expandInputs } from '../../../../../../Lemurs/NES/Games/KungFu/Book/inputs';
import text from '../../../../../../Lemurs/NES/Games/KungFu/Book/Inputs/reverse.csv?raw';
import checker from '../../../../../../Lemurs/NES/Games/KungFu/Independent/quicknes.py?raw';
import splits from '../../../../../../Lemurs/NES/Games/KungFu/splits.json';
import { recording } from '../../../../../../Lemurs/NES/Games/KungFu/First330/movie';

const { pad } = expandInputs({
  text, end: recording('reverse').last, hash: splits.ReverseJump.padsSha256,
}, 'reverse');
const files = {
  'kung-fu-329.pads': { data: pad, type: 'application/octet-stream' },
  'kung-fu-329.csv': { data: text, type: 'text/csv; charset=utf-8' },
  'quicknes.py': { data: checker, type: 'text/plain; charset=utf-8' },
};

export function getStaticPaths() {
  return Object.keys(files).map(file => ({ params: { file } }));
}

export const GET: APIRoute = ({ params }) => {
  const file = params.file;
  if (!file || !Object.hasOwn(files, file)) return new Response(null, { status: 404 });
  const { data, type } = files[file as keyof typeof files];
  return new Response(data, { headers: {
    'Content-Type': type, 'Content-Disposition': 'attachment; filename="'+file+'"',
  } });
};
