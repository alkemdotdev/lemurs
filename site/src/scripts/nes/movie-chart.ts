const keys = ['A','B','Select','Start','Up','Down','Left','Right'];
const fmt = new Intl.NumberFormat('en-US');

export function renderPad(port: HTMLElement, buttons: number, connected: boolean) {
  const names = keys.filter((_, i) => buttons & (1 << i));
  const label = connected ? names.join(' + ') || 'No buttons held' : 'Disconnected';
  port.querySelector('svg')!.setAttribute('aria-label', label);
  port.querySelector<HTMLElement>('[data-held]')!.textContent = label;
  port.querySelectorAll<SVGElement>('[data-key]').forEach(button => {
    button.classList.toggle('held', names.includes(button.dataset.key!));
  });
}

// Each cell is one recorded button on one FM2 row. Keep the active frame
// centered so advancing by one frame shifts the pattern by one column.
export function drawInputs(canvas: HTMLCanvasElement, pads: Uint8Array, row: number, end: number) {
  const ctx = canvas.getContext('2d')!;
  const small = canvas.clientWidth < 420;
  const width = small ? 650 : 940;
  if (canvas.width !== width) canvas.width = width;
  const count = small ? 19 : 31, mid = Math.floor(count/2);
  const left = small ? 114 : 146, dx = small ? 27 : 25, dy = 29;
  ctx.clearRect(0, 0, canvas.width, canvas.height);
  ctx.font = '500 25px Chivo, sans-serif';
  ctx.textBaseline = 'middle';
  ctx.fillStyle = '#4d3b2f';
  ctx.fillRect(left + mid*dx - 2, 37, dx+2, 547);
  for (let col = 0; col < count; col++) {
    const n = row - mid + col;
    if (n < 1 || n > end) continue;
    const x = left + col*dx;
    const now = col === mid;
    if (now || col === 2 || col === count-3) {
      ctx.fillStyle = now ? '#efb951' : '#d4bfa3';
      ctx.textAlign = 'center';
      ctx.fillText(fmt.format(n), x+dx/2, 17);
    }
    for (const port of [0,1]) {
      const mask = pads[2*(n-1) + port] ?? 0;
      for (let k = 0; k < 8; k++) {
        const y = 72 + port * 276 + k * dy;
        const down = Boolean(mask & (1 << k));
        ctx.fillStyle = down ? now ? '#ffca72' : port ? '#80acb1' : '#ce7952'
          : now ? '#715640' : n*2 > pads.length ? '#292322' : '#3c322d';
        ctx.fillRect(x,y,dx-2,dy-4);
      }
    }
  }
  for (const port of [0,1]) {
    const y = 52 + port*276;
    ctx.textAlign = 'left';
    ctx.fillStyle = port ? '#9ac5c6' : '#eea17b';
    ctx.fillText('P'+(port+1), 5, y);
    ctx.textAlign = 'right';
    ctx.fillStyle = '#e6cda6';
    keys.forEach((key,i) => ctx.fillText(key,left-18,y+33+i*dy));
  }
  canvas.setAttribute('aria-label', 'Button presses on frames ' + Math.max(1, row-mid)
    + ' through ' + Math.min(end,row+mid) + '. Selected frame ' + row + '.');
}
