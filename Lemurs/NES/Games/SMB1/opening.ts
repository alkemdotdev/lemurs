import inputs from './opening-inputs.csv?raw';
import comparison from './opening-comparison.csv?raw';

// These are the same two numeric CSVs checked by LeanReplay.lean and Opening.lean.
// Reject a shifted row before it can pair a measurement with the wrong controller.
function rows(csv: string, header: string, limits: number[]) {
  const [columns, ...lines] = csv.trimEnd().split(/\r?\n/);
  if (columns !== header || lines.length !== 365) {
    throw new Error(`Expected ${header} and 365 frames`);
  }
  return lines.map((line, i) => {
    const [frame, ...fields] = line.split(',');
    if (frame !== String(i + 1) || fields.length !== limits.length ||
        fields.some((v, j) => !/^\d+$/.test(v) || Number(v) > limits[j])) {
      throw new Error(`Expected ${header} at frame ${i + 1}, got ${line}`);
    }
    return fields.map(Number);
  });
}

const pads = rows(inputs, 'frame,neutral,right,nostart', [255, 255, 255]);
const samples = rows(comparison, 'frame,neutralX_px,rightX_px,differentPixels_px,differentRamBytes_B',
  [65535, 65535, 256 * 240, 2048]);

function button(mask: number) {
  if (mask === 0) return '';
  if (mask === 8) return 'Start';
  if (mask === 128) return 'Right';
  throw new Error(`Unexpected World 1-1 controller byte ${mask}`);
}

export const frames = samples.map(([neutralX, rightX, pixels, ram], i) => ({
  frame: i + 1,
  neutral: { x: neutralX, held: button(pads[i][0]) },
  right: { x: rightX, held: button(pads[i][1]) },
  ram, pixels, gap: Math.abs(rightX - neutralX),
}));

export const tracks = ['neutral', 'right'] as const;
export const differences = [
  { field: 'ram', label: 'RAM', unit: 'B' },
  { field: 'pixels', label: 'Screen', unit: 'px' },
  { field: 'gap', label: 'X gap', unit: 'px' },
] as const;

export function measure(value: number, unit: 'B' | 'px') {
  return `${value.toLocaleString('en-US')} ${unit}`;
}

// Keep the three first changes in view together, then follow the selected frame.
export function windowAt(frame: number) {
  const first = frame < 298 ? frame : Math.max(298, frame - 10);
  return frames.slice(first - 1, first - 1 + 11);
}
