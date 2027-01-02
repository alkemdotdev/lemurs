import { drawInputs, renderPad } from './movie-chart';
import type { MovieCommand, MovieReply, ReadMovie, ReadResult } from './movie-protocol';
import { mountStorage, sha256 } from './storage';

export interface Recording {
  id: string; title: string; sha: string; url: string; rows: number;
  start: number; victory: number; prompt?: number;
}
interface Tape {
  bytes: Uint8Array; log: Uint8Array; connected: boolean;
  record?: Recording; rows: number; end: number; second: number;
}
const maxBytes = 4 * 1024 * 1024;
const format = (n: number) => n.toLocaleString('en-US');

async function download(record: Recording, signal: AbortSignal) {
  const response = await fetch(record.url, { signal, credentials: 'omit', referrerPolicy: 'no-referrer' });
  if (!response.ok || !response.body) throw Error('Recording unavailable. Open a local FM2 instead.');
  const reader = response.body.getReader();
  const bytes = new Uint8Array(maxBytes);
  let at = 0;
  for (;;) {
    const {done, value} = await reader.read();
    if (done) break;
    if (at + value.length > maxBytes) {
      await reader.cancel();
      throw Error('The public recording exceeds 4MiB.');
    }
    bytes.set(value, at);
    at += value.length;
  }
  return bytes.slice(0, at);
}

function newPlayer() {
  return new Worker(new URL('./movie-worker.ts',import.meta.url),{type:'module'});
}

// Reuse this worker for video. The browser loads one WASM asset, and large
// FM2 files never have to be parsed on the page's rendering thread.
function decode(player: Worker, bytes: Uint8Array, signal: AbortSignal) {
  return new Promise<Extract<ReadResult, {type:'inputs'}>>((resolve,reject) => {
    const cancel = () => reject(signal.reason);
    signal.addEventListener('abort', cancel, {once:true});
    player.onerror = () => reject(Error('Could not start the NES player.'));
    player.onmessage = ({data}: MessageEvent<ReadResult>) => {
      signal.removeEventListener('abort',cancel);
      player.onmessage = player.onerror = null;
      if (data.type === 'error') reject(Error(data.message));
      else resolve(data);
    };
    player.postMessage({type:'read', movie:bytes} satisfies ReadMovie);
  });
}

export function mountMovie(root: HTMLElement) {
  const find = <T extends HTMLElement = HTMLElement>(selector: string) => root.querySelector<T>(selector)!;
  const movies = JSON.parse(root.dataset.movies!) as Recording[];
  const initial = new URLSearchParams(location.search);
  const pick = find<HTMLSelectElement>('[data-recording]');
  const local = find<HTMLInputElement>('[data-file]');
  const source = find<HTMLAnchorElement>('[data-source]');
  const runs = source.href;
  const transport = find<HTMLFieldSetElement>('[data-transport]');
  const position = find<HTMLInputElement>('[data-position]');
  const slider = find<HTMLInputElement>('[data-range]');
  const chart = find<HTMLCanvasElement>('[data-chart]');
  const display = find<HTMLCanvasElement>('[data-screen]').getContext('2d')!;
  const progress = find('[data-progress]');
  const activity = find('.activity'), video = find('.video');
  const toggle = find('[data-toggle]');
  const status = find('[data-status]'), error = find('[data-error]');
  const play = find('[data-play]'), speed = find<HTMLSelectElement>('[data-speed]');
  const link = find<HTMLAnchorElement>('[data-link]');
  const ports = Array.from(root.querySelectorAll<HTMLElement>('.port'));
  let tape: Tape | undefined;
  let rom: Uint8Array | undefined;
  let selection: AbortController | undefined;
  let prepared: Worker | undefined;
  let worker: Worker | undefined;
  let request = 0, current = 1, target = 1;
  let running = false, busy = false, tick = 0, due = 0;

  function problem(e: unknown) {
    error.hidden = false;
    error.textContent = e instanceof Error ? e.message : String(e);
  }

  function controls() {
    const active = running || busy;
    play.setAttribute('aria-label', active ? 'Pause' : 'Play');
    play.title = active ? 'Pause' : 'Play';
    root.toggleAttribute('data-running', active);
    if (!busy) progress.hidden = true;
  }

  function stop() {
    running = false;
    cancelAnimationFrame(tick);
    controls();
  }

  function show(row: number) {
    if (!tape) return;
    const { log, connected, record, rows, end } = tape;
    current = target = row;
    busy = false;
    if (row === end) stop();
    slider.value = String(row);
    if (document.activeElement !== position) position.value = String(row);
    find<HTMLButtonElement>('[data-back]').disabled = row <= 1;
    find<HTMLButtonElement>('[data-forward]').disabled = row >= end;
    renderPad(ports[0],log[2*row-2] ?? 0,true);
    renderPad(ports[1],log[2*row-1] ?? 0,connected);
    if (!activity.hidden) drawInputs(chart,log,row,end);
    const event = row === record?.start ? 'Start' : row === record?.victory ? 'Victory'
      : row === record?.prompt ? 'Closing prompt' : row === tape.second ? 'First input on controller 2' : '';
    const phase = row > rows ? 'Neutral input after the recording' : record ? 'Verified FM2' : 'Local FM2';
    const text = [event,phase,!video.hidden ? root.dataset.engine : 'Inputs only'].filter(Boolean).join(' · ');
    if (status.textContent !== text) status.textContent = text;
    if (record) link.href = '?run=' + record.id + '&frame=' + row;
    controls();
  }

  function view(game: boolean) {
    activity.hidden = game;
    video.hidden = !game;
    toggle.hidden = !worker;
    toggle.textContent = game ? 'Show inputs' : 'Show game';
  }

  function closeVideo() {
    worker?.terminate();
    worker = undefined;
    request++;
    busy = false;
    view(false);
  }

  function update(row: number) {
    if (!tape) return;
    target = Math.min(tape.end, Math.max(1, row));
    if (!worker || video.hidden) return show(target);
    busy = true;
    slider.value = String(target);
    if (Math.abs(target-current) > 12) {
      progress.hidden = false;
      progress.textContent = 'Seeking frame ' + format(target) + '…';
    }
    const id = ++request;
    worker.postMessage({type:'seek', id, row:target} satisfies MovieCommand);
    controls();
  }

  function startVideo() {
    closeVideo();
    if (!rom || !tape) return;
    const next = prepared ?? newPlayer();
    prepared = undefined;
    worker = next;
    view(true);
    busy = true;
    display.clearRect(0,0,256,240);
    progress.hidden = false;
    progress.textContent = 'Opening the game…';
    controls();
    function fail(message: string) {
      stop();
      closeVideo();
      show(current);
      problem(message);
    }
    next.onerror = () => { if (worker === next) fail('Game playback stopped. Reopen the ROM to retry.'); };
    next.onmessage = ({data}: MessageEvent<MovieReply>) => {
      if (worker !== next || data.id !== request) return;
      if (data.type === 'error') return fail(data.message);
      if (data.type === 'progress') {
        progress.hidden = false;
        progress.textContent = 'Seeking ' + format(data.row) + ' of ' + format(data.target);
        return;
      }
      display.putImageData(new ImageData(new Uint8ClampedArray(data.screen),256,240),0,0);
      show(data.row);
    };
    next.postMessage({type:'load', id:++request, rom, movie:tape.bytes, row:current} satisfies MovieCommand);
  }

  function seek(row: number) {
    stop();
    update(row);
  }

  function pause() {
    stop();
    if (worker && busy) worker.postMessage({type:'pause',id:++request} satisfies MovieCommand);
  }

  function advance(now: number) {
    if (!running || !tape) return;
    if (now >= due && !busy) {
      // Presentation speed never changes which recorded rows the NES consumes.
      const period = 1000 / (60.0988 * Number(speed.value));
      const steps = Math.min(3, 1 + Math.floor((now - due) / period));
      due = Math.max(due + steps*period, now);
      update(current + steps);
    }
    if (running) tick = requestAnimationFrame(advance);
  }

  function jump(name:string, row?: number) {
    const button = find('[data-jump="'+name+'"]');
    button.hidden = !row;
    button.onclick = () => { if (row) seek(row); };
  }

  async function open(from: Recording | File, frame?: number) {
    selection?.abort();
    const own = new AbortController();
    selection = own;
    stop();
    // Stop the previous seek without letting a late frame relabel the new movie.
    if (worker && busy) worker.postMessage({type:'pause', id:request} satisfies MovieCommand);
    request++;
    busy = false;
    controls();
    error.hidden = true;
    const chosen = from instanceof File ? undefined : from;
    let reader: Worker | undefined;
    transport.disabled = true;
    pick.value = tape?.record?.id ?? '';
    status.textContent = chosen ? 'Loading ' + chosen.title + '…' : 'Reading local FM2…';
    try {
      if (from instanceof File && from.size > maxBytes) throw Error('Choose an FM2 of 4MiB or less.');
      const bytes = from instanceof File ? new Uint8Array(await from.arrayBuffer()) : await download(from,own.signal);
      const digest = await sha256(bytes);
      if (chosen && digest !== chosen.sha) throw Error('The recording differs from its published SHA-256. Playback stopped.');
      const record = movies.find(m => m.sha === digest);
      if (own.signal.aborted) return;
      reader = newPlayer();
      const { log, connected, checksum } = await decode(reader,bytes,own.signal);
      if (own.signal.aborted) return;
      if (checksum !== root.dataset.checksum) throw Error('The FM2 identifies a different cartridge. Check the game and revision.');
      const rows = log.length / 2;
      if (record && rows !== record.rows) throw Error('Movie length differs from the reviewed input.');
      const second = log.findIndex((value, i) => i%2 === 1 && value !== 0);
      closeVideo();
      prepared?.terminate();
      prepared = reader;
      reader = undefined;
      tape = { bytes, log, connected, record, rows,
        end: Math.max(rows, record?.prompt ? record.prompt + 1 : 0), second:(second+1)/2 };
      find('option[value=""]').textContent = 'Local FM2';
      pick.value = record?.id ?? '';
      source.href = runs + (record ? '#' + record.id : '');
      link.hidden = !record;
      slider.max = position.max = String(tape.end);
      find('[data-length]').textContent = 'of ' + format(tape.end);
      jump('start',record?.start);
      jump('victory',record?.victory);
      jump('prompt',record?.prompt);
      jump('second',tape.second);
      const first = record ? tape.second || record.start : 1;
      const row = frame && Number.isInteger(frame) && frame >= 1 && frame <= tape.end ? frame : first;
      position.value = String(row);
      show(row);
      if (rom) startVideo();
      history.replaceState(null,'',record ? '?run='+record.id+'&frame='+row : location.pathname);
    } catch (e) {
      if (own.signal.aborted) return;
      pick.value = tape?.record?.id ?? '';
      if (tape) show(current);
      else status.textContent = 'Choose another recording or open an FM2 file.';
      problem(e instanceof TypeError ? 'Could not load the recording. Open the FM2 on this device or try again.' : e);
    } finally {
      reader?.terminate();
      if (!own.signal.aborted) transport.disabled = !tape;
    }
  }

  pick.onchange = () => {
    const record = movies.find(m => m.id === pick.value);
    if (record) void open(record);
  };
  find('[data-open-movie]').onclick = () => local.click();
  local.onchange = () => {
    const file = local.files?.[0];
    local.value = '';
    if (file) void open(file);
  };
  play.onclick = () => {
    if (!tape) return;
    if (running || busy) return pause();
    if (current === tape.end) update(1);
    due = performance.now();
    running = true;
    controls();
    tick = requestAnimationFrame(advance);
  };
  speed.onchange = () => { due = performance.now(); };
  find('[data-back]').onclick = () => seek(target - 1);
  find('[data-forward]').onclick = () => seek(target + 1);
  find('[data-reset]').onclick = () => seek(1);
  slider.oninput = () => seek(slider.valueAsNumber);
  position.onfocus = pause;
  position.onblur = () => { position.value = String(target); };
  find('form').onsubmit = e => { e.preventDefault(); seek(position.valueAsNumber); position.blur(); };
  toggle.onclick = () => {
    if (!worker || !tape) return;
    stop();
    if (video.hidden) {
      view(true);
      display.clearRect(0,0,256,240);
      update(current);
    } else {
      // Inspect distant inputs immediately. Resume emulation only when the
      // viewer asks to see the game at the new position.
      worker.postMessage({type:'pause', id:request} satisfies MovieCommand);
      request++;
      view(false);
      show(target);
    }
  };
  document.addEventListener('visibilitychange', () => { if (document.hidden && running) pause(); });
  mountStorage(find('[data-storage]'), async (bytes,_,digest) => {
    if (digest !== root.dataset.image) throw Error('This ROM does not match the game revision. Check the cartridge and region.');
    stop();
    rom = bytes;
    if (tape) startVideo();
  });
  const first = movies.find(m => m.id === initial.get('run')) ?? movies.find(m => m.id === root.dataset.initial)!;
  void open(first, Number(initial.get('frame')));
}
