import type { Tape } from './movie-source';
import type { Command, Request, Progress, Reply, Result, PairSnapshot } from './compare-protocol';
export { readTape, type Recording, type Tape } from './movie-source';
export type { Snapshot, PairSnapshot, Progress } from './compare-protocol';
export * from './compare-plan';

type Pending = {
  id: number;
  resolve: (result: Result) => void;
  reject: (error: Error) => void;
  progress?: Progress;
};

/** A single request owns both frames. A superseded seek cannot resolve just
 * one side, or replace a newer pair with old pixels after a long restore. */
export class ComparisonPlayer {
  private readonly worker = new Worker(new URL('./compare-worker.ts', import.meta.url), { type: 'module' });
  private serial = 0;
  private pending?: Pending;
  private closed = false;

  constructor(rom: Uint8Array, a: Tape, b: Tape) {
    this.worker.onmessage = ({ data }: MessageEvent<Reply>) => {
      const source = this.pending;
      if (!source || source.id !== data.id) return;
      if (data.type === 'progress') {
        source.progress?.(data.row, data.target);
        return;
      }
      this.pending = undefined;
      if (data.type === 'error') source.reject(Error(data.message));
      else source.resolve(data);
    };
    this.worker.onerror = this.worker.onmessageerror = () => {
      this.pending?.reject(Error('The NES comparison stopped. Reopen the ROM to try again.'));
      this.pending = undefined;
      this.close();
    };
    this.worker.postMessage({
      type: 'load',
      rom,
      a: { bytes: a.bytes, end: a.end },
      b: { bytes: b.bytes, end: b.end },
    } satisfies Command);
  }

  private request(op: Request, progress?: Progress): Promise<Result> {
    if (this.closed) return Promise.reject(Error('The comparison player is closed.'));
    this.cancel();
    return new Promise((resolve, reject) => {
      const id = ++this.serial;
      this.pending = { id, resolve, reject, progress };
      this.worker.postMessage({ ...op, id } satisfies Command);
    });
  }

  async seek(a: number, b: number, progress?: Progress): Promise<PairSnapshot> {
    const reply = await this.request({ type: 'seek', a, b }, progress);
    if (reply.type !== 'frame') throw Error('The comparison did not return both frames.');
    return reply.data;
  }

  /** Include both endpoints. A difference is observed only at a frame
   * boundary. A null result says nothing about writes within a frame. */
  async firstRamDiff(first: number, last: number, offset: number, progress?: Progress, address?: number) {
    const reply = await this.request({ type: 'scan', first, last, offset, address }, progress);
    if (reply.type !== 'difference') throw Error('No RAM comparison result.');
    return reply.row;
  }

  cancel() {
    if (!this.pending) return;
    this.pending.reject(new DOMException('Comparison cancelled.', 'AbortError'));
    this.pending = undefined;
    this.worker.postMessage({ type: 'cancel' } satisfies Command);
  }

  close() {
    this.cancel();
    this.worker.terminate();
    this.closed = true;
  }
}
