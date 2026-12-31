import { Machine } from '../../lib/nes/engine';
import { MAX_FRAMES } from './protocol';

// Entry n holds both pads for the transition from boundary n to n + 1.
// Keep checkpoints at exact instruction boundaries after a frame transition.
export class Timeline {
  private machine: Machine;
  private readonly inputs = new Uint16Array(MAX_FRAMES);
  private readonly checkpoints = new Map<number, Machine>();
  private readonly capacity: number;
  private stride = initialStride;
  private held?: number;
  private partial = false;
  frame = 0;
  length = 0;

  constructor(private readonly rom: Uint8Array, pads?: Uint8Array, pads2?: Uint8Array) {
    this.length = Math.max(pads?.length ?? 0, pads2?.length ?? 0);
    if (this.length > MAX_FRAMES) throw new Error(`Recordings can hold up to ${MAX_FRAMES} frames.`);
    for (let n = 0; n < this.length; n++) {
      this.inputs[n] = (pads?.[n] ?? 0) | ((pads2?.[n] ?? 0) << 8);
    }
    this.machine = new Machine(rom);
    // Allow room for the frame buffer and machine state in addition to the image.
    const mib = 1024 * 1024;
    this.capacity = Math.floor(32 * mib / (mib + rom.byteLength));
  }

  reset() {
    const initial = new Machine(this.rom);
    this.free();
    this.machine = initial;
    this.frame = this.length = 0;
    this.held = undefined;
    this.partial = false;
    this.stride = initialStride;
  }

  free() {
    this.machine.free();
    this.discardAfter(0);
  }

  private discardAfter(frame: number) {
    for (const [at, checkpoint] of this.checkpoints) {
      if (at > frame || at % this.stride !== 0) {
        checkpoint.free();
        this.checkpoints.delete(at);
      }
    }
  }

  private checkpoint() {
    if (this.frame % this.stride !== 0 || this.checkpoints.has(this.frame)) return;
    // Thin the whole history evenly so the first minutes stay cheap to revisit.
    if (this.checkpoints.size >= this.capacity) {
      this.stride *= 2;
      this.discardAfter(this.length);
      if (this.frame % this.stride !== 0) return;
    }
    this.checkpoints.set(this.frame, this.machine.clone());
  }

  setPad(p1: number, p2: number) {
    if (![p1, p2].every(value => Number.isInteger(value) && value >= 0 && value <= 255)) {
      throw new Error('Each controller needs one input byte.');
    }
    this.held = p1 | (p2 << 8);
  }

  // Seek ignores breakpoints. The worker runs the remaining frames in small
  // batches. An instruction inside frame n must rewind to reach boundary n.
  startSeek(target: number) {
    if (!Number.isInteger(target) || target < 0 || target > MAX_FRAMES) {
      throw new Error(`Choose a frame from 0 to ${MAX_FRAMES}.`);
    }
    this.held = undefined;
    const canContinue = this.frame < target || (this.frame === target && !this.partial);
    let best = canContinue ? this.frame : -1;
    let saved: Machine | undefined;
    for (const [at, checkpoint] of this.checkpoints) {
      if (at <= target && at > best) {
        best = at;
        saved = checkpoint;
      }
    }
    if (!saved && best >= 0) return;
    const restored = saved ? saved.clone() : new Machine(this.rom);
    this.machine.free();
    this.machine = restored;
    this.frame = Math.max(best, 0);
    this.partial = false;
  }

  advance(mode: 'instruction' | 'frame' | 'seek', pc = -1, ram = -1): string | undefined {
    if (this.frame >= MAX_FRAMES) return limit;
    const n = this.frame;
    // Lock the input on the first instruction. Changing it invalidates every
    // later checkpoint even when the current instruction hits a breakpoint.
    if (!this.partial) {
      // A button pressed while seeking applies when playback resumes.
      const recorded = n < this.length ? this.inputs[n] : 0;
      const input = mode === 'seek' ? recorded : this.held ?? recorded;
      if (n < this.length && input !== this.inputs[n]) {
        this.discardAfter(n);
        this.length = n;
      }
      this.inputs[n] = input;
    }
    const p1 = this.inputs[n] & 255, p2 = this.inputs[n] >> 8;
    let stop = 0;
    if (mode === 'instruction') this.machine.instruction(p1, p2);
    else stop = this.machine.frame(p1, p2, pc, ram);
    this.frame = this.machine.registers().frame;
    this.partial = this.frame === n;
    if (this.frame !== n + 1 && !(this.partial && (stop || mode === 'instruction'))) {
      throw new Error(`Expected frame ${n + 1}, received frame ${this.frame}.`);
    }
    if (!this.partial) {
      this.length = Math.max(this.length, this.frame);
      this.checkpoint();
    }
    if (stop === 1) return `PC reached ${hex(pc)}.`;
    if (stop === 2) return `RAM changed at ${hex(ram)}.`;
    if (this.frame === MAX_FRAMES) return limit;
  }

  snapshot() {
    const input = this.inputs[this.partial ? this.frame : this.frame - 1] ?? 0;
    const disassembly = this.machine.disassembly();
    return {
      ...this.machine.registers(),
      length: this.length,
      replay: this.held === undefined && this.frame < this.length,
      pad: input & 255, pad2: input >> 8,
      disassembly, instruction: disassembly[0],
      ram: this.machine.ram(), screen: this.machine.rgba(),
    };
  }
}

const initialStride = 60;
const limit = `Reached the recording limit of ${MAX_FRAMES} frames.`;
const hex = (address: number) => '$' + address.toString(16).toUpperCase().padStart(4, '0');
