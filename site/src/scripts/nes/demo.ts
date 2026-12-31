// Sunset flight. Build an original NROM-128 test cartridge in memory so the
// display, controller and watch examples all exercise the emulator.
export function demo(): Uint8Array {
  const image = new Uint8Array(16 + 0x4000 + 0x2000);
  image.set([0x4e, 0x45, 0x53, 0x1a, 1, 1]);
  const prg = image.subarray(16, 16 + 0x4000);
  const chr = image.subarray(16 + 0x4000);
  const map = prg.subarray(0x400, 0x800);
  landscape(map, chr);
  prg.set([
    0x0f, 0x16, 0x27, 0x30, // sky
    0x0f, 0x0c, 0x2c, 0x37, // mountains
    0x0f, 0x1c, 0x2c, 0x27, // water
    0x0f, 0, 0, 0,
    0x0f, 0x0f, 0x16, 0x30, // ship
  ], 0x300);
  const program: number[] = [];
  const emit = (...bytes: number[]) => program.push(...bytes);
  const write = (address: number, value: number) =>
    emit(0xa9, value, 0x8d, address & 255, address >> 8); // LDA #value, STA address
  const waitVblank = () => emit(0x2c,0x02,0x20, 0x10,0xfb); // BIT $2002, BPL
  emit(0x78,0xd8,0xa2,0xff,0x9a); // SEI, CLD, LDX #$ff, TXS
  write(0x2000, 0);
  write(0x2001, 0);
  waitVblank();
  waitVblank();
  write(0x2006, 0x3f);
  write(0x2006, 0);
  emit(0xa2,0, 0xbd,0,0x83, 0x8d,7,0x20, 0xe8,0xe0,20, 0xd0,0xf5); // palette
  write(0x2006, 0x20);
  write(0x2006, 0);
  emit(0xa2,0);
  for (let page = 0x84; page < 0x88; page++) {
    emit(0xbd,0,page, 0x8d,7,0x20, 0xe8,0xd0,0xf7); // copy 256 nametable bytes
  }
  emit(0xa9,0xff, 0x9d,0,2, 0xe8,0xd0,0xfa); // hide unused sprites
  write(0, 0);
  write(1, 0x78);
  write(3, 0x54);
  emit(0x2c,2,0x20); // discard any vblank during setup
  write(0x2000, 0x88); // enable vblank NMI and the second sprite pattern table
  const loop = program.length;
  emit(0x4c, loop & 255, 0x80 + (loop >> 8)); // idle until the next NMI
  const nmi = program.length;
  emit(0xe6,0); // INC $00, once per vertical blank
  write(0x4016, 1);
  write(0x4016, 0);
  emit(0xa2,8, 0xad,0x16,0x40, 0x4a,0x66,2, 0xca,0xd0,0xf7); // poll into $02
  for (const [bit, opcode, position] of [[0x80,0xe6,1],[0x40,0xc6,1],[0x20,0xe6,3],[0x10,0xc6,3]]) {
    emit(0xa5,2, 0x29,bit, 0xf0,2, opcode,position); // INC or DEC X or Y
  }
  for (let i = 0; i < 6; i++) {
    const sprite = 0x200 + 4*i;
    emit(0xa5,3, 0x18,0x69,i < 3 ? 0 : 8, 0x8d,sprite & 255,2);
    write(sprite + 1, i);
    write(sprite + 2, 0);
    emit(0xa5,1, 0x18,0x69,8*(i%3), 0x8d,(sprite + 3) & 255,2);
  }
  write(0x2003, 0);
  write(0x4014, 2); // DMA from $0200
  write(0x2005, 0);
  write(0x2005, 0);
  write(0x2001, 0x1e);
  emit(0x40); // RTI
  if (program.length > 0x300) throw new Error('Demo program overlaps the palette');
  prg.set(program);
  prg.set([nmi & 255,0x80 + (nmi >> 8), 0,0x80, 0,0x80], 0x3ffa);
  return image;
}

// Tile numbers are assigned by first use. The two bitplanes of each pattern
// occupy consecutive groups of eight bytes in CHR.
function landscape(map: Uint8Array, chr: Uint8Array) {
  const pixels = new Uint8Array(256*240);
  const line = (x: number, y: number, width: number, color: number) =>
    pixels.fill(color, y*256 + Math.max(0,x), y*256 + Math.min(256,x+width));
  for (let i = 0; i < 90; i++) {
    const x = ((i*131 + i*i*4) % 248) + 4, y = ((i*41) % 112) + 4;
    if (i%8 === 0) {
      line(x-2, y, 5, 3);
      for (let dy = -2; dy <= 2; dy++) line(x, y+dy, 1, 3);
    } else line(x, y, 1, i%2 ? 2 : 3);
  }
  for (let y = 52; y < 128; y++) {
    const radius = Math.floor(Math.sqrt(52**2 - (y-104)**2));
    if (y < 90 || y%8 > (y-90)/12) line(128-radius, y, radius*2, y < 68 ? 3 : y < 98 ? 2 : 1);
  }
  for (let y = 128; y < 176; y++) line(0, y, 256, 3);
  for (let x = 0; x < 256; x++) {
    const ridge = 132 + Math.abs((x+12)%96-48) + Math.floor(Math.abs((x%16)-8)/2);
    const near = 152 + Math.floor(Math.abs((x+8)%64-32)/2);
    for (let y = 128; y < 176; y++) {
      if (y >= ridge) line(x, y, 1, y-ridge < 4 ? 2 : 1);
      if (y >= near) line(x, y, 1, 0);
    }
  }
  for (let y = 176; y < 240; y++) {
    if (y%4 === 0) line(0,y,256,1);
    for (let x = (y*17)%48; x < 256; x += 48) {
      if (y%3 === 1) line(x,y,14,2);
    }
    if (y%3 === 0) line(128 - (240-y)/2 + (y%7)*2, y, 240-y, 3);
  }
  const tile = (x: number, y: number, pixel: (x:number, y:number) => number) => {
    const bytes = new Uint8Array(16);
    for (let row = 0; row < 8; row++) {
      for (let col = 0; col < 8; col++) {
        const c = pixel(x+col, y+row);
        bytes[row] |= (c & 1) << (7-col);
        bytes[8+row] |= (c >> 1) << (7-col);
      }
    }
    return bytes;
  };
  const tiles = new Map<string, number>();
  for (let i = 0; i < 960; i++) {
    const pattern = tile((i%32)*8, (i>>5)*8, (x,y) => pixels[y*256+x]);
    const key = pattern.join();
    if (!tiles.has(key)) {
      if (tiles.size >= 256) throw new Error('Too many demo tiles');
      chr.set(pattern, tiles.size*16);
      tiles.set(key, tiles.size);
    }
    map[i] = tiles.get(key)!;
  }
  map.fill(0x55, 992, 1000);
  map.fill(0xa5, 1000, 1008);
  map.fill(0xaa, 1008);
  const ship = [
    '000011110000000000000000',
    '000012221100000000000000',
    '000001222210000000000000',
    '000001322221111100000000',
    '000000132221333310000000',
    '000011133331113331100000',
    '002212233333331111311100',
    '222312233333333333333311',
    '002212222222222222221100',
    '000011111222221111110000',
    '000000012222110000000000',
    '000000122211000000000000',
    '000001221100000000000000',
    '000011110000000000000000',
    '000000000000000000000000',
    '000000000000000000000000',
  ];
  for (let i = 0; i < 6; i++) {
    chr.set(tile((i%3)*8, i<3 ? 0 : 8, (x,y) => Number(ship[y][x])), 0x1000 + i*16);
  }
}
