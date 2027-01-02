export type Snapshot = { row: number; screen: Uint8Array; ram: Uint8Array };
export type PairSnapshot = { a: Snapshot; b: Snapshot; changed: number[] };
export type Progress = (row: number, target: number) => void;

type Movie = { bytes: Uint8Array; end: number };
export type Request =
  | { type: 'seek'; a: number; b: number }
  | { type: 'scan'; first: number; last: number; offset: number; address?: number };
export type Command =
  { type: 'load'; rom: Uint8Array; a: Movie; b: Movie } | { type: 'cancel' } | (Request & { id: number });

export type Result = { type: 'frame'; data: PairSnapshot } | { type: 'difference'; row: number | null };
export type Reply = { id: number } & (
  Result | { type: 'progress'; row: number; target: number } | { type: 'error'; message: string }
);
