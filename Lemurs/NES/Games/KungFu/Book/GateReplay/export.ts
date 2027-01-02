/** Pack the two private capture ranges as 8 × 8 sheets. See README.md. */
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {clock, fields, type Trace} from '../../film/experiments.ts';
import cartridge from '../../cartridge.json' with {type: 'json'};

const [job, flag, ...extra] = process.argv.slice(2);
assert(/^[a-zA-Z0-9-]+$/.test(job ?? '') && (!flag || flag === '--check') && !extra.length,
  'usage: node export.ts JOB [--check]');
const verify = flag === '--check';
const output = join(import.meta.dirname, 'sheets');
assert(verify || !existsSync(output), 'Use --check to verify the existing sheets.');
const spec = {
  swap: {
    first: 11530, last: 12190,
    pads: 'd985cd3336d4965129378e14cb49312e5cb717d5e6ffeb76d5542bb58ce7be1f',
    pixels: '9c20709ce4b5567924ef7518fe5df083fc12e1a0c4a8f0f6f3b2fd8d5ddda56b',
  },
  contact: {
    first: 7566, last: 7599,
    pads: 'b10bccb094f73ce0c12fb3f5a1f08ffd0fa60ea7d718d9a3c051cc4f94706d35',
    pixels: '93f42ceadc25ccdc7b9441e59605bb0bb72ac71b8fe96c11a09eed54f629c12c',
  },
};
const width = 256, height = 240, side = 8, stride = width * 4;
const size = height * stride, count = side * side;
const sha = (data: Buffer) => createHash('sha256').update(data).digest('hex');
const header = Buffer.from(`P7\nWIDTH ${width*side}\nHEIGHT ${height*side}\nDEPTH 4\nMAXVAL 255\nTUPLTYPE RGB_ALPHA\nENDHDR\n`);
const files = new Map<string, Buffer>();
const manifest: string[] = [];

for (const [name, {first, last, pads, pixels}] of Object.entries(spec)) {
  const path = join('.local/kungfu',job,'raw',name);
  const t: Trace = JSON.parse(readFileSync(join(path,'trace.json'),'utf8'));
  assert.deepEqual([t.version,t.width,t.height,t.first,t.last,t.startup,t.palette,t.gameSha256],
    [1,width,height,first,last,2,'TetaNES 1.0.0 Pixellate',cartridge.file_sha256],name);
  assert.deepEqual(t.rate,clock);
  assert.deepEqual(t.fields,fields);
  assert.equal(t.rows.length,last-first+1);
  for (const [i,row] of t.rows.entries()) {
    assert.equal(row[0],name === 'swap' ? 128 : first+i < 7569 ? 64 : 0, `${name} frame ${first+i}`);
  }
  assert.equal(t.padsThroughLastSha256,pads);
  const raw = readFileSync(join(path,'frames.rgba'));
  assert.equal(raw.length,(last-first+1)*size);
  assert.equal(t.rgbaSha256,pixels);
  assert.equal(sha(raw),pixels);
  manifest.push(
    '[[source]]',
    'credit = "Lemurs gameplay capture · Kung Fu (NTSC NES) · Nintendo / Irem"',
    `origin = "Book/GateReplay/export.ts · ${name}, frames ${first} through ${last} · Native RGBA SHA-256 ${pixels}"`,
    'rights = "Editorial gameplay captures approved for publication by the project owner. The original rightsholders retain the game artwork."',
    '', '[source.images]',
  );
  for (let i=0; i<t.rows.length; i+=count) {
    const file = `${name}-${first+i}.webp`;
    const sheet = Buffer.alloc(size*count);
    for (let n=0; n<count && i+n<t.rows.length; n++) {
      const col = n % side, row = Math.floor(n/side);
      for (let y=0; y<height; y++) {
        const start = (i+n)*size + y*stride;
        raw.copy(sheet, ((row*height+y)*side+col)*stride, start, start+stride);
      }
    }
    const webp = verify ? readFileSync(join(output,file)) :
      execFileSync('cwebp',['-quiet','-lossless','-exact','-metadata','none','-o','-','--','-'],
        {input:Buffer.concat([header,sheet]),maxBuffer:sheet.length});
    assert.equal(webp.toString('ascii',8,16),'WEBPVP8L',file);
    const length = webp.readUInt32LE(16);
    assert.equal(webp.length,20+length+(length%2),file);
    const decoded = execFileSync('dwebp',['-quiet','-pam','-o','-','--','-'],
      {input:webp,maxBuffer:sheet.length+header.length+1024});
    assert(decoded.subarray(0,header.length).equals(header),file+' dimensions');
    const rgba = decoded.subarray(header.length);
    if (!rgba.equals(sheet)) {
      const at = rgba.findIndex((v,j) => v!==sheet[j]);
      assert.fail(`${file} RGBA byte ${at}: expected ${sheet[at]}, got ${rgba[at]}`);
    }
    files.set(file,webp);
    manifest.push(`"${file}" = { width = ${width*side}, height = ${height*side}, rgba_sha256 = "${sha(sheet)}" }`);
  }
  manifest.push('');
  console.log(`${name}: ${t.rows.length} pictures verified`);
}
files.set('media.toml', Buffer.from(manifest.join('\n')));
if (verify) {
  assert.deepEqual(readdirSync(output).sort(),[...files.keys()].sort());
  assert(readFileSync(join(output,'media.toml')).equals(files.get('media.toml')!), 'stale media.toml');
} else {
  mkdirSync(output);
  for (const [file, data] of files) writeFileSync(join(output,file),data);
}
