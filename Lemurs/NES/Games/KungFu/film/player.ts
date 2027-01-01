import type { Chapter } from './chapters.ts';
import type { Replays, Track } from './experiments.ts';

// The portable article and the site run the same player. In the site the
// reader selects a file. There is no network or persistence path for it.
const root = document.querySelector<HTMLElement>('#kung-film')!;
const get = <T extends HTMLElement = HTMLElement>(selector: string, parent: ParentNode = root) =>
  parent.querySelector<T>(selector)!;
const info: { chapters: Chapter[]; sheets: number; proof: Record<string, string> } = JSON.parse(
  get('#film-config').textContent!,
);
const stage = get('#watch');
const scrub = get<HTMLInputElement>('.scrub');
const controls = get('.actions');
const rate = get<HTMLSelectElement>('select', controls);
const single = get('.screens');
const sides = Array.from(root.querySelectorAll<HTMLElement>('.screen'));
const n = (frame: number) => frame.toLocaleString('en-US');
const label = (f: number) => 'Frame ' + n(f);
const clamp = (v: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, v));
type Scene = 'full' | keyof Replays;
const names = ['A', 'B', 'Select', 'Start', 'Up', 'Down', 'Left', 'Right'];
const buttons = (mask: number) =>
  names
    .filter((_, i) => mask & (1 << i))
    .reverse()
    .join(' + ') || 'Released';
let tracks: Replays;
let scene: Scene = 'final';
let frame = 12964,
  requested = frame,
  first = 1,
  last = 14256;
let zoom = false,
  focus = 54,
  sequence = 0,
  playing = false;
let playFrom = 0,
  began = 0,
  tick = 0,
  stopAt = 0;
const active = () => (scene === 'full' ? tracks.skim : tracks[scene]);
const cache = new Map<string, Promise<HTMLImageElement>>();

function bitmap(t: Track, index: number) {
  const key = t.rgbaSha256 + ':' + index;
  const cached = cache.get(key);
  if (cached) return cached;
  const img = new Image();
  img.src = 'data:image/webp;base64,' + t.images[index];
  const ready = img.decode().then(() => {
    if (
      img.naturalWidth !== 256 ||
      img.naturalHeight !== 240 * Math.min(info.sheets, t.rows.length - index * info.sheets)
    )
      throw new Error('Invalid replay sheet ' + index);
    return img;
  });
  cache.set(key, ready);
  if (cache.size > 12) cache.delete(cache.keys().next().value!);
  return ready;
}
function draw(canvas: HTMLCanvasElement, image: HTMLImageElement, index: number, close: boolean) {
  const x = close ? focus : 0,
    y = (index % info.sheets) * 240 + (close ? 100 : 0);
  const w = close ? 128 : 256,
    h = close ? 96 : 240;
  if (canvas.width !== w) {
    canvas.width = w;
    canvas.height = h;
  }
  const ctx = canvas.getContext('2d', { alpha: false })!;
  ctx.imageSmoothingEnabled = false;
  ctx.drawImage(image, x, y, w, h, 0, 0, w, h);
}
function display(side: HTMLElement, t: Track, row: number, img: HTMLImageElement) {
  const idx = row - t.first;
  const [pad, floor, mode, lives, hp, boss] = t.rows[idx];
  draw(get('canvas', side), img, idx, zoom);
  const title =
    row < 9
      ? 'Power-on'
      : mode === 6
        ? 'Rescue'
        : mode === 2 && hp > 48
          ? 'Life lost'
          : mode === 2
            ? 'In play'
            : mode === 1
              ? 'Ready'
              : mode === 3
                ? 'Stairs'
                : 'Bonus';
  get('.x', side).textContent =
    (mode === 2 || mode === 3) && t.rows[idx][6] < 4096 ? n(t.rows[idx][6]) + ' px' : '—';
  get('.status', side).textContent =
    (floor < 5 && row >= 9 ? 'Floor ' + (floor + 1) + ' · ' : '') + title;
  get('.held', side).textContent = buttons(pad);
  get('.thomas', side).textContent =
    mode === 2 && hp > 48 ? 'Hit' : mode === 2 || (mode === 3 && hp <= 48) ? hp + ' HP' : '—';
  get('.boss', side).textContent =
    mode === 2 && boss <= 48 ? boss + ' HP' : boss >= 240 && row > 9 && mode !== 1 ? 'KO' : '—';
  side.dataset.lives = String(lives);
  for (const key of side.querySelectorAll<SVGElement>('[data-mask]')) {
    key.classList.toggle('pressed', (Number(key.dataset.mask) & pad) !== 0);
  }
}
function time(f: number) {
  const ms = Math.round((Math.max(0, Math.min(13125, f) - 487) * 59561000) / 3579546);
  return (
    Math.floor(ms / 60000) +
    ':' +
    String(Math.floor(ms / 1000) % 60).padStart(2, '0') +
    '.' +
    String(ms % 1000).padStart(3, '0')
  );
}
function fail(error: unknown) {
  pause();
  const message = get('#film-error');
  message.hidden = false;
  message.textContent =
    'This replay could not be displayed. ' +
    (error instanceof Error ? error.message : 'Check the local file.');
}
async function show(to: number) {
  const nonce = ++sequence;
  const f = (requested = clamp(to, first, last));
  const list = scene === 'full' ? [tracks.skim] : [tracks.skim, active()];
  const images = await Promise.all(list.map((t) => bitmap(t, Math.floor((f - t.first) / info.sheets))));
  if (nonce !== sequence) return;
  // Commit both pictures, both controllers and the counter in one paint.
  list.forEach((t, i) => display(sides[i], t, f, images[i]));
  frame = f;
  scrub.value = String(f);
  get('.position').textContent = label(f) + (zoom ? ' · x = ' + focus + ' px' : '');
  get('.pace').textContent =
    f < 487 ? 'Before READY' : f >= 13125 ? 'Finish  ' + time(f) : 'Run  ' + time(f);
  get('.screens').classList.toggle('close', zoom);
  stage.dataset.scene = scene;
  stage.dataset.frame = String(frame);
  stage.removeAttribute('aria-busy');
  if (playing)
    for (const t of list) {
      const next = Math.floor((f - t.first) / info.sheets) + 1;
      if (next < t.images.length) void bitmap(t, next).catch(fail);
    }
}
const playButton = get<HTMLButtonElement>('[data-act="play"]');
function pause() {
  playing = false;
  cancelAnimationFrame(tick);
  get('span', playButton).textContent = 'Play';
  playButton.setAttribute('aria-pressed', 'false');
}
function animate(now: number) {
  if (!playing) return;
  const f = Math.min(
    stopAt,
    playFrom + Math.floor(((now - began) * Number(rate.value) * 3579546) / 59561000),
  );
  if (f !== requested) void show(f).catch(fail);
  if (f === stopAt) pause();
  else tick = requestAnimationFrame(animate);
}
function play(until = last) {
  if (playing) {
    pause();
    return;
  }
  if (requested === last) void show(first).catch(fail);
  stopAt = until;
  playing = true;
  playFrom = requested;
  began = performance.now();
  get('span', playButton).textContent = 'Pause';
  playButton.setAttribute('aria-pressed', 'true');
  tick = requestAnimationFrame(animate);
}
function seek(f: number) {
  pause();
  void show(f).catch(fail);
}
function choose(key: Scene, row?: number) {
  pause();
  // A different input can show a different picture at the same row.
  // Never label the previous capture with the new input during decoding.
  stage.setAttribute('aria-busy', 'true');
  delete stage.dataset.frame;
  delete stage.dataset.scene;
  const c = info.chapters.find((ch) => ch.scene === (key === 'early' ? 'final' : key));
  if (!c || (row !== undefined && (row < tracks[c.scene].first || row > tracks[c.scene].last))) {
    if (key !== 'early') key = 'full';
  }
  scene = key;
  const full = scene === 'full';
  get('[data-act=exchange]').hidden = full;
  const t = active();
  first = t.first;
  last = t.last;
  focus = full ? 64 : c!.focus;
  zoom = false;
  get('[data-act="zoom"]').setAttribute('aria-pressed', 'false');
  sides[1].hidden = full;
  single.classList.toggle('solo', full);
  scrub.min = String(first);
  scrub.max = String(last);
  rate.value = full ? '1' : '0.5';
  get('.ribbon span', sides[0]).textContent = 'Skim · original';
  get('.ribbon span', sides[1]).textContent =
    scene === 'early' ? 'Omit B on frame 12,958' : c?.comparison || '';
  get('#scene-name').textContent = full
    ? 'Watch the full Game A run'
    : scene === 'early'
      ? 'Thomas still wins without B on frame 12,958'
      : c!.title;
  get('#scene-info').textContent = full
    ? 'Watch the entire run from power-on, including the neutral frames after the final jump. Select a floor above to compare the matched inputs.'
    : scene === 'early'
      ? 'Both runs land the kick on frame 12,961. Now remove B one frame later to see the miss.'
      : c!.lead;
  const marks = get('#bookmarks');
  marks.replaceChildren();
  const jump = (id: Scene, f: number, text: string) => {
    const b = document.createElement('button');
    b.type = 'button';
    b.textContent = text;
    b.dataset.scene = id;
    b.dataset.frame = String(f);
    marks.append(b);
  };
  if (full) {
    for (const [i, r] of [487, 3044, 6057, 8603, 11660, 12961, 13124, 13125, 13865].entries())
      jump(
        'full',
        r,
        [
          'Start',
          'Floor 2',
          'Floor 3',
          'Floor 4',
          'Floor 5',
          'Mr. X falls',
          'Before stop',
          'Stop',
          'Rescue',
        ][i],
      );
  } else if (c) {
    const cue = scene === 'early' ? 12958 : c.cue;
    jump(scene, cue, 'Input · ' + n(cue));
    jump(scene, c.poster, 'Result · ' + n(c.poster));
    if (scene === 'final' || scene === 'early')
      jump(
        scene === 'early' ? 'final' : 'early',
        12964,
        scene === 'early' ? 'Remove the second B' : 'Remove the first B',
      );
    if (scene !== 'early') jump(scene, c.loss, 'Life lost · ' + n(c.loss));
  }
  for (const b of root.querySelectorAll<HTMLButtonElement>('.film-nav button')) {
    const selected = full
      ? b.dataset.scene === 'full' &&
        (row === 13125 ? b.dataset.frame === '13125' : b.dataset.frame === '1')
      : b.dataset.scene === c?.scene;
    b.setAttribute('aria-pressed', String(selected));
  }
  void show(row ?? c?.poster ?? first).catch(fail);
}
function step(delta: number) {
  seek(requested + delta);
}
function saveStill() {
  pause();
  const img = get<HTMLCanvasElement>('canvas', sides[0]);
  const link = document.createElement('a');
  link.download = 'Skim-' + frame + (zoom ? '-crop' : '') + '.png';
  link.href = img.toDataURL('image/png');
  link.click();
}

function bind() {
  scrub.oninput = () => seek(Number(scrub.value));
  rate.onchange = () => {
    if (playing) {
      pause();
      play(stopAt);
    }
  };
  root.addEventListener('click', (ev) => {
    const b = (ev.target as Element).closest<HTMLButtonElement>('button');
    if (!b) return;
    if (b.dataset.scene) {
      const row = b.dataset.frame ? Number(b.dataset.frame) : undefined;
      choose(b.dataset.scene as Scene, row);
      if (!stage.contains(b)) stage.scrollIntoView({ block: 'start' });
      if (!stage.contains(b)) stage.focus({ preventScroll: true });
      return;
    }
    switch (b.dataset.act) {
      case 'play':
        play();
        break;
      case 'exchange': {
        const c = info.chapters.find((ch) => ch.scene === (scene === 'early' ? 'final' : scene))!;
        seek(Math.max(first, c.cue - 31));
        play(Math.min(last, c.poster + 35));
        break;
      }
      case 'restart':
        seek(first);
        play();
        break;
      case 'prev':
        step(-1);
        break;
      case 'next':
        step(1);
        break;
      case 'zoom':
        zoom = !zoom;
        b.setAttribute('aria-pressed', String(zoom));
        seek(requested);
        break;
      case 'still':
        saveStill();
        break;
      case 'run':
        choose('full', 487);
        play();
        break;
    }
  });
  document.addEventListener('keydown', (e) => {
    if (e.altKey || e.ctrlKey || e.metaKey || e.target instanceof HTMLSelectElement) return;
    if (stage.getBoundingClientRect().bottom < 0 || stage.getBoundingClientRect().top > innerHeight)
      return;
    if (e.key === 'ArrowLeft' || e.key === 'ArrowRight') {
      e.preventDefault();
      step(e.key === 'ArrowLeft' ? -1 : 1);
    } else if (e.code === 'Space' && !(e.target instanceof HTMLButtonElement)) {
      e.preventDefault();
      play();
    }
  });
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) pause();
  });
}
async function start(raw: string) {
  const pack: Replays = JSON.parse(raw);
  for (const key of Object.keys(info.proof) as (keyof Replays)[]) {
    const t = pack[key];
    if (
      t?.rgbaSha256 !== info.proof[key] ||
      !Array.isArray(t.images) ||
      t.images.length !== Math.ceil((t.last - t.first + 1) / info.sheets) ||
      t.rows.length !== t.last - t.first + 1 ||
      t.images.some((i) => typeof i !== 'string' || !i.startsWith('UklGR'))
    )
      throw new Error('Expected the verified ' + key + ' recording.');
  }
  tracks = pack;
  get('#film-error').hidden = true;
  get('#film-load').hidden = true;
  root.classList.add('loaded');
  stage.hidden = false;
  stage.tabIndex = -1;
  bind();
  const m = location.hash.match(/^#(full|final|early|turn|boomerang|giant|wizard)-(\d+)$/);
  if (m) choose(m[1] as Scene, Number(m[2]));
  else choose('final');
  if (m || location.hash === '#watch') stage.scrollIntoView({ block: 'start' });
  for (const canvas of root.querySelectorAll<HTMLCanvasElement>('[data-still]')) {
    const index = Number(canvas.dataset.still) - 1;
    const img = await bitmap(tracks.skim, Math.floor(index / info.sheets));
    draw(canvas, img, index, false);
  }
  root.dataset.ready = 'true';
}
const embedded = document.querySelector('#film-data');
if (embedded) void start(embedded.textContent!).catch(fail);
else
  get<HTMLInputElement>('input[type=file]').onchange = async (e) => {
    const file = (e.target as HTMLInputElement).files?.[0];
    if (!file) return;
    if (file.size > 64 * 1024 * 1024) return fail(new Error('Expected a file smaller than 64 MiB.'));
    try {
      await start(await file.text());
    } catch (error) {
      fail(error);
    }
  };
