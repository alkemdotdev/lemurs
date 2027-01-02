/** Pack a local first-clear capture. See README.md for the source clock. */
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {closeSync, existsSync, mkdirSync, mkdtempSync, rmSync, openSync, readFileSync, readSync, readdirSync, statSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {clock, fields, type Trace} from '../film/experiments.ts';
import cartridge from '../cartridge.json' with {type:'json'};
import splits from '../splits.json' with {type:'json'};
import previous from '../frames/index.json' with {type:'json'};

const [job,...flags] = process.argv.slice(2);
const reverse = flags[0] === '--reverse';
const [mode,...rest] = reverse ? flags.slice(1) : flags;
const route = reverse ? splits.ReverseJump : splits.AirStairs;
const prefix = reverse ? 'reverse' : 'single';
assert(/^[a-zA-Z0-9-]+$/.test(job ?? '') && (!mode || mode==='--check') && !rest.length,
  'usage: node First330/export.ts JOB [--reverse] [--check]');
const verify = mode==='--check';
const input = join('.local/kungfu',job,'raw','run');
const old = join(import.meta.dirname,'../frames');
const output = join(import.meta.dirname,reverse ? 'reverse' : 'sheets');
const total = reverse ? 14234 : 14256, width=256, height=240, stride=width*4, size=stride*height;
const step=64, side=8;
const digest = (b:Buffer)=>createHash('sha256').update(b).digest('hex');
const expected = reverse
  ? 'b2808c221fb70dd287684e350414f69ea02b099f38529a94ff57f8c6fbd3fc55'
  : 'eb3a5ec5e29df9f866174a08f147ce648bad20c2f884afd48d4682acfb18a413';
const capture:Trace=JSON.parse(readFileSync(join(input,'trace.json'),'utf8'));
assert.deepEqual([capture.version,capture.first,capture.last,capture.movieRows,capture.startup,
  capture.width,capture.height,capture.palette,capture.gameSha256],
  [1,1,total,total,2,width,height,'TetaNES 1.0.0 Pixellate',cartridge.file_sha256]);
assert.deepEqual(capture.fields,fields);
assert.deepEqual(capture.rate,clock);
assert.equal(capture.padsThroughLastSha256,route.padsSha256);
assert.equal(capture.rgbaSha256,expected);
assert.equal(capture.rows.length,total);
assert.equal(digest(Buffer.from(capture.rows.map(row=>row[0]))),route.padsSha256);
// Compare complete local RAM after startup. Never copy the trace to the site.
if(process.env.QUICK_RAM) {
  const reference=readFileSync(process.env.QUICK_RAM);
  assert.equal(reference.length,total*2048);
  assert.equal(digest(reference),route.ramSha256);
  assert.equal(digest(reference.subarray(2048)),capture.ramFromRow2Sha256);
}
assert.equal(capture.ramFromRow2Sha256,reverse
  ? '539a67ddbddd9755ddcd0f0c1157f79b8fbcb67f0221e5a73f16633d6bf062ab'
  : 'bcf1a5ab5bfe2bb3079cefde0d12aed252f412f9684ed76317623565d4d4d207');
const raw=join(input,'frames.rgba');
assert.equal(statSync(raw).size,total*size);
assert(verify||!existsSync(output),'Output exists. Use --check to verify it.');
const manifest=[
  '[[source]]',
  'credit = "Lemurs gameplay capture · Kung Fu (NTSC NES) · Nintendo / Irem"',
  `origin = "First330/export.ts · ${reverse ? '3:29.372' : '3:29.921'}, frames 1 through ${total} · Native RGBA SHA-256 ${expected}"`,
  'rights = "Editorial gameplay captures approved for publication by the project owner. The original rightsholders retain the game artwork."',
  '',
  '[source.images]',
];
const prior = new Map<string,string>();
const priorManifest=readFileSync(join(old,'media.toml'),'utf8');
for(const m of priorManifest.matchAll(/^"(run-\d+\.webp)" = \{ width = 2048, height = 1920, rgba_sha256 = "([a-f0-9]{64})"/gm)) {
  if(previous.run.includes(m[1])) prior.set(m[2],m[1]);
}
assert(prior.size>0,'No prior replay sheets found');
const single = join(import.meta.dirname,'sheets');
if(reverse) {
  const manifest=readFileSync(join(single,'media.toml'),'utf8');
  for(const m of manifest.matchAll(/^"(single-\d+\.webp)" = \{ width = 2048, height = 1920, rgba_sha256 = "([a-f0-9]{64})"/gm))
    if(!prior.has(m[2])) prior.set(m[2],m[1]);
}
const files=new Map<string,Buffer>();
const created=new Map<string,string>();
const header=Buffer.from(`P7\nWIDTH ${width*side}\nHEIGHT ${height*side}\nDEPTH 4\nMAXVAL 255\nTUPLTYPE RGB_ALPHA\nENDHDR\n`);
const pixels=createHash('sha256');
const index:string[]=[];
const chunk=Buffer.alloc(step*size), sheet=Buffer.alloc(step*size);
const scratch=mkdtempSync(join(input,'pack-'));
const source=join(scratch,'pixels.pam'), encodedPath=join(scratch,'picture.webp');
function encode(){
  writeFileSync(source, Buffer.concat([header,sheet]));
  execFileSync('cwebp',['-quiet','-lossless','-m','1','-exact','-metadata','none','-o',encodedPath,source]);
  return readFileSync(encodedPath);
}
const fd=openSync(raw,'r');
let reused=0;
try {
  for(let i=0;i<total;i+=step) {
    const count=Math.min(total-i,step);
    const rows=chunk.subarray(0,count*size);
    assert.equal(readSync(fd,rows),rows.length);
    pixels.update(rows);
    if(count<step) sheet.fill(0);
    for(let cell=0;cell<count;cell++){
      const top=Math.floor(cell/side)*height;
      for(let y=0;y<height;++y) {
        const start=cell*size+y*stride;
        rows.copy(sheet,((top+y)*side+cell%side)*stride,start,start+stride);
      }
    }
    const sha=digest(sheet);
    const shared=prior.get(sha), duplicate=created.get(sha);
    const file=shared??duplicate??`${prefix}-${i+1}.webp`;
    index.push(file);
    if(shared) reused++;
    if(duplicate) continue;
    const encoded = shared ? readFileSync(join(file.startsWith('single-') ? single : old,file)) : verify ? readFileSync(join(output,file)) :
      encode();
    assert.equal(encoded.toString('ascii',8,16),'WEBPVP8L',file);
    if (shared || verify) writeFileSync(encodedPath,encoded);
    const result=execFileSync('dwebp',['-quiet','-pam','-o','-',encodedPath],
      {maxBuffer:sheet.length+header.length+1024});
    assert(result.subarray(0,header.length).equals(header),file+' dimensions');
    const decoded=result.subarray(header.length);
    if(!decoded.equals(sheet)){
      const at=decoded.findIndex((v,j)=>v!==sheet[j]);
      assert.fail(`${file} RGBA byte ${at}: expected ${sheet[at]}, got ${decoded[at]}`);
    }
    if(!shared){
      files.set(file,encoded);created.set(sha,file);
      manifest.push(`"${file}" = { width = 2048, height = 1920, rgba_sha256 = "${sha}" }`);
    }
    if(i%2048===0) console.log('Compared through frame',i+count);
  }
} finally {
  closeSync(fd);
  rmSync(scratch,{recursive:true,force:true});
}
assert.equal(pixels.digest('hex'),expected);
files.set('media.toml',Buffer.from(manifest.join('\n')+'\n'));
files.set('index.json',Buffer.from(JSON.stringify(index,null,2)+'\n'));
if(verify) {
  assert.deepEqual(readdirSync(output).sort(),[...files.keys()].sort());
  for(const file of ['media.toml','index.json'])
    assert(readFileSync(join(output,file)).equals(files.get(file)!),file+' is stale');
}else{
  mkdirSync(output);
  for(const [file,data] of files)writeFileSync(join(output,file),data);
}
console.log(`${total} frames · ${index.length} sheets · ${reused} reused · ${created.size} new`);
