import {expect, test} from '@playwright/test';
import snapshot from '../src/lib/benchmark-history.json' with {type: 'json'};
import {exportHistory, groupFor, historyCsv, median, readHistory} from '../src/lib/history-data';

test('the published benchmark JSON and a single-series selection both round-trip', () => {
  const data = readHistory(snapshot);
  const exported = JSON.parse(exportHistory(data));
  expect(exported).toEqual(snapshot);
  expect(readHistory(exported)).toEqual(data);
  const selected = data.runs.map(run=>({
    ...run, measurements:run.measurements.filter(row=>row.workload==='frame_ns')
  }));
  const filtered = readHistory(JSON.parse(exportHistory({schema:1,runs:selected})));
  expect(historyCsv(filtered).trim().split('\r\n')).toHaveLength(1+33*selected.length);
  expect(median([999,2,3,1])).toBe(2.5);
});

test('comparable timing series require a known CPU and the same scene, output and tools', () => {
  const data = readHistory(snapshot);
  const run = data.runs.find(r=>r.measurements.some(m=>m.mode==='raw'))!;
  const sample = run.measurements.find(m=>m.mode==='raw')!;
  expect(groupFor({...run,revision:'c'.repeat(40)},sample)).toBe(sample.group);
  const unrecorded = {...run,cpu:null};
  expect(groupFor(unrecorded,sample)).not.toBe(groupFor({...unrecorded,revision:'c'.repeat(40)},sample));
  for (const change of [{cpu:'Other'}, {machine:'arm64'}, {fingerprint:'a'.repeat(64)},
    {toolchains:{...run.toolchains,rust:'rustc 1.0'}}]) {
    expect(groupFor({...run,...change},sample)).not.toBe(sample.group);
  }
  expect(groupFor(run,{...sample,frames:1})).not.toBe(sample.group);
  expect(groupFor(run,{...sample,mode:'state'})).not.toBe(sample.group);
  expect(groupFor(run,{...sample,rom_sha256:'b'.repeat(64)})).not.toBe(sample.group);
});

test('history imports distinguish missing, modified and duplicate evidence', () => {
  const run = snapshot.runs.find(r=>r.base)!;
  const sample = run.measurements[0];
  const one = {...run,measurements:[sample]};
  const check = (row:unknown) => readHistory({schema:1,runs:[row]});
  expect(()=>check({...one,asset:'benchmark-history-1/'+'b'.repeat(40)+'.json.gz'})).toThrow(/archive/);
  expect(()=>check({...one,measurements:[sample,sample]})).toThrow(/Repeated/);
  for (const change of [{values:[12]},{values:[0,...sample.values.slice(1)]},
    {baseline:null},{group:'misleading'}, {frames:60}]) {
    expect(()=>check({...one,measurements:[{...sample,...change}]})).toThrow();
  }
  const csv = historyCsv(check({...one,runner:'=SUM(1,2)'}));
  expect(csv).toContain(`"'=SUM(1,2)"`);
});

test('the CLI and browser require matching micro engines and explicit nullable metadata', () => {
  const run = snapshot.runs[0];
  const check = (fields: unknown) => readHistory({schema:1,runs:[fields]});
  const missing = {...run, cpu:undefined};
  for (const bad of [
    {...run,title:' '},
    {...run,cpu_count:2**32},
    {...run,measured_at:'2026-12-31 12:00:00Z'},
    {...run,measurements:[{...run.measurements[0],engine:'TetaNES 1.0.0'}]},
    JSON.parse(JSON.stringify(missing)),
  ]) expect(()=>check(bad)).toThrow();
});

test('input file order does not change chronological CSV export', () => {
  const early = {...snapshot.runs[0],measured_at:'2027-01-02T01:00:00+02:00'};
  const late = {...snapshot.runs[1],measured_at:'2027-01-02T00:00:00Z'};
  const forward = readHistory({schema:1,runs:[early,late]});
  const reversed = readHistory({schema:1,runs:[late,early]});
  expect(reversed.runs[0].revision).toBe(early.revision);
  expect(historyCsv(reversed)).toBe(historyCsv(forward));
});
