const bits: Record<string, number> = {
  A:1, B:2, Select:4, Start:8, Up:16, Down:32, Left:64, Right:128,
};
const keys: Record<string, string> = {
  KeyX:'A', KeyZ:'B', KeyS:'Select', Enter:'Start',
  ArrowUp:'Up', ArrowDown:'Down', ArrowLeft:'Left', ArrowRight:'Right',
};

export function controller(send: (first: number, second: number) => void) {
  const port = document.querySelector<HTMLSelectElement>('#nes-port')!;
  const buttons = Array.from(document.querySelectorAll<HTMLButtonElement>('[data-pad]'));
  const active = new Map<string | number, number>();
  let applied = [0,0];

  function draw() {
    const player = Number(port.value);
    const mask = [...active.values()].reduce((a,b) => a | b, 0) >> (8*player);
    for (const button of buttons) {
      button.setAttribute('aria-pressed', String(Boolean(mask & bits[button.dataset.pad!])));
    }
    const held = Object.keys(bits).filter(key => bits[key] & applied[player]);
    document.getElementById('nes-pad-state')!.textContent = 'Last input · ' + (held.join(' + ') || 'None');
  }

  function update() {
    const mask = [...active.values()].reduce((a,b) => a | b, 0);
    send(mask & 255, mask >> 8);
    draw();
  }
  function press(source: string | number, name: string) {
    active.set(source, bits[name] << (8*Number(port.value)));
    update();
  }
  function release(source: string | number) {
    if (active.delete(source)) update();
  }
  function clear() {
    active.clear();
    draw();
  }

  for (const button of buttons) {
    button.onpointerdown = event => {
      if (event.button !== 0) return;
      button.setPointerCapture(event.pointerId);
      press(event.pointerId, button.dataset.pad!);
    };
    button.onlostpointercapture = event => release(event.pointerId);
    button.oncontextmenu = event => event.preventDefault();
  }
  window.addEventListener('keydown', event => {
    if (event.defaultPrevented || event.isComposing) return;
    if (event.metaKey || event.ctrlKey || event.altKey || event.shiftKey) return;
    const target = event.target as HTMLElement;
    if (target.closest('dialog, input, select, textarea, [contenteditable]')) return;
    const native = event.code === 'Enter' || event.code === 'Space';
    const button = target.closest<HTMLElement>('[data-pad]');
    const key = native && button ? button.dataset.pad : keys[event.code];
    if (!key || (event.code === 'Enter' && !button && target.id !== 'nes-screen')) return;
    event.preventDefault();
    if (!event.repeat) press(event.code, key);
  });
  window.addEventListener('keyup', event => release(event.code));
  window.addEventListener('blur', () => {
    if (active.size) { clear(); update(); }
  });
  document.getElementById('nes-neutral')!.onclick = () => { clear(); update(); };
  port.onchange = draw;
  return {
    clear,
    applied(first: number, second: number) {
      applied = [first, second];
      draw();
    },
  };
}
