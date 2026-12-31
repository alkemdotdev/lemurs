import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import ca65 from 'romdev-toolchain-cc65/wasm/ca65.js';
import ld65 from 'romdev-toolchain-cc65/wasm/ld65.js';
import schema from '../../../../../Lemurs/NES/Instruments/Latch/record.schema.json';

// Give each tool only the original instrument sources. Never copy a local ROM.
export async function GET() {
  const folder = '../Lemurs/NES/Instruments/Latch/';
  const assembler = await ca65();
  assembler.FS.writeFile('latch.s', await readFile(folder + 'latch.s'));
  if (assembler.callMain(['latch.s', '-o', 'latch.o']) !== 0) throw new Error('ca65 failed');

  const linker = await ld65();
  linker.FS.writeFile('latch.o', assembler.FS.readFile('latch.o'));
  linker.FS.writeFile('board.cfg', await readFile(folder + 'board.cfg'));
  if (linker.callMain(['-C', 'board.cfg', 'latch.o', '-o', 'latch.nes']) !== 0) {
    throw new Error('ld65 failed');
  }

  const rom = linker.FS.readFile('latch.nes');
  const hash = createHash('sha256').update(rom).digest('hex');
  const expected = schema.properties.sha256.const;
  if (hash !== expected) throw new Error(`Latch SHA-256: expected ${expected}, got ${hash}`);
  return new Response(rom, { headers: { 'Content-Type': 'application/octet-stream' } });
}
