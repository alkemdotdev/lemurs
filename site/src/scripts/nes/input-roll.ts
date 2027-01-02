// The same horizontal axis drives both the button grid and hit testing.
// The playhead stays centered while the overview spans the whole overlap.
import { pairAt, type Tape, type InputComparison } from './compare-data';

const buttons = ['A', 'B', 'Select', 'Start', 'Up', 'Down', 'Left', 'Right'];
const format = (n: number) => n.toLocaleString('en-US');
const gold = '#efbb60';

export function changedButtons(a: Tape, b: Tape, frame: number, offset: number) {
  const left = pairAt(a, frame),
    right = pairAt(b, frame + offset);
  const names = [0, 1].flatMap((p) => {
    const changed = buttons.filter((_, i) => (left[p] ^ right[p]) & (1 << i));
    return changed.length ? ['P' + (p + 1) + ' ' + changed.join(' + ')] : [];
  });
  return names.length ? 'Different · ' + names.join(' · ') : 'Same buttons';
}

function drawing(canvas: HTMLCanvasElement) {
  const width = canvas.clientWidth,
    height = canvas.clientHeight;
  const scale = Math.min(3, window.devicePixelRatio || 1);
  if (canvas.width !== Math.round(width * scale)) canvas.width = Math.round(width * scale);
  if (canvas.height !== Math.round(height * scale)) canvas.height = Math.round(height * scale);
  const ctx = canvas.getContext('2d')!;
  ctx.setTransform(scale, 0, 0, scale, 0, 0);
  ctx.clearRect(0, 0, width, height);
  return { ctx, width, height };
}

export function drawOverview(canvas: HTMLCanvasElement, plan: InputComparison) {
  const { ctx, width, height } = drawing(canvas);
  const step = width / (plan.last - plan.first + 1);
  ctx.fillStyle = '#bf6c4d';
  for (const run of plan.runs) {
    ctx.fillRect(
      (run.first - plan.first) * step,
      4,
      Math.max(1, (run.last - run.first + 1) * step),
      height - 8,
    );
  }
}

const gutter = 56;

export function columnAt(canvas: HTMLCanvasElement, x: number, center: number, columns: number) {
  const rect = canvas.getBoundingClientRect();
  const hit = Math.floor(((x - rect.left - gutter) * columns) / (rect.width - gutter));
  return hit < 0 || hit >= columns ? undefined : center + hit - Math.floor(columns / 2);
}

export function drawRoll(
  canvas: HTMLCanvasElement,
  a: Tape,
  b: Tape,
  plan: InputComparison,
  row: number,
  port: number,
  columns: number,
) {
  const { ctx, width, height } = drawing(canvas);
  const mid = Math.floor(columns / 2);
  const dx = (width - gutter) / columns;
  const yStart = 32,
    dy = (height - yStart) / buttons.length;
  const step = Math.ceil(62 / dx);
  ctx.font = '500 14px Chivo, sans-serif';
  ctx.textBaseline = 'middle';
  ctx.textAlign = 'right';
  for (let i = 0; i < buttons.length; i++) {
    ctx.fillStyle = '#e6cda6';
    ctx.fillText(buttons[i], gutter - 10, yStart + (i + 0.43) * dy);
  }
  ctx.fillStyle = '#bca789';
  ctx.fillText('A row', gutter - 10, 14);
  ctx.textAlign = 'center';
  const gap = Math.min(2, dx / 6);
  const lane = (dy - 6) / 2;
  for (let col = 0; col < columns; col++) {
    const frame = row + col - mid;
    if (frame < plan.first || frame > plan.last) continue;
    const x = gutter + dx * col;
    const center = col === mid;
    const sx = x + dx / 2;
    if (center) {
      ctx.fillStyle = '#694e2c';
      ctx.fillRect(x - 2, yStart - 5, dx + 4, height - yStart + 5);
    }
    if (center || ((col - mid) % step === 0 && sx > gutter + 22 && sx < width - 22)) {
      ctx.fillStyle = center ? gold : '#c4ac8f';
      ctx.fillText(format(frame), sx, 14);
    }
    const first = pairAt(a, frame)[port],
      second = pairAt(b, frame + plan.offset)[port];
    for (let i = 0; i < buttons.length; i++) {
      const y = yStart + i * dy;
      const mask = 1 << i;
      const onA = first & mask,
        onB = second & mask;
      const off = center ? '#3a2a20' : '#3c332e';
      ctx.fillStyle = onA ? '#f1a175' : off;
      ctx.fillRect(x, y, dx - gap, lane);
      ctx.fillStyle = onB ? '#8ac3c7' : off;
      ctx.fillRect(x, y + lane + 1, dx - gap, lane);
      if (onA !== onB) {
        ctx.strokeStyle = gold;
        ctx.lineWidth = Math.min(1.5, dx / 3);
        ctx.strokeRect(x, y - 1, dx - gap, 2 * lane + 3);
      }
    }
  }
  canvas.setAttribute(
    'aria-label',
    'Controller ' +
      (port + 1) +
      ' input chart, frames ' +
      Math.max(plan.first, row - mid) +
      ' to ' +
      Math.min(plan.last, row + mid) +
      ' of run A. ' +
      changedButtons(a, b, row, plan.offset) +
      '.',
  );
}
