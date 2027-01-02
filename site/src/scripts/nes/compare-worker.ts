import { boot } from '../../lib/nes/engine';
import { MoviePlayer } from '../../lib/nes/generated/debugger.js';
import type { Command, Reply, Snapshot } from './compare-protocol';

const chunk = 8;
const windowRows = 16;
type Load = Extract<Command, { type: 'load' }>;
type Job = Extract<Command, { id: number }>;

class Lane {
  readonly player: MoviePlayer;
  private readonly recent = new Map<number, Snapshot>();

  private readonly end: number;

  constructor(rom: Uint8Array, movie: Load['a']) {
    this.end = movie.end;
    this.player = new MoviePlayer(rom, movie.bytes);
    const rows = this.player.length();
    if (!Number.isInteger(movie.end) || movie.end < rows || movie.end > rows + 900) {
      this.player.free();
      throw Error('Invalid ending confirmation window.');
    }
  }

  check(row: number) {
    if (!Number.isInteger(row) || row < 1 || row > this.end) {
      throw Error('Choose a row from 1 to ' + this.end + '.');
    }
  }

  // A bounded window makes reverse stepping cheap even when the nearest
  // emulator checkpoint is far away. The two windows use less than 8MiB.
  async frame(row: number, tick: () => Promise<void>): Promise<Snapshot> {
    const hit = this.recent.get(row);
    if (hit) return hit;
    const start = this.player.row() > row ? Math.max(1, row - windowRows + 1) : row;
    await this.position(start, tick);
    for (let n = start; n <= row; n++) {
      this.player.seekTo(n);
      if (!this.recent.has(n)) {
        if (this.recent.size >= windowRows) this.recent.delete(this.recent.keys().next().value!);
        this.recent.set(n, { row: n, screen: this.player.rgba(), ram: this.player.ram() });
      }
      if (n < row && (n - start + 1) % chunk === 0) await tick();
    }
    return this.recent.get(row)!;
  }

  async position(row: number, tick: () => Promise<void>) {
    this.player.rewindTo(row);
    while (this.player.row() < row) {
      this.player.seekTo(Math.min(row, this.player.row() + chunk));
      if (this.player.row() < row) await tick();
    }
  }
}

// A shared turn lets the browser cancel a long scan between bounded batches.
const channel = new MessageChannel();
let pendingTurn: Promise<void> | undefined;
function yieldTurn() {
  // Multiple scrubs can arrive before the turn fires. All pending jobs must
  // resume so superseded ones can release their frames and exit.
  return (pendingTurn ??= new Promise<void>((resolve) => {
    channel.port1.onmessage = () => {
      pendingTurn = undefined;
      resolve();
    };
    channel.port2.postMessage(null);
  }));
}

let active: Job | undefined;
let ready: Promise<[Lane, Lane]> | undefined;

async function load({ rom, a, b }: Load): Promise<[Lane, Lane]> {
  await boot();
  const left = new Lane(rom, a);
  try {
    return [left, new Lane(rom, b)];
  } catch (error) {
    left.player.free();
    throw error;
  }
}

async function run(job: Job) {
  active = job;
  const { id } = job;
  try {
    if (!ready) throw Error('Open two recordings first.');
    const [a, b] = await ready;
    if (active !== job) return;
    const target = job.type === 'seek' ? job.a : job.last;
    const offset = job.type === 'seek' ? job.b - job.a : job.offset;
    let next = 0;
    const tick = async () => {
      if (performance.now() >= next) {
        next = performance.now() + 100;
        const row = Math.max(0, Math.min(target, a.player.row(), b.player.row() - offset));
        postMessage({ type: 'progress', id, row, target } satisfies Reply);
      }
      await yieldTurn();
      if (active !== job) throw Error('Cancelled.');
    };
    if (job.type === 'seek') {
      a.check(job.a);
      b.check(job.b);
      const left = await a.frame(job.a, tick);
      const right = await b.frame(job.b, tick);
      const changed = [];
      for (let i = 0; i < left.ram.length; i++) if (left.ram[i] !== right.ram[i]) changed.push(i);
      // Clone the two snapshots. Their buffers remain in the rewind window.
      postMessage({ type: 'frame', id, data: { a: left, b: right, changed } } satisfies Reply);
    } else {
      const { first, last, address } = job;
      if (last < first) throw Error('The first frame must not follow the last frame.');
      if (address !== undefined && (!Number.isInteger(address) || address < 0 || address > 2047)) {
        throw Error('Choose a work RAM address from $0000 to $07FF.');
      }
      for (const row of [first, last]) {
        a.check(row);
        b.check(row + offset);
      }
      await a.position(first, tick);
      await b.position(first + offset, tick);
      for (;;) {
        // Keep the 2KiB observations inside the two Rust machines. Only a
        // differing row, an error or a progress update crosses the worker.
        const hit = a.player.firstRamDiff(b.player, Math.min(last, a.player.row() + chunk), address);
        if (hit !== undefined || a.player.row() === last) {
          postMessage({ type: 'difference', id, row: hit ?? null } satisfies Reply);
          break;
        }
        await tick();
      }
    }
  } catch (error) {
    if (active === job) {
      const message = error instanceof Error ? error.message : String(error);
      postMessage({ type: 'error', id, message } satisfies Reply);
    }
  } finally {
    if (active === job) active = undefined;
  }
}

self.onmessage = ({ data }: MessageEvent<Command>) => {
  if (data.type === 'load') {
    if (ready) return;
    ready = load(data);
    // Deliver startup failures with a request ID even if a seek starts later.
    void ready.catch(() => {});
  } else if (data.type === 'cancel') active = undefined;
  else void run(data);
};
