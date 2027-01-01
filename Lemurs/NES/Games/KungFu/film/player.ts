import { chapters } from './chapters';
import observations from './events.json';
import images from '../frames/index.json';

// Each sheet is 8 × 8 native pictures in row-major order. Only the current
// pair and a short look-ahead need to be decoded, even for a full run.
type Name = keyof typeof images;
type Scene = 'full' | Exclude<Name, 'run'>;
type Reading = [
  number,
  string,
  string | null,
  string | null,
  string | null,
  string | null,
  number | null,
];
type Track = { first: number; last: number; changes: Reading[]; images: string[] };
const count = 64;
const tracks = {} as Record<Name, Track>;
for (const key of Object.keys(images) as Name[]) {
  const { first, last, changes } = observations[key];
  if (images[key].length !== Math.ceil((last - first + 1) / count) || changes[0][0] !== first)
    throw new Error('The recording is incomplete: ' + key);
  tracks[key] = { first, last, changes: changes as Reading[], images: images[key] };
}
const root = document.querySelector<HTMLElement>('#kung-film')!;
const get = <T extends HTMLElement = HTMLElement>(selector: string, parent: ParentNode = root) =>
  parent.querySelector<T>(selector)!;
const stage = get('#watch');
const scrub = get<HTMLInputElement>('.scrub');
const rate = get<HTMLSelectElement>('.actions select');
const single = get('.screens');
const sides = Array.from(root.querySelectorAll<HTMLElement>('.screen'));
const n = (frame: number) => frame.toLocaleString('en-US');
const label = (f: number) => 'Frame ' + n(f);
const clamp = (v: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, v));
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
const active = () => (scene === 'full' ? tracks.run : tracks[scene]);
const cache = new Map<string, Promise<HTMLImageElement>>();

function bitmap(t: Track, index: number) {
  const key = t.images[index];
  const cached = cache.get(key);
  if (cached) return cached;
  const image = new Image();
  image.src = '/replays/kungfu/' + key;
  const ready = image
    .decode()
    .then(() => {
      if (image.naturalWidth !== 2048 || image.naturalHeight !== 1920)
        throw new Error('Invalid replay sheet ' + key);
      return image;
    })
    .catch((error) => {
      cache.delete(key);
      throw error;
    });
  cache.set(key, ready);
  if (cache.size > 6) cache.delete(cache.keys().next().value!);
  return ready;
}

function draw(canvas: HTMLCanvasElement, image: HTMLImageElement, index: number, close: boolean) {
  const x = (index % 8) * 256 + (close ? focus : 0);
  const y = Math.floor((index % count) / 8) * 240 + (close ? 100 : 0);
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

// Readings apply from their first frame until the next change. Binary search
// works in either direction, including a seek to the last row of a sheet.
function reading(t: Track, row: number) {
  let lo = 0,
    hi = t.changes.length;
  while (lo + 1 < hi) {
    const mid = Math.floor((lo + hi) / 2);
    if (t.changes[mid][0] <= row) lo = mid;
    else hi = mid;
  }
  return t.changes[lo];
}
function display(side: HTMLElement, t: Track, row: number, img: HTMLImageElement) {
  const [, status, held, hp, boss, x, lives] = reading(t, row);
  draw(get('canvas', side), img, row - t.first, zoom);
  get('.x', side).textContent = x ?? '—';
  get('.status', side).textContent = status;
  get('.held', side).textContent = held ?? 'Not shown';
  get('.thomas', side).textContent = hp ?? '—';
  get('.boss', side).textContent = boss ?? '—';
  side.dataset.lives = String(lives ?? '');
  get('.pad', side).style.visibility = held === null ? 'hidden' : 'visible';
  for (const key of side.querySelectorAll<SVGElement>('[data-mask]')) {
    const button = ['A', 'B', 'Select', 'Start', 'Up', 'Down', 'Left', 'Right'][
      Math.log2(Number(key.dataset.mask))
    ];
    key.classList.toggle('pressed', !!held?.split(' + ').includes(button));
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
    'Could not load the replay. ' +
    (error instanceof Error ? error.message : 'Reload the page to retry.');
}
async function show(to: number) {
  const nonce = ++sequence;
  const f = (requested = clamp(to, first, last));
  const list = scene === 'full' ? [tracks.run] : [tracks.run, active()];
  const images = await Promise.all(list.map((t) => bitmap(t, Math.floor((f - t.first) / count))));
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
  root.dataset.ready = 'true';
  stage.removeAttribute('aria-busy');
  if (playing)
    for (const t of list) {
      const next = Math.floor((f - t.first) / count) + 1;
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
  const c = chapters.find((ch) => ch.scene === (key === 'early' ? 'final' : key));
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
  get('.ribbon span', sides[0]).textContent = 'Original run';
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
  link.download = 'kung-fu-frame-' + frame + (zoom ? '-crop' : '') + '.png';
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
        const c = chapters.find((ch) => ch.scene === (scene === 'early' ? 'final' : scene))!;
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
function readLink() {
  const query=new URLSearchParams(location.search);
  const target=location.hash==='#watch' ? query.get('scene')+'-'+query.get('frame') : location.hash.slice(1);
  const m=target.match(/^(full|final|early|turn|boomerang|giant|wizard)-(\d+)$/);
  if (m) choose(m[1] as Scene, Number(m[2]));
  else if (!stage.dataset.scene) choose('final');
  if (m || location.hash === '#watch') stage.scrollIntoView({ block: 'start' });
}
bind();
root.classList.add('loaded');
stage.hidden = false;
stage.tabIndex = -1;
readLink();
window.addEventListener('hashchange', readLink);
