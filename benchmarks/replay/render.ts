// Rebuild the two release figures and the measured batch charts with Node 24.
import { readFileSync, writeFileSync } from 'node:fs';
import { render } from '../../infra/profile_charts.ts';

type Run = { name: string; pictures: number; seconds: number[] };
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
function page(title: string, caption: string, h: number, content: string) {
  return `<svg xmlns="http://www.w3.org/2000/svg" width="1080" height="${h}" viewBox="0 0 1080 ${h}" role="img" aria-labelledby="heading" font-family="Chivo,Arial,sans-serif">
<title id="heading">${esc(title)} · ${esc(caption)}</title>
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
    label(36, 159, 'Category', 18, ink, false, true) +
    label(1044, 159, 'Median speed', 18, ink, true, true);
  for (const tick of [0, 5, 10, 15]) {
    const color = tick === 10 ? red : ink;
    body += label(
      x(tick) - 10,
      159,
      tick === 10 ? '10× goal' : tick + '×',
      18,
      color,
      false,
      tick === 10,
    );
    body += `<path d="M${x(tick)} 172V444" stroke="${color}" opacity="${tick === 10 ? 1 : 0.25}" stroke-width="${tick === 10 ? 2 : 1}" stroke-dasharray="4 4"/>`;
  }
  for (const [i, r] of runs.entries()) {
    if (r.seconds.length !== 3 || r.seconds.some((t) => t <= 0))
      throw Error('Expected three full replay times');
    const speeds = r.seconds.map((t) => r.pictures / t / hz).sort((a, b) => a - b);
    const [lo, med, hi] = speeds;
    const y = 204 + 94 * i;
    body +=
      label(36, y, r.name, 23, ink, false, true) + label(36, y + 26, n(r.pictures) + ' pictures', 17);
    body += rect(x(0), y - 21, x(med) - x(0), 24, teal);
    body += rect(x(10) - 1, y - 21, 2, 24, cream);
    body += rect(x(lo), y + 20, x(hi) - x(lo), 3, ink);
    body += speeds
      .map(
        (v, j) =>
          `<circle cx="${fmt(x(v))}" cy="${y + 21.5}" r="${j === 1 ? 7 : 5}" fill="${j === 1 ? red : paper}" stroke="${ink}" stroke-width="2"/>`,
      )
      .join('');
    body +=
      label(1044, y, med.toFixed(2) + '×', 30, teal, true, true) +
      label(1044, y + 26, (med * hz).toFixed(1) + ' frames/s', 18, ink, true);
  }
  body +=
    rect(36, 458, 1008, 1, ink) +
    label(36, 493, 'Bars show median speed. Dots show the three timed runs, including slower runs.', 19);
  body += label(
    36,
    523,
    'One movie per process · NTSC ≈ 60.1 frames/s · Built binaries · Includes startup and finish checks',
    17,
  );
  return page(
    'Super Mario Bros. replay speed',
    'Native engine · Lean timing and finish checks · Apple M3 Max',
    550,
    body,
  );
}

function hotspots() {
  const colors = [red, teal, gold, '#683443', '#74635a'];
  let body = '';
  for (const [i, s] of samples.entries()) {
    const y = 172 + i * 92;
    body +=
      label(36, y, s.name, 22, ink, false, true) +
      label(1044, y, n(s.total) + ' samples', 19, ink, true);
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
  const names = ['Pipe I/O', 'Video', 'Bus', 'CPU', 'Other'];
  body += rect(36, 336, 1008, 1, ink);
  body +=
    label(36, 370, 'Top stack frame', 18, ink, false, true) +
    label(660, 370, 'Every picture', 18, ink, true, true) +
    label(1044, 370, 'Finish checks', 18, ink, true, true);
  for (const [i, name] of names.entries()) {
    const y = 404 + 32 * i;
    body += rect(36, y - 14, 14, 14, colors[i]) + label(64, y, name, 19);
    samples.forEach((s, j) => {
      const value = [s.io, s.video, s.bus, s.cpu, s.total - s.io - s.video - s.bus - s.cpu][i];
      body += label(
        j === 0 ? 660 : 1044,
        y,
        n(value) + ' · ' + ((100 * value) / s.total).toFixed(1) + '%',
        19,
        ink,
        true,
      );
    });
  }
  body += rect(36, 555, 1008, 1, ink);
  body += label(36, 589, 'Two 5s samples of native workers in Warpless. Both render every pixel.', 18);
  body += label(
    36,
    617,
    'Different readers and replay windows. Shares include waiting and depend on compiler inlining.',
    17,
  );
  return page(
    'Where the native worker spent time',
    'Full video export for comparison and selective video export for timing',
    644,
    body,
  );
}

save('speed.svg', throughput());
save('hotspots.svg', hotspots());
const example = render(read('warpless.json'));
save('timeline.svg', example.timeline);
save('breakdown.svg', example.breakdown);
save('slow-run.svg', render(read('slow-run.json')).timeline);
