import { sha256 } from './digest';
import type { ReadMovie, ReadResult } from './movie-protocol';

export interface Recording {
  id: string;
  title: string;
  sha: string;
  url: string;
  rows: number;
  start: number;
  victory: number;
  prompt?: number;
}
export interface Tape {
  sha: string;
  bytes: Uint8Array;
  log: Uint8Array;
  connected: boolean;
  record?: Recording;
  rows: number;
  end: number;
  second: number;
}
export const maxBytes = 4 * 1024 * 1024;

async function download(record: Recording, signal: AbortSignal) {
  const response = await fetch(record.url, { signal, credentials: 'omit', referrerPolicy: 'no-referrer' });
  if (!response.ok || !response.body) throw Error('Recording unavailable. Open a local FM2 instead.');
  const reader = response.body.getReader();
  const bytes = new Uint8Array(maxBytes);
  let at = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    if (at + value.length > maxBytes) {
      await reader.cancel();
      throw Error('The public recording exceeds 4MiB.');
    }
    bytes.set(value, at);
    at += value.length;
  }
  return bytes.slice(0, at);
}

export function newPlayer() {
  return new Worker(new URL('./movie-worker.ts', import.meta.url), { type: 'module' });
}

// Reuse this worker for video. The browser loads one WASM asset, and large
// FM2 files never have to be parsed on the page's rendering thread.
function decode(player: Worker, bytes: Uint8Array, signal: AbortSignal) {
  return new Promise<Extract<ReadResult, { type: 'inputs' }>>((resolve, reject) => {
    const cancel = () => {
      player.onmessage = player.onerror = null;
      reject(signal.reason);
    };
    signal.addEventListener('abort', cancel, { once: true });
    player.onerror = () => {
      signal.removeEventListener('abort', cancel);
      reject(Error('Could not start the NES player.'));
    };
    player.onmessage = ({ data }: MessageEvent<ReadResult>) => {
      signal.removeEventListener('abort', cancel);
      player.onmessage = player.onerror = null;
      if (data.type === 'error') reject(Error(data.message));
      else resolve(data);
    };
    player.postMessage({ type: 'read', movie: bytes } satisfies ReadMovie);
  });
}

/** Public and local FM2s follow exactly the same parser and cartridge checks.
 * A single-movie replay keeps the decoder worker for subsequent video. */
export async function readTape(
  source: Recording | File,
  catalog: Recording[],
  checksum: string,
  signal: AbortSignal,
  reuse?: Worker,
): Promise<Tape> {
  signal.throwIfAborted();
  if (source instanceof File && source.size > maxBytes) throw Error('Choose an FM2 of 4MiB or less.');
  const bytes =
    source instanceof File ? new Uint8Array(await source.arrayBuffer()) : await download(source, signal);
  const sha = await sha256(bytes);
  if (!(source instanceof File) && sha !== source.sha) {
    throw Error('The recording differs from its published SHA-256. Playback stopped.');
  }
  // A movie can be scored in two categories. A chosen public ID pins its
  // category. An ambiguous local file has no selected scoring rule.
  const matches = catalog.filter((m) => m.sha === sha);
  const record = source instanceof File ? (matches.length === 1 ? matches[0] : undefined) : source;
  signal.throwIfAborted();
  const player = reuse ?? newPlayer();
  try {
    const decoded = await decode(player, bytes, signal);
    signal.throwIfAborted();
    if (decoded.checksum !== checksum)
      throw Error('The FM2 identifies a different cartridge. Check the game and revision.');
    const { log, connected } = decoded;
    const rows = log.length / 2;
    if (record && rows !== record.rows) throw Error('Movie length differs from the reviewed input.');
    const second = log.findIndex((value, i) => i % 2 === 1 && value !== 0);
    return {
      bytes,
      log,
      connected,
      record,
      rows,
      sha,
      second: (second + 1) / 2,
      end: Math.max(rows, record?.prompt ? record.prompt + 1 : 0),
    };
  } finally {
    if (!reuse) player.terminate();
  }
}
