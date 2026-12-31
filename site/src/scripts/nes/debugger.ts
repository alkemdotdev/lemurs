import { controller } from './controller';
import { demo } from './demo';
import { pixelInspector } from './pixels';
import { MAX_FRAMES, type Command, type Reply, type Snapshot } from './protocol';
import { mountRam } from './ram';
import { mountStorage, sha256 } from './storage';

const get = <T extends HTMLElement = HTMLElement>(id: string) => document.getElementById('nes-'+id) as T;
const hex = (value: number, width = 2) => '$' + value.toString(16).toUpperCase().padStart(width, '0');

export function start() {
  const workspace = document.querySelector<HTMLElement>('.nes-work')!;
  const loadDemo = get<HTMLButtonElement>('demo');
  const screen = get<HTMLCanvasElement>('screen');
  const context = screen.getContext('2d')!;
  const pixels = context.createImageData(256,240);
  const frame = get<HTMLInputElement>('frame');
  const scrub = get<HTMLInputElement>('scrub');
  const speed = get<HTMLSelectElement>('speed');
  const play = get<HTMLButtonElement>('play');
  const address = get<HTMLInputElement>('address');
  const clear = get<HTMLButtonElement>('clear');
  const error = get('error');
  let session: Worker | undefined;
  let last: Snapshot | undefined;
  let pc: number[] = [], ramStops: number[] = [];
  let sequence = 0;

  function send(command: Command) {
    if (!session || workspace.inert) return;
    session.postMessage({ ...command, id: ++sequence });
  }
  const pad = controller((mask, mask2) => send({type:'pad', mask, mask2}));
  const inspect = pixelInspector(screen, () => get('video').click());
  const ram = mountRam(get('ram'), addresses => {
    ramStops = addresses;
    send({ type:'breakpoints', pc, ram:ramStops });
  }, () => screen.focus({ preventScroll:true }));
  for (const button of document.querySelectorAll<HTMLButtonElement>('.nes-panels button')) {
    button.onclick = () => {
      for (const other of document.querySelectorAll<HTMLButtonElement>('.nes-panels button')) {
        other.setAttribute('aria-pressed', String(other === button));
        document.getElementById(other.getAttribute('aria-controls')!)!.hidden = other !== button;
      }
      inspect();
    };
  }
  get('pick').onclick = () => get('video').click();

  function render(state: Snapshot) {
    last = state;
    const busy = state.running || state.seeking;
    get('debugger').dataset.frame = String(state.frame);
    get('state').textContent = state.seeking ? 'Seeking' : state.running ? (state.replay ? 'Replaying' : 'Playing') : 'Paused';
    get('reason').textContent = state.reason ?? '';
    play.children[0].toggleAttribute('hidden', busy);
    play.children[1].toggleAttribute('hidden', !busy);
    play.children[2].textContent = busy ? 'Pause' : 'Play';
    get<HTMLButtonElement>('previous').disabled = state.frame === 0;
    scrub.max = String(state.length);
    scrub.value = String(state.frame);
    scrub.disabled = !state.length;
    get('length').textContent = state.length.toLocaleString('en-US') + 'f';
    if (document.activeElement !== frame) frame.valueAsNumber = state.frame;
    pixels.data.set(state.screen);
    context.putImageData(pixels,0,0);
    screen.setAttribute('aria-label', 'NES display, frame ' + state.frame);
    inspect(pixels);
    pad.applied(state.pad,state.pad2);
    ram.update(state);
    for (const name of ['a','x','y','p','sp','pc','ctrl','mask','status'] as const) {
      get(name).textContent = hex(state[name], name === 'pc' ? 4 : 2);
    }
    for (const flag of document.querySelectorAll<HTMLElement>('[data-flag]')) {
      flag.querySelector('b')!.textContent = state.p & Number(flag.dataset.flag) ? '1' : '0';
    }
    get('scanline').textContent = String(state.scanline);
    get('dot').textContent = String(state.dot);
    get('clock').textContent = state.cycles.toLocaleString('en-US') + ' CPU cycles';
    get('assembly').textContent = state.disassembly.join('\n');
  }

  // Keep the last working session intact until the new worker has decoded
  // the cartridge and published a complete, usable snapshot.
  async function load(bytes: Uint8Array, title: string, digest?: string, initialFrame = 0) {
    if (workspace.inert) throw new Error('A cartridge is already loading.');
    const candidate = new Worker(new URL('./worker.ts', import.meta.url), {type:'module'});
    send({type:'pause'});
    workspace.inert = true;
    get('storage').inert = true;
    loadDemo.disabled = true;
    error.textContent = '';
    try {
      const first = await new Promise<Snapshot>((resolve, reject) => {
        const timeout = setTimeout(() => reject(new Error('The emulator took too long to start.')), 20000);
        candidate.onerror = () => {
          clearTimeout(timeout);
          reject(new Error('Could not start the emulator worker.'));
        };
        candidate.onmessage = ({data}: MessageEvent<Reply>) => {
          if (data.type === 'error') {
            clearTimeout(timeout);
            reject(new Error(data.message));
          } else if (initialFrame && data.frame === 0 && !data.seeking) {
            candidate.postMessage({type:'seek', frame:initialFrame} satisfies Command);
          } else if (!data.seeking) {
            clearTimeout(timeout);
            resolve(data);
          }
        };
        candidate.postMessage({type:'load',bytes} satisfies Command);
      });
      session?.terminate();
      session = candidate;
      candidate.onerror = () => { error.textContent = 'Emulation stopped. Load the cartridge again.'; };
      candidate.onmessage = ({data}: MessageEvent<Reply>) => {
        if (session !== candidate || data.id !== sequence) return;
        if (data.type === 'error') {
          if (last) render({ ...last, running:false, seeking:false });
          error.textContent = data.message;
          return;
        }
        render(data);
      };
      get('title').textContent = title;
      get('digest').textContent = digest ?? 'Use HTTPS or localhost to check the digest.';
      pc = [];
      ramStops = [];
      clear.disabled = true;
      address.value = '';
      get('break-status').textContent = '';
      pad.clear();
      ram.reset();
      get('fallback').hidden = true;
      workspace.hidden = false;
      render(first);
    } catch (problem) {
      candidate.terminate();
      throw problem;
    } finally {
      workspace.inert = false;
      get('storage').inert = false;
      loadDemo.disabled = false;
    }
  }

  function seek(target: number) {
    pad.clear();
    send({type:'seek', frame:target});
  }
  function run() { send({type:'play', speed:Number(speed.value)}); }
  play.onclick = () => last?.running || last?.seeking ? send({type:'pause'}) : run();
  speed.onchange = () => { if (last?.running) run(); };
  get('next').onclick = () => send({type:'frame'});
  get('previous').onclick = () => seek(Math.max(0, (last?.frame ?? 0) - 1));
  get('step').onclick = () => send({type:'instruction'});
  // A second finger gets a pointer event but no click while the first
  // holds a pad button. Step before the two inputs can be released.
  for (const id of ['next','step','play']) {
    const button = get(id);
    button.onpointerdown = event => {
      if (event.pointerType === 'touch' && !event.isPrimary) {
        event.preventDefault();
        button.click();
      }
    };
  }
  get('reset').onclick = () => {
    pad.clear();
    error.textContent = '';
    send({type:'reset'});
  };
  document.addEventListener('keydown', event => {
    if (event.defaultPrevented || event.isComposing) return;
    if (event.ctrlKey || event.metaKey || event.altKey || event.shiftKey) return;
    if ((event.target as Element).closest('input, select, textarea, dialog, [contenteditable]')) return;
    if (event.key === '.' || event.key === ',') {
      event.preventDefault();
      get(event.key === '.' ? 'next' : 'previous').click();
    }
  });
  frame.max = String(MAX_FRAMES);
  frame.form!.onsubmit = event => { event.preventDefault(); frame.blur(); };
  frame.onchange = () => {
    if (frame.reportValidity()) seek(frame.valueAsNumber);
    else frame.valueAsNumber = last?.frame ?? 0;
  };
  // A focused field is protected from live updates until the edit ends.
  // Tabbing away without changing the field does not fire a change event.
  frame.onblur = () => { frame.valueAsNumber = last?.frame ?? 0; };
  scrub.oninput = () => seek(scrub.valueAsNumber);
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) send({type:'pause'});
  });

  function setPc(value?: number) {
    pc = value === undefined ? [] : [value];
    clear.disabled = !pc.length;
    address.value = value === undefined ? '' : hex(value,4);
    get('break-status').textContent = pc.length ? 'Pause when PC reaches ' + address.value + '.' : '';
    send({type:'breakpoints', pc, ram:ramStops});
  }
  address.form!.onsubmit = event => {
    event.preventDefault();
    const match = /^(?:\$|0x)?([\da-f]{1,4})$/i.exec(address.value.trim());
    if (match) setPc(parseInt(match[1],16));
    else get('break-status').textContent = 'Enter a hex address from $0000 to $FFFF.';
  };
  clear.onclick = () => setPc();

  async function openDemo() {
    const bytes = demo();
    const digest = await sha256(bytes).catch(() => undefined);
    await load(bytes, 'Sunset flight', digest, 8);
  }
  loadDemo.onclick = () => openDemo().catch(problem => { error.textContent = problem.message; });
  mountStorage(get('storage'), load);
  return openDemo();
}
