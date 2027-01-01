// All rows count from 1 on the Skim movie clock. A replacement changes only
// the listed port-one byte. Ranges cover the replayed lead-in and consequence.
export const trials = {
  skim: { first: 1, last: 14256, edits: [] },
  turn: {
    first: 1740,
    last: 2219,
    edits: [
      [1799, 128, 64],
      [1800, 128, 64],
    ],
  },
  boomerang: { first: 4215, last: 5310, edits: [[4278, 130, 128]] },
  giant: { first: 7285, last: 7585, edits: [[7340, 66, 64]] },
  wizard: {
    first: 9815,
    last: 10410,
    edits: [
      [9857, 0, 1],
      [9858, 1, 0],
    ],
  },
  final: { first: 12815, last: 13569, edits: [[12959, 66, 64]] },
  early: { first: 12937, last: 13155, edits: [[12958, 66, 64]] },
} as const;
export const sheets = 16;
export const clock = [3579546, 59561] as const;
export const fields = ['pad', 'floorIndex', 'mode', 'lives', 'health', 'boss', 'x', 'fraction'];

export type Trace = {
  version: number;
  first: number;
  last: number;
  movieRows: number;
  startup: number;
  width: number;
  height: number;
  rate: number[];
  palette: string;
  gameSha256: string;
  padsThroughLastSha256: string;
  ramFromRow2Sha256: string;
  rgbaSha256: string;
  fields: string[];
  rows: number[][];
};
export type Track = Trace & { images: string[] };
export type Replays = Record<keyof typeof trials, Track>;
