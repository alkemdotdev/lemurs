/** Pack the two private capture ranges as 8 × 8 sheets. See README.md. */
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {clock, fields, type Trace} from '../film/experiments.ts';
import cartridge from '../cartridge.json' with {type: 'json'};

import { races, pad, type Race } from './clock.ts';
import past from '../frames/index.json' with { type: 'json' };

const [job, flag, ...extra] = process.argv.slice(2);
assert(/^[a-zA-Z0-9-]+$/.test(job ?? '') && (!flag || flag === '--check') && !extra.length,
  'usage: node export.ts JOB [--check]');
const verify = flag === '--check';
const output = join(import.meta.dirname, 'sheets');
assert(verify || !existsSync(output), 'Use --check to verify the existing sheets.');
// Rows 1,884–2,907 are identical for the previous best and its floor-3 edit.
const spec = {
  first: {
    pads: '7408143a8534a7623a25c49b1ee5804b7b6a07786eaa849ee13f3ec20b39106a',
    pixels: '1629d301747baa99ced4a8bb093bb11703f42ca26a3b7a8218903513ce9fbfd2',
    control: 'previous',
    original: '20ff4c90cd98055c7356a633348fb2a1a1763dfabede0d2084887fa2e84b6ab6',
  },
  third: {
    pads: '40cc734f94ca4a926fb7535805d2f08a403cbafe74c4fcdd084422543b2c488f',
    pixels: 'e42ff3adab0db35e0a3a8daf018a6884cfea6622bab08316996463a073a5a471',
    control: 'ground',
    original: 'd01593147eaf891b181d3fa28083105e266f462c6a46989f2c4d1975ed7acd83',
  },
};
const width = 256, height = 240, side = 8, stride = width * 4;
const size = height * stride, count = side * side;
const sha = (data: Buffer) => createHash('sha256').update(data).digest('hex');
const header = Buffer.from(`P7\nWIDTH ${width*side}\nHEIGHT ${height*side}\nDEPTH 4\nMAXVAL 255\nTUPLTYPE RGB_ALPHA\nENDHDR\n`);
const files = new Map<string, Buffer>();
const manifest: string[] = [];

for (const floor of Object.keys(spec) as Race[]) {
  const { first, last, clip:name } = races[floor];
  const { pads, pixels, control, original } = spec[floor];
  // Read the original run from the existing replay sheets. Verify the full
  // clip against a fresh capture before reusing the images in this article.
  const prior = join('.local/kungfu',job,'raw',control);
  const baseline = readFileSync(join(prior,'frames.rgba'));
  assert.equal(sha(baseline), original, control);
  const receipt: Trace = JSON.parse(readFileSync(join(prior,'trace.json'),'utf8'));
  assert.deepEqual([receipt.first, receipt.last, receipt.startup, receipt.gameSha256],
    [first,last,2,cartridge.file_sha256]);
  assert.deepEqual(receipt.rate,clock);
  let decoded = Buffer.alloc(0);
  for (let i=first; i<=last; ++i) {
    const cell = (i-1)%count;
    if (cell===0 || i===first) {
      const file = join(import.meta.dirname,'../frames',past.run[Math.floor((i-1)/count)]);
      const picture = execFileSync('dwebp',['-quiet','-pam','-o','-',file],
        {maxBuffer:size*count+header.length+1024});
      assert(picture.subarray(0,header.length).equals(header),file+' dimensions');
      decoded = picture.subarray(header.length);
    }
    assert.equal(receipt.rows[i-first][0], pad(floor,'original',i), `${control} frame ${i} input`);
    for (let y=0;y<height;y++) {
      const a=(i-first)*size+y*stride, b=((Math.floor(cell/side)*height+y)*side+cell%side)*stride;
      assert(baseline.subarray(a,a+stride).equals(decoded.subarray(b,b+stride)),
        `${control} frame ${i}, pixel row ${y}: ground capture differs`);
    }
  }
  const path = join('.local/kungfu',job,'raw',name);
  const t: Trace = JSON.parse(readFileSync(join(path,'trace.json'),'utf8'));
  assert.deepEqual([t.version,t.width,t.height,t.first,t.last,t.startup,t.palette,t.gameSha256],
    [1,width,height,first,last,2,'TetaNES 1.0.0 Pixellate',cartridge.file_sha256],name);
  assert.deepEqual(t.rate,clock);
  assert.deepEqual(t.fields,fields);
  assert.equal(t.rows.length,last-first+1);
  for (const [i,row] of t.rows.entries()) {
    assert.equal(row[0],pad(floor,'jump',first+i), `${name} frame ${first+i}`);
  }
  assert.equal(t.padsThroughLastSha256,pads);
  const raw = readFileSync(join(path,'frames.rgba'));
  assert.equal(raw.length,(last-first+1)*size);
  assert.equal(t.rgbaSha256,pixels);
  assert.equal(sha(raw),pixels);
  manifest.push(
    '[[source]]',
    'credit = "Lemurs gameplay capture · Kung Fu (NTSC NES) · Nintendo / Irem"',
    `origin = "AirStairs/export.ts · ${name}, frames ${first} through ${last} · Native RGBA SHA-256 ${pixels}"`,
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
