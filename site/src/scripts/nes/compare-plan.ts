// Frames are one-based FM2 rows. The left axis is A. B = A + offset.
// Only the overlap is comparable. Never invent an unrecorded startup or tail.
import { maxBytes, type Recording, type Tape } from './movie-source';
import { sha256 } from './digest';

export type Alignment = 'frame' | 'start' | 'victory' | 'manual';
export type PairView = { align: Alignment; offset: number; frame: number; watches: number[] };
export type PairSource = { a: Recording | File; b: Recording | File; view: PairView };
export type InputComparison = {
  first: number;
  last: number;
  offset: number;
  differences: number[];
  runs: { first: number; last: number }[];
};

export function pairAt(tape: Tape, row: number): [number, number] {
  if (!Number.isInteger(row) || row < 1 || row > tape.end) throw Error('Frame outside the recording.');
  // A reviewed ending can require released pads after the final input.
  return [tape.log[2 * row - 2] ?? 0, tape.log[2 * row - 1] ?? 0];
}

export function compareInputs(a: Tape, b: Tape, align: Alignment = 'frame', offset = 0): InputComparison {
  if (align === 'frame') offset = 0;
  if (align === 'start' || align === 'victory') {
    if (!a.record || !b.record)
      throw Error('Align by event only when both movies have a reviewed ' + align + ' frame.');
    offset = b.record[align] - a.record[align];
  }
  const first = Math.max(1, 1 - offset);
  const last = Math.min(a.end, b.end - offset);
  if (!Number.isInteger(offset) || first > last) throw Error('This offset leaves no overlapping frames.');
  const differences: number[] = [];
  const runs: InputComparison['runs'] = [];
  for (let row = first; row <= last; row++) {
    const [x, y] = pairAt(a, row);
    const [u, v] = pairAt(b, row + offset);
    if (x === u && y === v) continue;
    differences.push(row);
    const run = runs.at(-1);
    if (run && run.last + 1 === row) run.last = row;
    else runs.push({ first: row, last: row });
  }
  return { first, last, offset, differences, runs };
}

function publicMovie(id: string | null, catalog: Recording[]) {
  const record = catalog.find((m) => m.id === id);
  if (!record) throw Error('Select two recordings in this game’s run table.');
  return record;
}

function parseView(align: unknown, offset: unknown, frame: unknown, watches: unknown): PairView {
  if (align !== 'frame' && align !== 'manual' && align !== 'start' && align !== 'victory') {
    throw Error('Unknown alignment. Choose Frame, Start, Victory or a manual offset.');
  }
  if (typeof offset !== 'number' || !Number.isInteger(offset) || Math.abs(offset) > 100_899) {
    throw Error('Use a whole number of frames for the offset.');
  }
  if (typeof frame !== 'number' || !Number.isInteger(frame) || frame < 1 || frame > 100_900) {
    throw Error('Choose a positive whole frame number.');
  }
  if (
    !Array.isArray(watches) ||
    watches.length > 8 ||
    new Set(watches).size !== watches.length ||
    watches.some((n) => !Number.isInteger(n) || n < 0 || n > 0x7ff)
  ) {
    throw Error('Choose up to eight different RAM addresses from $0000 to $07FF.');
  }
  return { align, offset: align === 'manual' ? offset : 0, frame, watches };
}

/** Resolve public IDs only. Neither URLs nor paths from an import are ever fetched. */
export function readLink(search: string, catalog: Recording[]): PairSource | null {
  const params = new URLSearchParams(search);
  if (!params.has('a') && !params.has('b')) return null;
  const a = publicMovie(params.get('a'), catalog),
    b = publicMovie(params.get('b'), catalog);
  const watch = params.get('watch');
  const watches = watch
    ? watch.split(',').map((value) => (/^[a-f\d]{1,4}$/i.test(value) ? parseInt(value, 16) : NaN))
    : [];
  const view = parseView(
    params.get('align') ?? 'frame',
    Number(params.get('offset') ?? 0),
    Number(params.get('frame') ?? 1),
    watches,
  );
  return { a, b, view };
}

export function writeLink(a: Tape, b: Tape, input: PairView): string | null {
  if (!a.record || !b.record) return null;
  const { align, offset, frame, watches } = parseView(input.align, input.offset, input.frame, input.watches);
  const q = new URLSearchParams({ a: a.record.id, b: b.record.id, align, frame: String(frame) });
  if (align === 'manual') q.set('offset', String(offset));
  if (watches.length)
    q.set('watch', watches.map((n) => n.toString(16).toUpperCase().padStart(4, '0')).join(','));
  return '?' + q.toString();
}

export const maxSessionBytes = 12 * 1024 * 1024;
const schema = 'lemurs.nes.compare.v1';

function source(tape: Tape) {
  if (tape.record) return { id: tape.record.id, sha256: tape.sha };
  let binary = '';
  for (let i = 0; i < tape.bytes.length; i += 0x4000) {
    binary += String.fromCharCode(...tape.bytes.subarray(i, i + 0x4000));
  }
  return { fm2: btoa(binary), sha256: tape.sha };
}

/** Keep local FM2s portable. A session contains no ROM, RAM, pixels or local paths. */
export function exportSession(a: Tape, b: Tape, input: PairView) {
  const view = parseView(input.align, input.offset, input.frame, input.watches);
  return JSON.stringify({ schema, a: source(a), b: source(b), view }, null, 2) + '\n';
}

async function readSource(raw: unknown, catalog: Recording[], side: string) {
  if (!raw || typeof raw !== 'object' || !('sha256' in raw) || typeof raw.sha256 !== 'string') {
    throw Error('Missing recording identity for ' + side + '.');
  }
  if ('id' in raw && typeof raw.id === 'string' && !('fm2' in raw)) {
    const movie = publicMovie(raw.id, catalog);
    if (movie.sha !== raw.sha256) throw Error('The published recording for ' + side + ' changed.');
    return movie;
  }
  if (
    !('fm2' in raw) ||
    'id' in raw ||
    typeof raw.fm2 !== 'string' ||
    raw.fm2.length > 4 * Math.ceil(maxBytes / 3)
  ) {
    throw Error('Expected one FM2 of up to 4MiB for ' + side + '.');
  }
  let binary: string;
  try {
    binary = atob(raw.fm2);
  } catch {
    throw Error('Invalid FM2 encoding for ' + side + '.');
  }
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  if (bytes.length > maxBytes || (await sha256(bytes)) !== raw.sha256) {
    throw Error('Recording ' + side + ' does not match its SHA-256.');
  }
  return new File([bytes], side + '.fm2');
}

export async function importSession(text: string, catalog: Recording[]): Promise<PairSource> {
  if (text.length > maxSessionBytes) throw Error('Choose a comparison file of 12MiB or less.');
  let data: unknown;
  try {
    data = JSON.parse(text);
  } catch {
    throw Error('Choose a valid Lemurs comparison JSON file.');
  }
  if (
    !data ||
    typeof data !== 'object' ||
    !('schema' in data) ||
    data.schema !== schema ||
    !('view' in data) ||
    !('a' in data) ||
    !('b' in data)
  ) {
    throw Error('Unknown NES comparison file version.');
  }
  if (
    !data.view ||
    typeof data.view !== 'object' ||
    !('align' in data.view) ||
    !('offset' in data.view) ||
    !('frame' in data.view) ||
    !('watches' in data.view)
  ) {
    throw Error('Missing alignment, frame or watches.');
  }
  const view = parseView(data.view.align, data.view.offset, data.view.frame, data.view.watches);
  const a = await readSource(data.a, catalog, 'A');
  const b = await readSource(data.b, catalog, 'B');
  return { a, b, view };
}

/** A marked confirmation row is a released sample, not a recorded input. */
export function exportCsv(a: Tape, b: Tape, comparison: InputComparison) {
  const lines = [
    'frame_a,frame_b,a_p1,a_p2,b_p1,b_p2,xor_p1,xor_p2,a_p2_connected,b_p2_connected,a_recorded,b_recorded',
  ];
  for (let row = comparison.first; row <= comparison.last; row++) {
    const other = row + comparison.offset;
    const [x, y] = pairAt(a, row),
      [u, v] = pairAt(b, other);
    lines.push(
      [
        row,
        other,
        x,
        y,
        u,
        v,
        x ^ u,
        y ^ v,
        +a.connected,
        +b.connected,
        +(row <= a.rows),
        +(other <= b.rows),
      ].join(','),
    );
  }
  return lines.join('\n') + '\n';
}
