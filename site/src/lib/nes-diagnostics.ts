// Normalize the checked-in reports once at build time. Only the drill-down
// endpoint needs individual readings. The page itself uses the totals.
import screens from '../../../benchmarks/nesemu/screens/observations.json';
export const engines = {
  lean: 'Lemurs Lean', native: 'Lemurs native', 'event-driven': 'Lemurs event-driven',
  tetanes: 'TetaNES', bloodnes: 'BloodNES', fceumm: 'FCEUmm', mesen: 'Mesen',
  monsoon: 'Monsoon', 'nes-sim': 'nes-sim', nestopia: 'Nestopia',
  quicknes: 'QuickNES', 'x-nes': 'x-nes', yane: 'YANE',
};
export const suites = {
  suite: {title: 'RAM', count: 68},
  sprites: {title: 'Sprites', count: 16},
  coin: {title: 'AccuracyCoin', count: 147},
};

type RecordHeader = {
  engine: string; revision: string; dirty: boolean; total: number; passed: number;
  max_frames: number;
};
type CartridgeReport = RecordHeader & {
  group: string; manifest_sha256: string; core_sha256?:string;
  cases: {rom: string; rom_sha256: string; status: string; frames?: number; code?: number}[];
};
type CoinReport = RecordHeader & {
  rom_sha256: string; status: string; reason: string | null; frames: number;
  failed: number; skipped: number; missing: number;
  tests: {address: string; status: string; error?: number}[];
};

export type Reading = {result: 'pass' | 'fail' | 'unknown'; label: string; detail?: string};
type Results = {readings: Reading[]; note?: string};
type Group = {tests: string[]; results: Record<string, Results>};
export type Diagnostics = Record<string, Group>;

const reports = import.meta.glob<CartridgeReport | CoinReport>(
  '../../../benchmarks/nesemu/diagnostics/*/*.json', {eager: true, import: 'default'}
);
const reason: Record<string,string> = {
  'blocked': 'Blocked', 'frame-timeout': 'Frame limit',
  'no-ram': 'No RAM access', 'no-reset': 'Reset unavailable',
  'unsupported-mapper': 'Unsupported mapper', 'run-error': 'Run error',
  'process-timeout': 'Time limit', 'invalid-result': 'Invalid result',
};
const number = (value: number) => value.toLocaleString('en-US');

function reading(row: CartridgeReport['cases'][number]): Reading {
  const frame = row.frames && 'Frame ' + number(row.frames);
  if (row.status === 'pass' && frame) return {result:'pass', label:'Pass', detail:frame};
  if (row.status === 'diagnostic-failed' && frame && row.code !== undefined)
    return {result:'fail', label:'Fail · $'+row.code.toString(16).toUpperCase().padStart(2,'0'), detail:frame};
  if (!Object.hasOwn(reason, row.status)) throw Error('Unexpected result for ' + row.rom);
  return {result:'unknown', label:reason[row.status], detail:frame || undefined};
}

function accuracy(report: CoinReport, tests:string[]): Results {
  const fail = () => Error('Inconsistent AccuracyCoin report for ' + report.engine);
  const frame = 'frame ' + number(report.frames);
  if (report.missing === tests.length) {
    const labels: Record<string,string> = {
      'no-start': 'No start', 'no-stable-result': 'No stable result',
      'frame-limit': 'Frame limit', 'worker-error': 'Worker stopped',
    };
    if (report.tests.length || report.passed || report.failed || report.skipped ||
        !report.reason || !Object.hasOwn(labels, report.reason)) throw fail();
    return {note:labels[report.reason]+' at '+frame, readings:tests.map(()=>({result:'unknown',label:'No verdict'}))};
  }
  if (report.tests.length !== tests.length || report.missing !== 0 ||
      report.tests.filter(t=>t.status==='fail').length !== report.failed ||
      report.tests.filter(t=>t.status==='skip').length !== report.skipped) throw fail();
  const readings = report.tests.map((test,i):Reading=>{
    if (test.address !== tests[i]) throw fail();
    if (test.status === 'pass') return {result:'pass',label:'Pass'};
    if (test.status === 'skip') return {result:'unknown',label:'Skipped'};
    if (test.status === 'fail' && test.error !== undefined)
      return {result:'fail',label:'Fail',detail:'Error '+test.error};
    throw fail();
  });
  return {note:'Finished on '+frame, readings};
}

export const diagnostics: Diagnostics = {};
for (const [suite,{count}] of Object.entries(suites)) {
  const load = (engine:string) => {
    const file = '../../../benchmarks/nesemu/diagnostics/'+suite+'/'+engine+'.json';
    const r = reports[file];
    if (!r || r.engine !== engine || r.dirty !== false || r.total !== count || !/^[0-9a-f]{40}$/.test(r.revision))
      throw Error('Missing or invalid report at '+file);
    return r;
  };
  const ref = load('lean');
  const tests = 'cases' in ref
    ? ref.cases.map(row=>row.rom.replace('/rom_singles/','/').replace(/\.nes$/,''))
    : ref.tests.map(row=>row.address);
  if (new Set(tests).size!==count || tests.length!==count) throw Error('Invalid '+suite+' test list');
  const results: Record<string, Results> = {};
  for(const [engine,name] of Object.entries(engines)){
    const r = load(engine);
    const fail = () => Error('Inconsistent '+suite+' results for '+engine);
    // Our engines belong to one checkout. Another emulator has its own pin and can be tested again alone.
    if ((name.startsWith('Lemurs ') && r.revision!==ref.revision) || r.max_frames!==ref.max_frames) throw fail();
    if(suite==='coin'){
      if(!('tests' in r && 'tests' in ref) || r.rom_sha256!==ref.rom_sha256) throw fail();
      results[engine]=accuracy(r, tests);
    } else {
      if(!('cases' in r && 'cases' in ref) || r.group!==suite || r.manifest_sha256!==ref.manifest_sha256 ||
          r.cases.length!==count || r.cases.some((row,i)=>row.rom!==ref.cases[i].rom ||
            row.rom_sha256!==ref.cases[i].rom_sha256)) throw fail();
      results[engine]={readings:r.cases.map(reading)};
    }
    if(results[engine].readings.filter(row=>row.result==='pass').length!==r.passed) throw fail();
  }
  diagnostics[suite]={tests,results};
}

// A screen observation explains a missing RAM result. Keep the verdict
// and every per-suite pass count unchanged.
const ram=(id:string)=>reports['../../../benchmarks/nesemu/diagnostics/suite/'+id+'.json'] as CartridgeReport;
const coreHashes:Record<string,string>=screens.core_sha256;
const seen=new Set<string>();
for(const screen of screens.cases){
  const key=screen.engine+'/'+screen.rom;
  const target=ram(screen.engine), ref=ram(screen.reference_engine);
  const i=target.cases.findIndex(c=>c.rom===screen.rom);
  const passImage=screen.screen_sha256===screen.reference_screen_sha256;
  const row=diagnostics.suite.results[screen.engine].readings[i];
  if(seen.has(key) || target.core_sha256!==coreHashes[screen.engine] ||
    ref.core_sha256!==coreHashes[screen.reference_engine] || target.cases[i]?.rom_sha256!==screen.rom_sha256 ||
    row.result!=='unknown' || target.cases[i].status!==screen.ram_verdict || ref.cases[i].status!=='pass' ||
    screen.visual_observation!==(passImage?'matches RAM-pass screen':'matches failure label'))
    throw Error('Inconsistent NES screen observation for '+key);
  seen.add(key);
  const detail=passImage?'Screen matches a RAM pass':'Screen reads “Failed”';
  row.detail=[row.detail,detail].filter(Boolean).join(' · ');
}
