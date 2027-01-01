// The website and Rust plots use the same checked samples, including slow trials.
import scroll from '../../../benchmarks/nesemu/example/scroll/raw.json';
import background from '../../../benchmarks/nesemu/example/background/raw.json';
import sprites from '../../../benchmarks/nesemu/example/sprites/raw.json';
import headless from '../../../benchmarks/nesemu/example/headless/raw.json';

type Engine = {
  name: string;
  kind: string;
  compared_frames?: number;
  samples: {elapsed_ns: number; width: number; height: number; audio_frames: number; video_format: string}[];
};
type Report = {
  workload: string;
  frames: number;
  rounds: number;
  baseline: string;
  cpu: string;
  commit: string;
  dirty: boolean;
  rom_sha256: string;
  engines: Engine[];
};

function median(engine: Engine, rounds: number) {
  const times = engine.samples.map(s => s.elapsed_ns).sort((a,b) => a-b);
  if (times.length !== rounds || !times.length || times.some(t => !Number.isSafeInteger(t) || t <= 0))
    throw Error('Invalid NES timings for ' + engine.name);
  return (times[Math.floor((rounds - 1)/2)] + times[Math.floor(rounds/2)]) / 2;
}

function workload(id: string, title: string, test: string, summary: string, report: Report) {
  const reference = report.engines.find(e => e.name === report.baseline);
  if (!reference || report.baseline !== 'TetaNES 1.0.0' || report.dirty ||
      report.workload !== 'ntsc-' + id + '-v1' || report.commit !== scroll.commit ||
      report.frames !== scroll.frames || report.rounds !== scroll.rounds || report.cpu !== scroll.cpu)
    throw Error('Wrong NES measurements for ' + id);
  const base = median(reference, report.rounds);
  const rows = report.engines.map(engine => {
    const time = median(engine, report.rounds);
    const ratio = base / time;
    // Match the SVG's logarithmic scale. A twofold speed difference always
    // spans the same distance to the left or right of the TetaNES line.
    const length = Math.abs(Math.log2(ratio));
    const format = engine.samples[0].video_format;
    const state = id === 'headless';
    if (engine.samples.some(s => s.width !== (state ? 0 : 256) || s.height !== (state ? 0 : 240)
        || s.video_format !== format || (s.audio_frames > 0) !== (engine.kind === 'libretro')))
      throw Error('Inconsistent output for ' + engine.name);
    const name = engine.name.startsWith('Lemurs ') ? engine.name : engine.name.split(' ')[0];
    return {
      name, version: engine.name, group:engine.kind, format, ratio, length,
      fps:(report.frames * 1e9 / time).toLocaleString('en-US',{minimumFractionDigits:1,maximumFractionDigits:1}),
      compared:engine.compared_frames ?? 0,
    };
  });
  const order = ['TetaNES', 'Lemurs batched', 'Lemurs native', 'Lemurs Lean', 'BloodNES'];
  const raw = rows.filter(r => r.group === 'native').sort((a,b) => order.indexOf(a.name)-order.indexOf(b.name));
  const rgb = rows.filter(r => r.group === 'libretro');
  const blood = raw.find(r => r.name === 'BloodNES');
  if (id === 'headless' ? (blood || rgb.length || report.rom_sha256 !== scroll.rom_sha256)
      : (blood?.compared !== Math.min(report.frames,600) || blood.format !== 'PPU'))
    throw Error('Check BloodNES coverage for ' + id);
  return {id,title,test,summary,raw,rgb,compared:blood?.compared ?? 0};
}

export const cases = [
  workload('scroll','Combined','Scrolling with 64 sprites','The background scrolls one pixel per frame. Each sprite moves two pixels to the left.',scroll),
  workload('background','Background','Scrolling background only','The cartridge scrolls the track and skips sprite transfers.',background),
  workload('sprites','Sprites','64 moving sprites only','The cartridge moves 64 sprites and switches the background off.',sprites),
  workload('headless','Headless','Scrolling with 64 sprites, no video','The combined scene runs without drawing. The test reads six bytes of memory after every frame.',headless),
];
export const scale = Math.max(1,...cases.flatMap(c => [...c.raw,...c.rgb].map(r => r.length)));
export const compared = cases.reduce((total,c) => total+c.compared,0);
export const {baseline,frames,rounds,cpu,commit} = scroll;
