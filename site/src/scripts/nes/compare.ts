import {
  compareInputs,
  ComparisonPlayer,
  exportCsv,
  exportSession,
  importSession,
  maxSessionBytes,
  pairAt,
  readLink,
  readTape,
  writeLink,
  type Alignment,
  type InputComparison,
  type PairSnapshot,
  type PairView,
  type Recording,
  type Tape,
} from './compare-data';
import { changedButtons, columnAt, drawOverview, drawRoll } from './input-roll';
import { renderPad } from './movie-chart';
import { mountMemory } from './memory-compare';
import { mountStorage } from './storage';

import { partner, type RankedMovie } from './movie-pair';
type Pair = { a: Tape; b: Tape; plan: InputComparison; view: PairView };
const fmt = (n: number) => n.toLocaleString('en-US');

function save(name: string, data: BlobPart, type: string) {
  const file = document.createElement('a');
  file.href = URL.createObjectURL(new Blob([data], { type }));
  file.download = name;
  file.click();
  setTimeout(() => URL.revokeObjectURL(file.href), 30000);
}

// Only compare published scores within one category. The cursor offset
// affects which samples are visible, never either run's official clock.
function scores(a?: RankedMovie, b?: RankedMovie) {
  if (!a || !b) return 'Local recording · No reviewed time';
  if (a.metric !== b.metric) return 'Different categories · No time comparison';
  if (a.id === b.id) return 'Both sides use the same recording';
  const delta = b.score - a.score;
  if (!delta) return 'Tie · ' + fmt(a.score) + ' ranked frames each';
  return (
    (delta > 0 ? 'A' : 'B') +
    ' is ' +
    fmt(Math.abs(delta)) +
    (Math.abs(delta) === 1 ? ' frame' : ' frames') +
    ' faster'
  );
}

// Find the previous and next changed input, even within a long held interval.
function adjacent(differences: number[], frame: number) {
  let lo = 0,
    hi = differences.length;
  while (lo < hi) {
    const mid = (lo + hi) >>> 1;
    if (differences[mid] < frame) lo = mid + 1;
    else hi = mid;
  }
  return { before: differences[lo - 1], after: differences[lo + Number(differences[lo] === frame)] };
}

export function mountComparison(root: HTMLElement) {
  const get = <T extends HTMLElement = HTMLElement>(s: string) => root.querySelector<T>(s)!;
  const button = (name: string) => get<HTMLButtonElement>('[data-' + name + ']');
  const catalog = JSON.parse(root.dataset.compareMovies!) as RankedMovie[];
  const labels = JSON.parse(root.dataset.labels!) as Record<number, string>;
  const defaultView = (): PairView => ({
    align: 'frame',
    offset: 0,
    frame: 1,
    watches: Object.keys(labels).map(Number).slice(0, 8),
  });
  const transport = get<HTMLFieldSetElement>('[data-transport]');
  const range = get<HTMLInputElement>('input[type=range]');
  const position = get<HTMLInputElement>('[data-position] input');
  const shift = get<HTMLInputElement>('[data-shift] input');
  const align = get<HTMLSelectElement>('[data-align]');
  const speed = get<HTMLSelectElement>('[data-speed]');
  const port = get<HTMLSelectElement>('[data-port]');
  const width = get<HTMLSelectElement>('[data-window]');
  const chart = get<HTMLCanvasElement>('[data-chart]');
  const overview = get<HTMLCanvasElement>('[data-overview]');
  const error = get('[data-error]'),
    progress = get('[data-progress]'),
    notice = get('[data-notice]');
  const play = button('play'),
    toggle = button('video');
  const scenes = Array.from(root.querySelectorAll<HTMLElement>('.scene'), (el) => ({
    info: el.querySelector<HTMLElement>('[data-row]')!,
    screen: el.querySelector<HTMLCanvasElement>('[data-picture]')!,
    ports: Array.from(el.querySelectorAll<HTMLElement>('.pad-group')),
    link: el.querySelector<HTMLAnchorElement>('[data-source]')!,
  }));
  const slots = Array.from(root.querySelectorAll('.choice'), (el) => ({
    title: el.querySelector<HTMLElement>('[data-choice-title]')!,
    pick: el.querySelector('select')!,
    local: el.querySelector('input')!,
    open: el.querySelector('button')!,
    tape: undefined as Tape | undefined,
    request: undefined as AbortController | undefined,
  }));
  const archive = scenes[0].link.href;
  let pair: Pair | undefined, player: ComparisonPlayer | undefined, rom: Uint8Array | undefined;
  let video = true,
    running = false,
    busy = false,
    tick = 0,
    due = 0,
    request = 0,
    target = 1;
  let sessionId = 0;
  let scanning = false;
  const memory = mountMemory(
    root,
    (list) => {
      if (pair) pair.view.watches = list;
    },
    scan,
  );
  width.value = window.matchMedia('(max-width:630px)').matches ? '15' : '31';

  function problem(e: unknown) {
    error.hidden = false;
    error.textContent = e instanceof Error ? e.message : String(e);
  }
  function controls() {
    transport.toggleAttribute('data-running', running || busy);
    play.title = (running || busy ? 'Pause' : 'Play') + ' (Space)';
    play.setAttribute('aria-label', running || busy ? 'Pause' : 'Play');
    if (!busy) progress.hidden = true;
    if (pair) play.disabled = !busy && pair.plan.first === pair.plan.last;
    button('cancel').hidden = !busy;
    button('first-ram').disabled = busy;
    toggle.hidden = !player;
    toggle.textContent = video ? 'Hide video' : 'Show video';
  }

  function pause() {
    running = busy = false;
    cancelAnimationFrame(tick);
    player?.cancel();
    request++;
    if (scanning) {
      memory.result.textContent = 'RAM scan cancelled.';
      scanning = false;
    }
    if (pair) {
      target = pair.view.frame;
      range.value = String(target);
    }
    controls();
  }

  function redraw() {
    if (!pair) return;
    const { a, b, plan, view } = pair;
    drawRoll(chart, a, b, plan, view.frame, Number(port.value), Number(width.value));
    get('[data-button-diff]').textContent = changedButtons(a, b, view.frame, plan.offset);
  }

  function show(frame: number, snapshot?: PairSnapshot) {
    if (!pair) return;
    busy = false;
    const { a, b, plan, view } = pair;
    target = view.frame = frame;
    if (running && frame === (Number(speed.value) > 0 ? plan.last : plan.first)) pause();
    range.value = String(frame);
    range.setAttribute('aria-valuetext', 'A frame ' + frame + ', B frame ' + (frame + plan.offset));
    if (document.activeElement !== position) position.value = String(frame);
    button('prev').disabled = frame === plan.first;
    button('next').disabled = frame === plan.last;
    button('memory-prev').disabled = frame === plan.first;
    button('memory-next').disabled = frame === plan.last;
    get('[data-memory-rows]').textContent = 'A ' + fmt(frame) + ' · B ' + fmt(frame + plan.offset);
    const { before, after } = adjacent(plan.differences, frame);
    button('earlier').disabled = !before;
    button('later').disabled = !after;
    const phases: string[] = [];
    [a, b].forEach((t, i) => {
      const row = i ? frame + plan.offset : frame;
      const { screen, ports, info } = scenes[i];
      info.textContent = 'Frame ' + fmt(row);
      const event =
        row === t.record?.start
          ? 'Start'
          : row === t.record?.victory
            ? 'Victory'
            : row === t.record?.prompt
              ? 'Closing prompt'
              : row > t.rows
                ? 'Released after input'
                : '';
      if (event) phases.push((i ? 'B' : 'A') + ' · ' + event);
      const input = pairAt(t, row);
      ports.forEach((el, p) => {
        renderPad(el, input[p], !p || t.connected);
        el.toggleAttribute('data-empty', !input[p]);
      });
      screen.hidden = !snapshot || !video;
      if (snapshot && video) {
        const pixels = (i ? snapshot.b : snapshot.a).screen;
        screen.getContext('2d')!.putImageData(new ImageData(new Uint8ClampedArray(pixels), 256, 240), 0, 0);
      }
    });
    if (a.connected !== b.connected) phases.push('Controller 2 connected only on ' + (a.connected ? 'A' : 'B'));
    if (snapshot) {
      const x = snapshot.a.screen,
        y = snapshot.b.screen;
      let changed = 0;
      for (let i = 0; i < x.length; i += 4)
        if (x[i] !== y[i] || x[i + 1] !== y[i + 1] || x[i + 2] !== y[i + 2]) changed++;
      phases.push(fmt(changed) + ' different pixels', fmt(snapshot.changed.length) + ' different RAM bytes');
    }
    const status = phases.join(' · ');
    if (get('[data-status]').textContent !== status) get('[data-status]').textContent = status;
    memory.show(snapshot);
    redraw();
    controls();
  }

  function report(row: number, goal: number) {
    progress.hidden = false;
    progress.textContent = 'Comparing up to A frame ' + fmt(goal) + ' · ' + fmt(row) + ' reached';
    if (scanning) memory.result.textContent = 'Checking RAM · A frame ' + fmt(row) + ' of ' + fmt(goal);
  }

  function fail(e: unknown) {
    pause();
    player?.close();
    player = undefined;
    if (pair) show(pair.view.frame);
    problem(e);
  }

  async function update(frame: number) {
    if (!pair || transport.disabled || !Number.isInteger(frame)) return;
    const { plan } = pair;
    target = Math.min(plan.last, Math.max(plan.first, frame));
    if (!player) return show(target);
    busy = true;
    controls();
    range.value = String(target);
    const id = ++request;
    try {
      const snapshot = await player.seek(target, target + plan.offset, report);
      if (id === request) show(snapshot.a.row, snapshot);
    } catch (e) {
      if (id === request) fail(e);
    }
  }

  function seek(frame: number) {
    pause();
    void update(frame);
  }

  async function scan(address?: number) {
    if (!player || !pair || transport.disabled) return;
    pause();
    const { first, last, offset } = pair.plan;
    const id = ++request;
    busy = true;
    controls();
    scanning = true;
    memory.result.textContent = 'Checking RAM from A frame ' + fmt(first) + '…';
    try {
      const row = await player.firstRamDiff(first, last, offset, report, address);
      if (id !== request) return;
      scanning = false;
      const subject = address === undefined ? 'RAM' : '$' + address.toString(16).toUpperCase().padStart(4, '0');
      memory.result.textContent =
        row === null
          ? subject + ' matched through A frame ' + fmt(last) + '.'
          : subject + ' first differs at A frame ' + fmt(row) + ' and B frame ' + fmt(row + offset) + '.';
      busy = false;
      controls();
      if (row !== null) await update(row);
    } catch (e) {
      if (id === request) fail(e);
    }
  }

  function run(now: number) {
    if (!pair || !running) return;
    if (!busy && now >= due) {
      const rate = Number(speed.value);
      const period = 1000 / (60.0988 * Math.abs(rate));
      const steps = Math.min(3, 1 + Math.floor((now - due) / period));
      due = Math.max(now, due + steps * period);
      void update(pair.view.frame + Math.sign(rate) * steps);
    }
    if (running) tick = requestAnimationFrame(run);
  }

  function start() {
    if (!pair) return;
    if (running || busy) return pause();
    const { plan, view } = pair;
    const reverse = Number(speed.value) < 0;
    if (plan.first === plan.last) return;
    if (view.frame === (reverse ? plan.first : plan.last)) void update(reverse ? plan.last : plan.first);
    running = true;
    due = performance.now();
    controls();
    tick = requestAnimationFrame(run);
  }

  function enable(ready: boolean) {
    transport.disabled = !ready;
    get('.desk').setAttribute('aria-busy', String(!ready));
    for (const name of ['save', 'csv', 'download-a', 'download-b', 'swap']) button(name).disabled = !ready;
    button('share').disabled = !ready || !pair?.a.record || !pair?.b.record;
  }

  function selectMovie(index: number, tape?: Tape, loading?: Recording) {
    const slot = slots[index];
    const record = tape?.record ?? loading;
    slot.pick.value = record?.id ?? '';
    slot.pick.options[0].textContent =
      tape && !record ? 'Local FM2 · ' + tape.sha.slice(0, 8) : 'Choose a recording';
    slot.title.textContent = record?.title ?? slot.pick.options[0].textContent;
  }

  function use(
    a: Tape,
    b: Tape,
    view: PairView,
    firstDifference = false,
    plan = compareInputs(a, b, view.align, view.offset),
  ) {
    const frame = firstDifference ? (plan.differences[0] ?? plan.first) : view.frame;
    if (frame < plan.first || frame > plan.last)
      throw Error('Choose an A frame from ' + fmt(plan.first) + ' to ' + fmt(plan.last) + '.');
    pause();
    if (a !== pair?.a || b !== pair?.b) {
      player?.close();
      player = rom ? new ComparisonPlayer(rom, a, b) : undefined;
    }
    pair = { a, b, plan, view: { ...view, offset: plan.offset, frame } };
    [a, b].forEach((t, i) => {
      const slot = slots[i],
        scene = scenes[i];
      slot.tape = t;
      selectMovie(i, t);
      scene.link.hidden = !t.record;
      if (t.record) scene.link.href = archive + '#' + t.record.id;
    });
    enable(true);
    get('[data-local-note]').hidden = !!a.record && !!b.record;
    get('[data-score]').textContent = scores(
      catalog.find((m) => m.id === a.record?.id),
      catalog.find((m) => m.id === b.record?.id),
    );
    get('[data-limit]').textContent = 'of ' + fmt(plan.last);
    get('[data-count]').textContent =
      fmt(plan.differences.length) + ' of ' + fmt(plan.last - plan.first + 1) + ' frames differ';
    align.value = view.align;
    for (const key of ['start', 'victory'])
      align.querySelector<HTMLOptionElement>('[value=' + key + ']')!.disabled = !a.record || !b.record;
    get('[data-shift]').hidden = view.align !== 'manual';
    shift.value = String(plan.offset);
    shift.min = String(1 - a.end);
    shift.max = String(b.end - 1);
    range.min = position.min = String(plan.first);
    range.max = position.max = String(plan.last);
    button('first').disabled = plan.differences.length === 0;
    button('victory').hidden = !a.record || a.record.victory < plan.first || a.record.victory > plan.last;
    button('other').hidden =
      !b.record || b.record.victory - plan.offset < plan.first || b.record.victory - plan.offset > plan.last;
    get('.roll').hidden = false;
    drawOverview(overview, plan);
    memory.show(undefined);
    memory.set(view.watches);
    notice.textContent = '';
    show(frame);
    if (player) void update(frame);
    const url = writeLink(a, b, pair.view);
    history.replaceState(null, '', url ?? location.pathname);
  }

  function sync() {
    if (!pair) return;
    const { a, b, view } = pair;
    try {
      const mode = align.value as Alignment;
      const plan = compareInputs(a, b, mode, shift.valueAsNumber);
      const frame = Math.max(plan.first, Math.min(view.frame, plan.last));
      use(a, b, { ...view, frame, align: mode, offset: plan.offset }, false, plan);
      error.hidden = true;
    } catch (e) {
      align.value = view.align;
      shift.value = String(view.offset);
      problem(e);
    }
  }

  // The slots may hold a replacement while its partner is still loading.
  // Only the committed pair backs the pictures, scores and downloads.
  function resetSlots() {
    slots.forEach((slot, index) => {
      slot.request?.abort();
      slot.request = undefined;
      slot.tape = index ? pair?.b : pair?.a;
      selectMovie(index, slot.tape);
    });
  }

  async function open(index: number, source: Recording | File, view?: PairView) {
    const slot = slots[index];
    if (slot.request) {
      const obsolete = slot.request;
      obsolete.abort();
      // Restoring a JSON session starts a single transaction for both slots.
      for (const side of slots) if (side.request === obsolete) side.request = undefined;
    }
    if (pair) slot.tape = index ? pair.b : pair.a;
    slot.request = new AbortController();
    const own = slot.request;
    pause();
    enable(false);
    error.hidden = true;
    selectMovie(index, slot.tape, source instanceof File ? undefined : source);
    const side = index ? 'B' : 'A';
    notice.textContent = 'Loading ' + side + '…';
    try {
      const t = await readTape(source, catalog, root.dataset.checksum!, own.signal);
      if (own.signal.aborted) return;
      slot.tape = t;
      if (!pair) selectMovie(index, t);
    } catch (e) {
      if (own.signal.aborted) return;
      selectMovie(index, slot.tape);
      problem('Run ' + side + ' · ' + (e instanceof Error ? e.message : String(e)));
    }
    slot.request = undefined;
    if (slots.some((s) => s.request)) {
      notice.textContent = 'Waiting for run ' + (index ? 'A' : 'B') + '…';
      return;
    }
    // A manual replacement supersedes a deep link even when the other
    // recording from that link finished downloading last.
    if (sessionId !== 0) view = undefined;
    const a = slots[0].tape,
      b = slots[1].tape;
    if (!a || !b) {
      get('[data-score]').textContent = 'Choose two recordings';
      notice.textContent =
        a || b
          ? 'One recording is ready. Open the other side to compare.'
          : 'Open an FM2 on each side to compare.';
      return;
    }
    if (pair?.a === a && pair?.b === b) {
      notice.textContent = '';
      enable(true);
      return;
    }
    try {
      use(a, b, view ?? defaultView(), !view);
    } catch (e) {
      problem(e);
      use(a, b, defaultView(), true);
    }
  }

  async function restore(file: File) {
    if (file.size > maxSessionBytes) return problem('Choose a session of 12MiB or less.');
    const id = ++sessionId;
    pause();
    resetSlots();
    enable(false);
    error.hidden = true;
    notice.textContent = 'Opening the comparison…';
    try {
      const saved = await importSession(await file.text(), catalog);
      if (id !== sessionId) return;
      const own = new AbortController();
      slots.forEach((slot) => (slot.request = own));
      const [a, b] = await Promise.all(
        [saved.a, saved.b].map((source) => readTape(source, catalog, root.dataset.checksum!, own.signal)),
      );
      if (id !== sessionId) return;
      use(a, b, saved.view);
    } catch (e) {
      if (id !== sessionId) return;
      notice.textContent = '';
      problem(e);
    } finally {
      if (id === sessionId) {
        slots.forEach((slot) => {
          slot.request?.abort();
          slot.request = undefined;
        });
        enable(!!pair);
      }
    }
  }

  slots.forEach((slot, i) => {
    slot.pick.onchange = () => {
      const source = catalog.find((m) => m.id === slot.pick.value);
      if (source) {
        sessionId++;
        void open(i, source);
      }
    };
    slot.open.onclick = () => slot.local.click();
    slot.local.onchange = () => {
      const file = slot.local.files?.[0];
      slot.local.value = '';
      if (file) {
        sessionId++;
        void open(i, file);
      }
    };
  });

  play.onclick = start;
  speed.onchange = () => {
    due = performance.now();
  };
  button('restart').onclick = () => pair && seek(pair.plan.first);
  button('prev').onclick = () => seek(target - 1);
  button('next').onclick = () => seek(target + 1);
  button('memory-next').onclick = () => seek(target + 1);
  button('memory-prev').onclick = () => seek(target - 1);
  button('cancel').onclick = pause;
  button('first').onclick = () => pair && seek(pair.plan.differences[0]);
  button('earlier').onclick = () => pair && seek(adjacent(pair.plan.differences, pair.view.frame).before);
  button('later').onclick = () => pair && seek(adjacent(pair.plan.differences, pair.view.frame).after);
  button('victory').onclick = () => pair?.a.record && seek(pair.a.record.victory);
  button('other').onclick = () => pair?.b.record && seek(pair.b.record.victory - pair.plan.offset);
  button('swap').onclick = () => {
    if (pair)
      use(pair.b, pair.a, {
        ...pair.view,
        frame: pair.view.frame + pair.plan.offset,
        offset: -pair.plan.offset,
      });
  };
  toggle.onclick = () => {
    if (pair) {
      video = !video;
      seek(pair.view.frame);
    }
  };
  range.oninput = () => seek(range.valueAsNumber);
  position.onfocus = pause;
  get('form[data-position]').onsubmit = (e) => {
    e.preventDefault();
    const frame = position.valueAsNumber;
    position.blur();
    seek(frame);
  };
  position.onblur = () => {
    position.value = String(target);
  };
  align.onchange = shift.onchange = sync;
  port.onchange = width.onchange = redraw;
  chart.onclick = (e) => {
    if (!pair || transport.disabled) return;
    const frame = columnAt(chart, e.clientX, pair.view.frame, Number(width.value));
    if (frame !== undefined && frame >= pair.plan.first && frame <= pair.plan.last) seek(frame);
  };
  const resize = new ResizeObserver(() => {
    if (pair) {
      drawOverview(overview, pair.plan);
      redraw();
    }
  });
  resize.observe(chart);
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) pause();
  });
  document.addEventListener('keydown', (e) => {
    if (
      e.ctrlKey ||
      e.metaKey ||
      e.altKey ||
      transport.disabled ||
      !pair ||
      document.querySelector('dialog[open]')
    )
      return;
    if ((e.target as HTMLElement).closest('input,select,button,summary,a,textarea,[contenteditable]')) return;
    const step = e.shiftKey ? 10 : 1;
    switch (e.key) {
      case ' ':
        start();
        break;
      case 'ArrowLeft':
        seek(target - step);
        break;
      case 'ArrowRight':
        seek(target + step);
        break;
      case '[':
        button('earlier').click();
        break;
      case ']':
        button('later').click();
        break;
      default:
        return;
    }
    e.preventDefault();
  });

  button('share').onclick = async () => {
    if (!pair) return;
    pause();
    const url = writeLink(pair.a, pair.b, pair.view);
    if (!url) return;
    history.replaceState(null, '', url);
    try {
      await navigator.clipboard.writeText(location.href);
      notice.textContent = 'Frame link copied.';
    } catch {
      notice.textContent = 'Copy the frame link from the address bar.';
    }
  };
  button('csv').onclick = () => {
    if (pair) save('inputs.csv', exportCsv(pair.a, pair.b, pair.plan), 'text/csv');
  };
  button('save').onclick = () => {
    if (pair) {
      pause();
      save('comparison.json', exportSession(pair.a, pair.b, pair.view), 'application/json');
    }
  };
  for (const side of ['a', 'b'] as const) {
    button('download-' + side).onclick = () => {
      if (pair) save('run-' + side + '.fm2', pair[side].bytes.slice(), 'application/octet-stream');
    };
  }
  const session = get<HTMLInputElement>('[data-session]');
  button('load').onclick = () => session.click();
  session.onchange = () => {
    const file = session.files?.[0];
    session.value = '';
    if (file) void restore(file);
  };

  mountStorage(get('[data-storage]'), async (bytes, _, digest) => {
    if (digest !== root.dataset.image)
      throw Error('This ROM does not match the game revision. Check the cartridge and region.');
    pause();
    rom = bytes;
    video = true;
    error.hidden = true;
    player?.close();
    if (pair) {
      player = new ComparisonPlayer(rom, pair.a, pair.b);
      await update(pair.view.frame);
    }
  });

  try {
    const source = readLink(location.search, catalog);
    if (source) {
      void open(0, source.a, source.view);
      void open(1, source.b, source.view);
    } else {
      const first = catalog.find((m) => m.id === root.dataset.initial) ?? catalog[0];
      const other = first && partner(catalog, first);
      if (first) void open(0, first);
      if (other) void open(1, other);
      else slots[1].pick.value = '';
      if (!first) {
        slots.forEach((slot) => (slot.pick.disabled = true));
        get('[data-score]').textContent = 'Open a local FM2 for A and B';
      }
    }
  } catch (e) {
    problem(e);
    get('[data-score]').textContent = 'Choose two recordings';
  }
}
