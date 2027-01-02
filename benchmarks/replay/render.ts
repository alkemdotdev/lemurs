// Rebuild all release figures from the reviewed aggregate profiles with Node 24.
import { readFileSync, writeFileSync } from 'node:fs';
import { readProfile, render } from '../../infra/profile_charts.ts';

type Run = { id: string; name: string; pictures: number; seconds: number[] };
type Samples = { name: string; total: number; io: number; video: number; bus: number; cpu: number };
const root = import.meta.dirname;
const read = (name: string) => JSON.parse(readFileSync(root + '/' + name, 'utf8'));
const save = (name: string, svg: string) => writeFileSync(root + '/' + name, svg);
const { runs, samples }: { runs: Run[]; samples: Samples[] } = read('measurements.json');
const ink = '#30221f',
  dark = '#211b19',
  paper = '#d7bf9e',
  cream = '#f0d6ad';
const teal = '#34565b',
  red = '#792f24',
  gold = '#c18f45';
const n = (x: number) => x.toLocaleString('en-US');
const fmt = (x: number) => +x.toFixed(2);
const esc = (x: string) => x.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
const label = (x: number, y: number, text: string, size = 18, fill = ink, end = false, bold = false) =>
  `<text x="${fmt(x)}" y="${y}" font-size="${size}" fill="${fill}" text-anchor="${end ? 'end' : 'start'}" font-weight="${bold ? 700 : 400}">${esc(text)}</text>`;
const rect = (x: number, y: number, w: number, h: number, color: string) =>
  `<rect x="${fmt(x)}" y="${y}" width="${fmt(w)}" height="${h}" fill="${color}"/>`;
function page(title: string, caption: string, description: string, h: number, content: string) {
  return `<svg xmlns="http://www.w3.org/2000/svg" width="1080" height="${h}" viewBox="0 0 1080 ${h}" role="img" aria-labelledby="heading description" font-family="Chivo,Arial,sans-serif">
<title id="heading">${esc(title)} · ${esc(caption)}</title>
<desc id="description">${esc(description)}</desc>
${rect(0, 0, 1080, h, paper)}${rect(0, 0, 1080, 110, dark)}
<g font-family="Fraunces,Georgia,serif">${label(36, 52, title, 38, cream, false, true)}</g>
${label(37, 88, caption, 19, cream)}
${[gold, '#b46233', '#a54636', '#793f49', '#425f65'].map((c, i) => rect(i * 216, 110, 216, 6, c)).join('')}
${content}
</svg>\n`;
}

function throughput() {
  const hz = 39_375_000 / 655_171;
  const x = (v: number) => 236 + v * 36;
  let body =
    label(36, 159, 'Category', 18, ink, false, true) + label(1044, 159, 'Median speed', 18, ink, true, true);
  for (const tick of [0, 5, 10, 15]) {
    const color = tick === 10 ? red : ink;
    body += label(x(tick) - 10, 159, tick === 10 ? '10× goal' : tick + '×', 18, color, false, tick === 10);
    body += `<path d="M${x(tick)} 172V444" stroke="${color}" opacity="${tick === 10 ? 1 : 0.25}" stroke-width="${tick === 10 ? 2 : 1}" stroke-dasharray="4 4"/>`;
  }
  for (const [i, r] of runs.entries()) {
    if (r.seconds.length !== 3 || r.seconds.some((t) => t <= 0))
      throw Error('Expected three full replay times');
    const speeds = r.seconds.map((t) => r.pictures / t / hz).sort((a, b) => a - b);
    const [lo, med, hi] = speeds;
    const y = 204 + 94 * i;
    body += label(36, y, r.name, 23, ink, false, true) + label(36, y + 26, n(r.pictures) + ' frames', 17);
    body += rect(x(0), y - 21, x(med) - x(0), 24, teal);
    body += rect(x(10) - 1, y - 21, 2, 24, cream);
    // Preserve horizontal values, even when two trials differ by less than a pixel.
    body += rect(x(lo), y + 26, x(hi) - x(lo), 2, ink);
    for (const [j, v] of speeds.entries()) {
      const lift = Math.abs(x(v) - x(med)) < 14 ? (j - 1) * 14 : 0;
      body += `<circle cx="${fmt(x(v))}" cy="${y + 27 + lift}" r="${j === 1 ? 6 : 5}" fill="${j === 1 ? red : paper}" stroke="${ink}" stroke-width="2"/>`;
    }
    body +=
      label(1044, y, med.toFixed(2) + '×', 30, teal, true, true) +
      label(1044, y + 26, (med * hz).toFixed(1) + ' frames/s', 18, ink, true);
  }
  body +=
    rect(36, 458, 1008, 1, ink) +
    label(36, 493, 'Bars show the median speed. Dots mark the three runs in each category.', 19);
  body += label(
    36,
    523,
    '1× real time ≈ 60.1 frames/s · Timing includes startup and finish checks on an Apple M3 Max.',
    17,
  );
  return page(
    'Super Mario Bros. replay speed by category',
    'NTSC NES · Lemurs native · Full video · Three runs per category',
    'Speed relative to the NES, including startup and finish checks. ' +
      runs
        .map((r) => {
          const seconds = r.seconds.slice().sort((a, b) => a - b)[1];
          return (
            r.name + ' averaged ' + (r.pictures / seconds / hz).toFixed(2) + '× real time in the median run.'
          );
        })
        .join(' '),
    550,
    body,
  );
}

function eventDrivenReplay() {
  const data: { frames: number; native: number[]; eventDriven: number[] } = read('batch-times.json');
  function median(times: number[]) {
    if (times.length !== 4 || times.some((s) => !Number.isFinite(s) || s <= 0))
      throw Error('Expected four positive times in seconds');
    const sorted = [...times].sort((a, b) => a - b);
    return (sorted[1] + sorted[2]) / 2;
  }
  const base = median(data.native);
  const candidate = median(data.eventDriven);
  let body =
    label(36, 158, 'Engine', 19, ink, false, true) +
    label(257, 158, 'Median wall time', 19, ink, false, true) +
    label(1044, 158, 'vs. native', 19, ink, true, true) +
    rect(36, 172, 1008, 1, ink);
  for (const [i, secs] of [base, candidate].entries()) {
    const y = 223 + i * 81;
    const color = i === 0 ? ink : teal;
    body +=
      label(36, y, i === 0 ? 'Lemurs native' : 'Lemurs event-driven', 20, ink, false, true) +
      rect(257, y - 21, 474 * secs / Math.max(base, candidate), 24, color) +
      label(861, y, secs.toFixed(3) + 's', 23, color, true, true) +
      label(1044, y, (base / secs).toFixed(2) + '×', 28, color, true, true) +
      label(1044, y + 24, (data.frames / secs).toFixed(1) + ' frames/s', 17, ink, true);
  }
  body +=
    rect(36, 347, 1008, 1, ink) +
    label(36, 381, 'Four runs per engine · ' + n(data.frames) + ' frames per run · Apple M3 Max', 19) +
    label(36, 411, 'Includes startup, movie decoding, full video, Lean finish checks and profile output.', 17);
  return page(
    'Super Mario Bros. Any% replay time',
    'NTSC NES · Full video · Lemurs native = 1.00×',
    'The event-driven engine ran at ' + (base / candidate).toFixed(2) + '× the speed of the native engine.',
    439, body,
  );
}

function hotspots() {
  const labels = ['Send every frame to Lean', 'Send frames only for finish checks'];
  const colors = [red, teal, gold, '#683443', '#74635a'];
  let body = '';
  for (const [i, s] of samples.entries()) {
    const y = 172 + i * 92;
    body +=
      label(36, y, labels[i], 22, ink, false, true) + label(1044, y, n(s.total) + ' samples', 19, ink, true);
    let x = 36;
    [s.io, s.video, s.bus, s.cpu, s.total - s.io - s.video - s.bus - s.cpu].forEach((value, j) => {
      const w = (1008 * value) / s.total;
      body += rect(x, y + 13, w, 32, colors[j]);
      if (w > 90)
        body += label(
          x + 10,
          y + 36,
          ((100 * value) / s.total).toFixed(1) + '%',
          18,
          j === 2 ? ink : cream,
          false,
          true,
        );
      x += w;
    });
  }
  const names = ['Data transfer', 'Video rendering', 'Bus', 'CPU', 'Other'];
  body += rect(36, 336, 1008, 1, ink);
  body +=
    label(36, 370, 'Sampled task', 18, ink, false, true) +
    label(660, 370, 'Every frame', 18, ink, true, true) +
    label(1044, 370, 'Finish frames only', 18, ink, true, true);
  for (const [i, name] of names.entries()) {
    const y = 404 + 32 * i;
    body += rect(36, y - 14, 14, 14, colors[i]) + label(64, y, name, 19);
    samples.forEach((s, j) => {
      const value = [s.io, s.video, s.bus, s.cpu, s.total - s.io - s.video - s.bus - s.cpu][i];
      body += label(
        j === 0 ? 660 : 1044,
        y,
        n(value) + ' samples · ' + ((100 * value) / s.total).toFixed(1) + '%',
        19,
        ink,
        true,
      );
    });
  }
  body += rect(36, 555, 1008, 1, ink);
  body += label(
    36,
    589,
    'Both runs render every frame. Each bar shows the share of stack samples by task over 5s.',
    18,
  );
  body += label(
    36,
    617,
    'Samples include waiting. The two runs used different readers and replay windows.',
    17,
  );
  return page(
    'Super Mario Bros. Warpless emulator activity',
    'NTSC NES · Lemurs native · Video transfer for all frames vs. finish frames only',
    'Both runs render every frame. Each 5s sample window includes waiting. ' +
      samples
        .map(
          (s, i) =>
            labels[i] + '. Data transfer accounted for ' + n(s.io) + ' of ' + n(s.total) + ' samples.',
        )
        .join(' '),
    644,
    body,
  );
}

// Each full-video profile comes from the middle end-to-end trial of three.
// The older Warpless filename is linked from existing reports.
export function figures() {
  const output: Record<string, string> = { 'speed.svg': throughput(), 'hotspots.svg': hotspots() };
  const ids = { any: 'ratnes', 'no-ace': 'M1715', warpless: 'M3728' };
  for (const [key, id] of Object.entries(ids)) {
    const run = runs.find((r) => r.id === id);
    for (const headless of [false, true]) {
      const stem = headless ? key + '-headless' : key;
      const profile = readProfile(read(stem + '.json'));
      if (
        profile.recording !== id ||
        profile.pictures !== run?.pictures ||
        profile.engine !== 'native' ||
        profile.headless !== headless
      )
        throw Error('Wrong recording, frame count or mode for ' + stem);
      const report = render(profile, headless ? 'single' : 'median');
      const prefix = stem === 'warpless' ? '' : stem + '-';
      output[prefix + 'timeline.svg'] = report.timeline;
      output[prefix + 'breakdown.svg'] = report.breakdown;
    }
  }
  output['slow-run.svg'] = render(read('slow-run.json'), 'earlier').timeline;
  const sample = readProfile(read('event-driven-any.json'));
  if (sample.recording !== 'ratnes' || sample.engine !== 'event-driven' || sample.headless ||
      sample.pictures !== read('batch-times.json').frames) throw Error('Mismatched event-driven Any% profile');
  const { timeline, breakdown } = render(sample, 'single');
  output['event-driven-any-timeline.svg'] = timeline;
  output['event-driven-any-breakdown.svg'] = breakdown;
  output['event-driven-any.svg'] = eventDrivenReplay();
  return output;
}

if (import.meta.main) {
  for (const [name, svg] of Object.entries(figures())) save(name, svg);
}
