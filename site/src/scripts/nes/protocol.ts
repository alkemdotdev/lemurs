export const MAX_FRAMES = 36_000;

// Commands and snapshots share a sequence number so a late frame from a
// previous play or seek need not overwrite a newer user action.
export type Command = { id?: number } & (
  | { type: 'load'; bytes: Uint8Array; pads?: Uint8Array; pads2?: Uint8Array }
  | { type: 'reset' | 'pause' | 'frame' | 'instruction' }
  | { type: 'seek'; frame: number }
  | { type: 'play'; speed: number }
  | { type: 'breakpoints'; pc: number[]; ram: number[] }
  | { type: 'pad'; mask: number; mask2?: number }
);

export interface Snapshot {
  type: 'snapshot';
  id?: number;
  frame: number;
  length: number;
  running: boolean;
  seeking: boolean;
  replay: boolean;
  screen: Uint8Array;
  ram: Uint8Array;
  pad: number;
  pad2: number;
  pc: number;
  a: number;
  x: number;
  y: number;
  sp: number;
  p: number;
  cycles: number;
  scanline: number;
  dot: number;
  ctrl: number;
  mask: number;
  status: number;
  instruction: string;
  disassembly: string[];
  reason?: string;
}

export type Reply = Snapshot | { type: 'error'; id?: number; message: string };
