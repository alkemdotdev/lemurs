// Rows count from 1, including the idle startup row. Each reply identifies
// the request it serves so a newer scrub can supersede an in-flight frame.
export type MovieCommand =
  | { type: 'load'; id: number; rom: Uint8Array; movie: Uint8Array; row: number }
  | { type: 'seek'; id: number; row: number }
  | { type: 'pause'; id: number };

export type MovieReply =
  | { type: 'frame'; id: number; row: number; screen: Uint8Array; ram: Uint8Array }
  | { type: 'progress'; id: number; row: number; target: number }
  | { type: 'error'; id: number; message: string };

// Read controller inputs before the user chooses a cartridge.
export type ReadMovie = { type: 'read'; movie: Uint8Array };
export type ReadResult =
  | { type: 'inputs'; log: Uint8Array; connected: boolean; checksum: string }
  | { type: 'error'; message: string };
