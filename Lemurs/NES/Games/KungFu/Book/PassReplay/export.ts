/** Compare four private capture windows with the Wizard walkthrough. See README.md. */
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {
  closeSync, existsSync, fstatSync, mkdirSync, openSync, readdirSync, readFileSync, readSync, writeFileSync,
} from 'node:fs';
import {join} from 'node:path';
import {clock, fields, type Trace} from '../../film/experiments.ts';
import cartridge from '../../cartridge.json' with {type:'json'};

const [job, flag, ...extra] = process.argv.slice(2);
assert(/^[a-zA-Z0-9-]+$/.test(job ?? '') && (!flag || flag === '--check') && !extra.length,
  'usage: node export.ts JOB [--check]');
const check = flag === '--check';
const dir = join(import.meta.dirname,'sheets');
const table = join(import.meta.dirname,'positions.json');
const spec = {
  setup: {
    first:9789, last:11779,
    pads:'b455e370d8c77e81e33ebbf3a6382910dcf978dd9a13fedf0f5d6e424be9783a',
    pixels:'c89b699c970963f4520694d9a467541e62f2f285bff4b3bd0eb55582e153ebba',
    rows:'97e478b214752376dc77ff683c2e0b8e6ba9a395fb88a0f678467503b8970f0b',
  },
  pass: {
    first:11780, last:12370,
    pads:'dfdf19dd529ab8154b8be9af68b09f9bb074d8f3717a46a048004a280a21e910',
    pixels:'9c4fd899b7b88ba5548b7e7b83b2d8a43855e7e7843eb6da55a8ae4f022c2c0e',
    rows:'140a86504dbb11c93beaba255d1ed48839b9a414eaaf148d6efdebc7be18e01f',
  },
  stay: {
    first:11780, last:12370,
    pads:'99d2d9113223b604f9fb8b6c18f34332fe93bbe289fe8a4a0fafafaa109cd170',
    pixels:'87ceb12c84486fca631cc552bfe206a71ceaaa96cbcb72049482a340fa4f7c92',
    rows:'760e21097d0f48e099a05ce9937a3081f32bd06660493afa05a35db50118358f',
  },
  ascent: {
    first:12371, last:12750,
    pads:'38e2216c39e98506474248c16bff8eddf800fe7f888e21ace63f9ec6a5a780eb',
    pixels:'6b98cabed0251dcfe85f23df1dcedc84add66229ce5018a560cb59622553fb61',
    rows:'f0c24d2f619409d8aa0ec8927e738adbe2b1ff78a604ba101158777cecacf7a2',
  },
};

const width=256, height=240, side=8, stride=width*4, frameBytes=stride*height;
const cells=side*side, sheetBytes=cells*frameBytes;
const header=Buffer.from(`P7\nWIDTH ${width*side}\nHEIGHT ${height*side}\nDEPTH 4\nMAXVAL 255\nTUPLTYPE RGB_ALPHA\nENDHDR\n`);
const files=new Map<string,Buffer>();
const manifest:string[]=[];
const positions: Record<string, ([number, number, number] | null)[]> = {};

function sheet(file:string, rgba:Buffer) {
  const webp=check ? readFileSync(join(dir,file)) :
    execFileSync('cwebp',['-quiet','-lossless','-exact','-metadata','none','-o','-','--','-'],
      {input:Buffer.concat([header,rgba]),maxBuffer:sheetBytes});
  assert.equal(webp.toString('ascii',8,16),'WEBPVP8L',file);
  const length=webp.readUInt32LE(16);
  assert.equal(webp.length,20+length+(length%2),file);
  const decoded=execFileSync('dwebp',['-quiet','-pam','-o','-','--','-'],
    {input:webp,maxBuffer:sheetBytes+header.length+1024});
  assert(decoded.subarray(0,header.length).equals(header),file+' dimensions');
  const actual=decoded.subarray(header.length);
  assert.equal(actual.length,rgba.length,file+' RGBA size');
  if (!actual.equals(rgba)) {
    const at=actual.findIndex((v,j) => v!==rgba[j]);
    assert.fail(`${file} RGBA byte ${at}: expected ${rgba[at]}, got ${actual[at]}`);
  }
  files.set(file,webp);
  const digest=createHash('sha256').update(actual).digest('hex');
  manifest.push(`"${file}" = { width = ${width*side}, height = ${height*side}, rgba_sha256 = "${digest}" }`);
}

// Stream one sheet at a time. Empty cells must stay transparent black.
for (const [name,{first,last,pads,pixels,rows}] of Object.entries(spec)) {
  const path=join('.local/kungfu',job,'raw',name);
  const t:Trace=JSON.parse(readFileSync(join(path,'trace.json'),'utf8'));
  assert.deepEqual([t.version,t.width,t.height,t.first,t.last,t.startup,t.palette,t.gameSha256],
    [1,width,height,first,last,2,'TetaNES 1.0.0 Pixellate',cartridge.file_sha256],name);
  assert.deepEqual(t.rate,clock);
  assert.deepEqual(t.fields,fields);
  assert.equal(t.rows.length,last-first+1,name);
  assert.equal(t.padsThroughLastSha256,pads,name+' input');
  assert.equal(t.rgbaSha256,pixels,name+' capture receipt');
  positions[name]=t.rows.map(([pad,floor,mode,lives,hp,boss,x,fraction],i)=>{
    const frame=first+i;
    const climbing=name!=='stay' && frame>=12337;
    assert.deepEqual([floor,mode,lives,boss],[3,climbing?3:2,4,48],`${name} frame ${frame}`);
    if (name==='pass'||name==='stay') {
      const start=name==='pass'?11798:11799;
      assert.equal(pad,frame<start?32:frame<11834?64:frame<=12337?128:0,`${name} frame ${frame} pad`);
      const health=name==='pass'||frame<11913?37:frame<12000?19:frame<12231?1:255;
      assert.equal(hp,health,`${name} frame ${frame} health`);
    }
    if (climbing && frame===12337) assert.equal(x,1712,`${name} frame ${frame} world X`);
    return hp>48?null:[x,fraction,hp];
  });
  assert.equal(createHash('sha256').update(JSON.stringify(t.rows)).digest('hex'),rows,name+' readings');
  manifest.push(
    '[[source]]',
    'credit = "Lemurs gameplay capture · Kung Fu (NTSC NES) · Nintendo / Irem"',
    `origin = "Book/PassReplay/export.ts · ${name}, frames ${first} through ${last} · Native RGBA SHA-256 ${pixels}"`,
    'rights = "Editorial gameplay captures approved for publication by the project owner. The original rightsholders retain the game artwork."',
    '', '[source.images]',
  );
  const fd=openSync(join(path,'frames.rgba'),'r');
  const hash=createHash('sha256');
  try {
    assert.equal(fstatSync(fd).size,t.rows.length*frameBytes);
    const frame=Buffer.alloc(frameBytes);
    for (let i=0; i<t.rows.length; i+=cells) {
      const rgba=Buffer.alloc(sheetBytes);
      for (let n=0; n<cells && i+n<t.rows.length; n++) {
        assert.equal(readSync(fd,frame,0,frame.length,null),frameBytes,`${name} frame ${first+i+n}`);
        hash.update(frame);
        const col=n%side, row=Math.floor(n/side);
        for (let y=0; y<height; y++) {
          frame.copy(rgba,((row*height+y)*side+col)*stride,y*stride,(y+1)*stride);
        }
      }
      sheet(`${name}-${first+i}.webp`,rgba);
    }
  } finally { closeSync(fd); }
  assert.equal(hash.digest('hex'),pixels,name+' RGBA stream');
  manifest.push('');
  console.log(`${name}: ${t.rows.length} native pictures verified`);
}

files.set('media.toml',Buffer.from(manifest.join('\n')));
const data=JSON.stringify(positions)+'\n';
if (check) {
  assert.deepEqual(readdirSync(dir).sort(),[...files.keys()].sort());
  assert(readFileSync(join(dir,'media.toml')).equals(files.get('media.toml')!),'stale media.toml');
  assert.equal(readFileSync(table,'utf8'),data,'stale positions.json');
} else {
  assert(!existsSync(dir),'Use --check to verify existing sheets.');
  if (existsSync(table)) assert.equal(readFileSync(table,'utf8'),data,'stale positions.json');
  else writeFileSync(table,data,{flag:'wx'});
  mkdirSync(dir);
  for (const [file,bytes] of files) writeFileSync(join(dir,file),bytes,{flag:'wx'});
}
