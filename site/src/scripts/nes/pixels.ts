export function pixelInspector(screen: HTMLCanvasElement, show: () => void) {
  const x = document.querySelector<HTMLInputElement>('#nes-x-pixel')!;
  const y = document.querySelector<HTMLInputElement>('#nes-y-pixel')!;
  const lens = document.querySelector<HTMLCanvasElement>('#nes-zoom')!;
  const ctx = lens.getContext('2d')!;
  const panel = document.getElementById('nes-pixels')!;
  const swatch = panel.querySelector<HTMLElement>('.nes-color span')!;
  const sample = document.getElementById('nes-sample')!;
  let frame: ImageData | undefined;

  function draw() {
    if (!frame || panel.hidden) return;
    const col = x.valueAsNumber, row = y.valueAsNumber;
    ctx.clearRect(0,0,lens.width,lens.height);
    if (!Number.isInteger(col) || !Number.isInteger(row) || !x.validity.valid || !y.validity.valid) {
      swatch.hidden = true;
      sample.textContent = 'Choose X from 0 to 255 and Y from 0 to 239.';
      lens.setAttribute('aria-label', 'No pixel selected');
      return;
    }
    swatch.hidden = false;
    ctx.putImageData(frame, 12-col, 9-row);
    const i = 4*(row*screen.width + col);
    const color = '#' + Array.from(frame.data.subarray(i,i+3), c => c.toString(16).padStart(2,'0')).join('').toUpperCase();
    swatch.style.backgroundColor = color;
    sample.textContent = col + ' px, ' + row + ' px · ' + color;
    lens.setAttribute('aria-label', 'Centered at ' + sample.textContent);
  }
  new ResizeObserver(() => {
    const scale = Math.floor(lens.parentElement!.clientWidth / lens.width);
    lens.style.width = scale*lens.width + 'px';
    document.getElementById('nes-scale')!.textContent = '25 px × 19 px at ' + scale + '× magnification';
  }).observe(lens.parentElement!);
  x.oninput = y.oninput = draw;
  screen.onclick = event => {
    const box = screen.getBoundingClientRect();
    // offsetX and offsetY round before scaling on a fractional CSS origin.
    x.valueAsNumber = Math.max(0, Math.min(255, Math.floor((event.clientX-box.left)*256/box.width)));
    y.valueAsNumber = Math.max(0, Math.min(239, Math.floor((event.clientY-box.top)*240/box.height)));
    show();
    panel.scrollIntoView({ block:'nearest' });
  };
  return (data?: ImageData) => {
    if (data) frame = data;
    draw();
  };
}
