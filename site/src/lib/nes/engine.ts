import init, { Core } from './generated/debugger.js';

// The worker loads the bundled module. Tests can supply the same bytes directly.
export async function boot(bytes?: Uint8Array<ArrayBuffer>) {
  await init(bytes ? { module_or_path: bytes } : undefined);
}

export class Machine {
  private readonly core: Core;

  constructor(source: Uint8Array | Core) {
    this.core = source instanceof Core ? source : new Core(source);
  }

  clone() { return new Machine(this.core.checkpoint()); }
  free() { this.core.free(); }
  instruction(p1: number, p2: number) { this.core.instruction(p1, p2); }
  frame(p1: number, p2: number, pc = -1, watch = -1) {
    return this.core.frame(p1, p2, pc, watch);
  }

  ram() { return this.core.ram(); }
  rgba() { return this.core.rgba(); }
  peek(address: number) { return this.core.peek(address); }
  disassembly() { return this.core.disassembly(); }

  // Copy native fields into a plain object before transferring a snapshot.
  registers() {
    const view = this.core.registers();
    const { pc, a, x, y, p, sp, cycles, frame, scanline, dot, ctrl, mask, status } = view;
    view.free();
    return { pc, a, x, y, p, sp, cycles, frame, scanline, dot, ctrl, mask, status };
  }
}
