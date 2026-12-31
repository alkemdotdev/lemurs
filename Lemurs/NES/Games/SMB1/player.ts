import { differences, frames, measure, tracks, windowAt } from './opening';

const player = document.querySelector<HTMLElement>('#comparison .player')!;
const slider = player.querySelector('input')!;
const speed = player.querySelector('select')!;
const play = player.querySelector<HTMLButtonElement>('[data-play]')!;
const prev = player.querySelector<HTMLButtonElement>('[data-prev]')!;
const next = player.querySelector<HTMLButtonElement>('[data-next]')!;
const values = player.querySelectorAll('.values span');
const columns = player.querySelectorAll<HTMLElement>('.sample');
let timer: number | undefined;

function render(frame: number) {
  const row = frames[frame - 1];
  for (const run of tracks) {
    const { held, x } = row[run];
    const panel = player.querySelector(`[data-run="${run}"]`)!;
    panel.querySelector('[data-x]')!.textContent = 'X ' + measure(x, 'px');
    const label = panel.querySelector('[data-held]')!;
    label.textContent = held || 'Released';
    label.toggleAttribute('data-empty', !held);
    panel.querySelector('.pad')!.setAttribute('aria-label', held ? 'Held ' + held : 'No buttons held');
    for (const key of panel.querySelectorAll<SVGElement>('[data-key]')) {
      key.classList.toggle('held', key.dataset.key === held);
    }
  }

  windowAt(frame).forEach((sample, i) => {
    const column = columns[i];
    column.toggleAttribute('data-selected', sample.frame === frame);
    column.querySelector('span')!.textContent = String(sample.frame);
    column.querySelectorAll('i').forEach((cell, j) => {
      cell.toggleAttribute('data-different', sample[differences[j].field] > 0);
    });
  });
  differences.forEach(({ field, label, unit }, i) => {
    const value = measure(row[field], unit);
    values[i].textContent = value;
    values[i].setAttribute('aria-label', label + ' difference, ' + value);
  });
  slider.valueAsNumber = frame;
  slider.setAttribute('aria-valuetext', `Frame ${frame} of ${frames.length}`);
  player.querySelector('output')!.value = 'Frame ' + frame;
  player.dataset.frame = String(frame);
  prev.disabled = frame === 1;
  next.disabled = frame === frames.length;
  if (next.disabled) pause();
}

function pause() {
  window.clearInterval(timer);
  timer = undefined;
  player.removeAttribute('data-running');
  play.setAttribute('aria-label', next.disabled ? 'Replay' : 'Play');
}

function start() {
  if (next.disabled) render(1);
  player.setAttribute('data-running', '');
  play.setAttribute('aria-label', 'Pause');
  timer = window.setInterval(() => render(slider.valueAsNumber + 1), 1000 / Number(speed.value));
}

function seek(frame: number) {
  render(frame);
  pause();
}

function fromLink() {
  const frame = Number(new URL(location.href).searchParams.get('frame'));
  seek(Number.isInteger(frame) && frame >= 1 && frame <= frames.length ? frame : Number(slider.defaultValue));
}

slider.oninput = () => seek(slider.valueAsNumber);
prev.onclick = () => seek(slider.valueAsNumber - 1);
next.onclick = () => seek(slider.valueAsNumber + 1);
player.querySelector<HTMLButtonElement>('[data-reset]')!.onclick = () => seek(1);
play.onclick = () => timer === undefined ? start() : pause();
speed.onchange = () => {
  if (timer !== undefined) {
    pause();
    start();
  }
};
document.addEventListener('visibilitychange', () => { if (document.hidden) pause(); });

for (const link of document.querySelectorAll<HTMLAnchorElement>('[data-jump]')) {
  link.onclick = event => {
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    history.pushState(null, '', link.href);
    fromLink();
    slider.focus({ preventScroll: true });
    player.scrollIntoView({ block: 'nearest' });
  };
}
window.addEventListener('popstate', fromLink);
fromLink();
player.querySelector<HTMLElement>('.controls')!.hidden = false;
