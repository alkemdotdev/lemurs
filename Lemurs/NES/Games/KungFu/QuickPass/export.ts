/** Pack the Wizard movie from two cold captures and sample a no-jump control. */
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {closeSync, existsSync, mkdirSync, mkdtempSync, rmSync, openSync, readFileSync, readSync, readdirSync, statSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {clock, fields, type Trace} from '../film/experiments.ts';
import cartridge from '../cartridge.json' with {type:'json'};
import previous from '../frames/index.json' with {type:'json'};
import timing from './timing.json' with {type:'json'};

const [job,mode,...rest] = process.argv.slice(2);
assert(/^[a-zA-Z0-9-]+$/.test(job ?? '') && (!mode || mode==='--check') && !rest.length,
  'usage: node QuickPass/export.ts JOB [--check]');
const verify = mode==='--check';
const input = join('.local/kungfu',job,'raw');
const old = join(import.meta.dirname,'../frames');
const single=join(import.meta.dirname,'../First330/sheets');
const reverse=join(import.meta.dirname,'../First330/reverse');
const output = join(import.meta.dirname,'sheets');
const width=256, height=240, stride=width*4, size=stride*height;
const step=64, side=8;
const digest = (b:Buffer)=>createHash('sha256').update(b).digest('hex');
const manifest=[
  '[[source]]',
  'credit = "Lemurs gameplay capture · Kung Fu (NTSC NES) · Nintendo / Irem"',
  'origin = "QuickPass/export.ts · 3:58.840 from power-on and the same input without Up on frame 11,769"',
  'rights = "Editorial gameplay captures approved for publication by the project owner. The original rightsholders retain the game artwork."',
  '',
  '[source.images]',
];
assert(verify || !existsSync(output),'Output exists. Use --check to verify it.');
const prior = new Map<string,string>();
const priorManifest=readFileSync(join(old,'media.toml'),'utf8');
for(const m of priorManifest.matchAll(/^"(run-\d+\.webp)" = \{ width = 2048, height = 1920, rgba_sha256 = "([a-f0-9]{64})"/gm)) {
  if(previous.run.includes(m[1])) prior.set(m[2],m[1]);
}
assert(prior.size>0,'No prior replay sheets found');
for(const dir of [single,reverse]){
  const earlier=readFileSync(join(dir,'media.toml'),'utf8');
  for(const m of earlier.matchAll(/^"((?:single|reverse)-\d+\.webp)" = \{ width = 2048, height = 1920, rgba_sha256 = "([a-f0-9]{64})"/gm)){
    if(!prior.has(m[2])) prior.set(m[2],m[1]);
  }
}
const files=new Map<string,Buffer>();
const created=new Map<string,string>();
const header=Buffer.from(`P7\nWIDTH ${width*side}\nHEIGHT ${height*side}\nDEPTH 4\nMAXVAL 255\nTUPLTYPE RGB_ALPHA\nENDHDR\n`);
const index:string[]=[];
const chunk=Buffer.alloc(step*size), sheet=Buffer.alloc(step*size);
const scratch=mkdtempSync(join(input,'pack-'));
const source=join(scratch,'pixels.pam'), encoded=join(scratch,'picture.webp');
const pad=Buffer.alloc(timing.last);
const controls=readFileSync(join(import.meta.dirname,'../Book/Inputs/swift-wizard.csv'),'utf8');
const mask:Record<string,number>={None:0,A:1,B:2,Start:8,Up:16,Down:32,Left:64,Right:128};
let next=1, reused=0;
for(const line of controls.trim().split('\n').slice(1)){
  const [a,b,n,keys]=line.split(',');
  assert.equal(Number(a),next);
  assert.equal(Number(b)-Number(a)+1,Number(n));
  pad.fill(keys.split(' + ').reduce((p,k)=>p|mask[k],0),next-1,Number(b));
  next=Number(b)+1;
}
assert.equal(next,timing.last+1);
assert.equal(digest(pad),timing.p1);
const altered=Buffer.from(pad);
assert.equal(altered[11768],144);
altered[11768]=128;

function pack(file:string,frames:number,bytes:Buffer) {
  if(frames<step)sheet.fill(0);
  for(let cell=0;cell<frames;cell++){
    const top=Math.floor(cell/side)*height;
    for(let y=0;y<height;++y) {
      const start=cell*size+y*stride;
      bytes.copy(sheet,((top+y)*side+cell%side)*stride,start,start+stride);
    }
  }
  const sha=digest(sheet);
  const shared=prior.get(sha), duplicate=created.get(sha);
  if(duplicate)return duplicate;
  if(shared || verify){
    const dir=shared?.startsWith('reverse-')?reverse:shared?.startsWith('single-')?single:shared?old:output;
    writeFileSync(encoded,readFileSync(join(dir,shared??file)));
  } else {
    writeFileSync(source,Buffer.concat([header,sheet]));
    execFileSync('cwebp',['-quiet','-lossless','-m','1','-exact','-metadata','none','-o',encoded,source]);
  }
  const webp=readFileSync(encoded);
  assert.equal(webp.toString('ascii',8,16),'WEBPVP8L',file);
  const result=execFileSync('dwebp',['-quiet','-pam','-o','-',encoded],{maxBuffer:sheet.length+header.length+1024});
  assert(result.subarray(0,header.length).equals(header),file+' dimensions');
  const decoded=result.subarray(header.length);
  if(!decoded.equals(sheet)){
    const at=decoded.findIndex((v,j)=>v!==sheet[j]);
    assert.fail(`${file} RGBA byte ${at}: expected ${sheet[at]}, got ${decoded[at]}`);
  }
  if(shared){reused++;return shared;}
  files.set(file,webp);created.set(sha,file);
  manifest.push(`"${file}" = { width = 2048, height = 1920, rgba_sha256 = "${sha}" }`);
  return file;
}

function capture(name:string,first:number,last:number,hash:string,ram:string,expected:Buffer){
  const dir=join(input,name), total=last-first+1;
  const trace:Trace=JSON.parse(readFileSync(join(dir,'trace.json'),'utf8'));
  assert.deepEqual([trace.version,trace.first,trace.last,trace.movieRows,trace.startup,
    trace.width,trace.height,trace.palette,trace.gameSha256],
    [1,first,last,timing.last,2,width,height,'TetaNES 1.0.0 Pixellate',cartridge.file_sha256]);
  assert.deepEqual(trace.fields,fields);
  assert.deepEqual(trace.rate,clock);
  assert.equal(trace.padsThroughLastSha256,digest(expected.subarray(0,last)));
  assert.equal(trace.rows.length,total);
  assert.equal(trace.ramFromRow2Sha256,ram);
  assert.equal(trace.rgbaSha256,hash);
  for(const [i,row] of trace.rows.entries())assert.equal(row[0],expected[first-1+i],`Wrong pad on row ${first+i}`);
  const raw=join(dir,'frames.rgba');
  assert.equal(statSync(raw).size,total*size);
  const fd=openSync(raw,'r'), pixels=createHash('sha256');
  try{
    for(let i=0;i<total;i+=step) {
      const count=Math.min(total-i,step);
      const rows=chunk.subarray(0,count*size);
      assert.equal(readSync(fd,rows),rows.length);
      pixels.update(rows);
      if(expected===pad)index.push(pack(`pass-${first+i}.webp`,count,rows));
      if(i%2048===0)console.log(name,'through frame',first-1+i+count);
    }
    assert.equal(pixels.digest('hex'),hash);
    if(expected===altered){
      for(const [j,f] of [11776,11790,11868,11979].entries()){
        assert.equal(readSync(fd,chunk,j*size,size,(f-first)*size),size);
      }
      assert.equal(pack('stay.webp',4,chunk),'stay.webp');
    }
  }finally{closeSync(fd);}
}
try{
  capture('early',1,9728,'248c056ff2223cd9fa63bf697330627770bec3e8e417d3e5eed5ff03162d1ccc',
    '7b2cffe2a1115736c3e3c438a05dc4bdc2aff4b7fb431e5b2eecd042834325bd',pad);
  capture('late',9729,timing.last,'3bb2ff375d3ca884a1891dcf657b9f654bbd4e5c20f8383f0863fa4ad12f850f',
    timing.ramAfterStartup,pad);
  capture('stay',11769,11979,'3b45afb3e17a72a7cb5b49188e122d598c3b39d8db7e0fbe0261998b74e6682e',
    'a15271b8af1e14f5e1a9bb2e9e5ff0780a10594c665a78062a33b45280097c56',altered);
} finally { rmSync(scratch,{recursive:true,force:true}); }
assert.equal(index.length,Math.ceil(timing.last/step));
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
console.log(`${timing.last} frames · ${index.length} sheets · ${reused} reused · ${created.size} new incl. control`);
