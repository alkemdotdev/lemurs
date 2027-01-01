import { boot } from '../../lib/nes/engine';
import { MovieInputs, MoviePlayer } from '../../lib/nes/generated/debugger.js';
import type { MovieCommand, MovieReply, ReadMovie, ReadResult } from './movie-protocol';

type Load = Extract<MovieCommand, { type: 'load' }>;
let ready: Promise<void> | undefined;
let loading: Load | undefined;
let player: MoviePlayer | undefined;
let pending: { id: number; target?: number; lastProgress?: number } | undefined;

// Yield between slices without paying the nested timer delay thousands of
// times on a long movie. Only the latest request can resume the machine.
const turns = new MessageChannel();
let queued = false;
turns.port1.onmessage = () => {
  queued = false;
  advance();
};

function fail(error: unknown) {
  if (!pending) return;
  const message = error instanceof Error ? error.message : String(error);
  postMessage({ type: 'error', id: pending.id, message } satisfies MovieReply);
  pending = undefined;
}

function advance() {
  if (!pending || loading) return;
  const { id, target, lastProgress } = pending;
  try {
    if (!player) throw new Error('Load a recording first.');
    if (target !== undefined) {
      // The CLI allows up to 900 neutral rows to confirm an ending.
      const end = player.length() + 900;
      if (!Number.isInteger(target) || target < 1 || target > end) {
        throw new Error(`Choose a movie row from 1 to ${end}.`);
      }
      if (lastProgress === undefined) player.rewindTo(target);
      player.seekTo(Math.min(target, player.row() + 12));
      const row = player.row();
      if (row < target) {
        const now = performance.now();
        if (lastProgress === undefined || now - lastProgress >= 100) {
          pending.lastProgress = now;
          postMessage({ type: 'progress', id, row, target } satisfies MovieReply);
        }
        if (!queued) {
          queued = true;
          turns.port2.postMessage(null);
        }
        return;
      }
    }
    const screen = player.rgba(), ram = player.ram();
    const reply: MovieReply = { type: 'frame', id, row: player.row(), screen, ram };
    postMessage(reply, { transfer: [screen.buffer, ram.buffer] });
    pending = undefined;
  } catch (error) {
    fail(error);
  }
}

async function load(command: Load) {
  loading = command;
  player?.free();
  player = undefined;
  try {
    await (ready ??= boot());
  } catch (error) {
    if (loading !== command) return;
    ready = undefined;
    loading = undefined;
    fail(error);
    return;
  }
  if (loading !== command) return;
  loading = undefined;
  try {
    player = new MoviePlayer(command.rom, command.movie);
    advance();
  } catch (error) {
    fail(error);
  }
}

async function read(bytes: Uint8Array) {
  try {
    await (ready ??= boot());
    const raw = new MovieInputs(bytes);
    try {
      const checksum = Array.from(raw.romChecksum(), b => b.toString(16).padStart(2, '0')).join('');
      const log = raw.inputs();
      postMessage({ type:'inputs', log, connected:raw.pad2Connected(), checksum } satisfies ReadResult,
        { transfer:[log.buffer] });
    } finally { raw.free(); }
  } catch (error) {
    postMessage({ type:'error', message:String(error) } satisfies ReadResult);
  }
}

self.onmessage = ({ data }: MessageEvent<MovieCommand | ReadMovie>) => {
  if (data.type === 'read') return void read(data.movie);
  pending = { id: data.id, target: data.type === 'pause' ? undefined : data.row };
  if (data.type === 'load') void load(data);
  else if (!loading) advance();
};
