import type { Snapshot } from './protocol';
import './ram.css';

const size = 0x800;
const perPage = 5;
const hex = (n: number, width = 2) => '$' + n.toString(16).toUpperCase().padStart(width, '0');
const address = (n: number) => hex(n, 4);
const count = (n: number) => n.toLocaleString('en-US');

function parseNumber(input: string, isAddress: boolean) {
  const text = input.trim();
  const digits = text.replace(/^(?:\$|0x)/i, '');
  const radix = isAddress || digits !== text ? 16 : 10;
  if (!(radix === 16 ? /^[\da-f]+$/i : /^\d+$/).test(digits)) return null;
  const n = parseInt(digits, radix);
  return n < (isAddress ? size : 256) ? n : null;
}

const filters = {
  Changed: (now: number, before: number) => now !== before,
  Unchanged: (now: number, before: number) => now === before,
  Increased: (now: number, before: number) => now > before,
  Decreased: (now: number, before: number) => now < before,
};

export function mountRam(
  root: HTMLElement,
  breakpoints: (addresses: number[]) => void,
  focusDisplay: () => void,
) {
  root.classList.add('nes-ram');
  root.innerHTML = `
    <p data-wait>Waiting for RAM.</p>
    <div data-ready hidden>
      <form class="ram-add">
        <label>Address <input name="address" value="$0000" autocomplete="off" spellcheck="false"></label>
        <button>Watch</button>
        <span>$0000–$07FF</span>
      </form>
      <p data-address-error role="alert"></p>
      <div class="ram-near" role="group" aria-label="Nearby bytes"></div>
      <p data-hint>Choose a byte to inspect it, then press Watch.</p>
      <div class="ram-watches"></div>
      <div class="ram-title"><strong>Search RAM</strong><button data-new>New search</button></div>
      <form class="ram-filter">
        <select aria-label="RAM filter">
          ${Object.keys(filters).map(name => '<option>' + name + '</option>').join('')}
          <option>Exact value</option>
        </select>
        <input aria-label="Exact byte" placeholder="0–255 or $FF" autocomplete="off" spellcheck="false" hidden>
        <button>Filter</button>
      </form>
      <p data-filter-error role="alert"></p>
      <p data-baseline>
        <span data-before></span>
        <span data-saved></span>
        <span data-live></span>
      </p>
      <table aria-label="RAM matches">
        <thead><tr><th>Address</th><th>Before</th><th>Saved</th><th>Live</th><th>Watch</th></tr></thead>
        <tbody></tbody>
      </table>
      <div class="ram-pages">
        <span role="status"></span>
        <button data-prev>Previous</button><button data-next>Next</button>
      </div>
    </div>`;
  const find = <T extends HTMLElement = HTMLElement>(selector: string) => root.querySelector<T>(selector)!;
  const input = find<HTMLInputElement>('[name=address]');
  const list = find('.ram-watches');
  const filter = find<HTMLSelectElement>('select');
  const value = find<HTMLInputElement>('.ram-filter input');
  const previous = find<HTMLButtonElement>('[data-prev]');
  const next = find<HTMLButtonElement>('[data-next]');
  const rows = find('tbody');
  const watches = new Map<number, HTMLElement>();
  let pausedAt: number | null = null;
  let selected = 0;
  const live = find('[data-live]');
  let position = '';
  const ram = new Uint8Array(size);
  let saved = ram.slice();
  let before: Uint8Array | undefined;
  let savedPosition = '';
  let matches: number[] = [];
  let start = 0;

  // Only the live cells change while playing. Keep keyboard focus and edits intact.
  function readByte(node: HTMLElement, at: number, decimal = false) {
    const byte = ram[at];
    const text = decimal ? `${hex(byte)} · ${byte}` : hex(byte);
    if (node.textContent !== text) node.textContent = text;
    node.classList.toggle('ram-changed', byte !== saved[at]);
  }

  const nearby = Array.from({ length: 8 }, (_, i) => {
    const button = document.createElement('button');
    button.innerHTML = '<small></small> <span></span>';
    button.onclick = () => inspect((selected & ~7) + i);
    find('.ram-near').append(button);
    return button;
  });

  function refresh() {
    nearby.forEach((button, i) => readByte(button.lastElementChild as HTMLElement, (selected & ~7) + i));
    watches.forEach((row, at) => readByte(row.querySelector('code')!, at, true));
    Array.from(rows.children).forEach((row, i) => readByte(row.querySelector('code')!, matches[start + i]));
  }

  function inspect(at: number, editing = false) {
    selected = at;
    if (!editing) input.value = address(at);
    find('[data-address-error]').textContent = '';
    nearby.forEach((button, i) => {
      const n = (selected & ~7) + i;
      button.firstElementChild!.textContent = address(n);
      button.setAttribute('aria-pressed', String(n === at));
    });
    refresh();
  }

  function pauseOnChange(at: number | null) {
    pausedAt = at;
    watches.forEach((row, n) => { row.querySelector<HTMLInputElement>('[type=checkbox]')!.checked = n === at; });
    breakpoints(at === null ? [] : [at]);
  }

  function watch(at: number) {
    inspect(at);
    if (!watches.has(at)) {
      const label = address(at);
      const row = document.createElement('div');
      row.className = 'ram-watch';
      row.innerHTML = `
        <button aria-label="Inspect ${label}">${label}</button>
        <input aria-label="Name for ${label}" placeholder="Name" maxlength="40" autocomplete="off">
        <code></code>
        <label><input type="checkbox" aria-label="Pause on change at ${label}"> Pause</label>
        <button aria-label="Remove watch ${label}">×</button>`;
      row.querySelector('button')!.onclick = () => inspect(at);
      row.querySelector('input')!.onkeydown = event => {
        if (event.key === 'Enter' && !event.isComposing) {
          event.preventDefault();
          focusDisplay();
        }
      };
      const toggle = row.querySelector<HTMLInputElement>('[type=checkbox]')!;
      toggle.onchange = () => pauseOnChange(toggle.checked ? at : null);
      row.querySelector<HTMLButtonElement>('button:last-child')!.onclick = () => {
        watches.delete(at);
        row.remove();
        if (pausedAt === at) pauseOnChange(null);
        updateWatches();
        input.focus();
      };
      watches.set(at, row);
      list.prepend(row);
      updateWatches();
      refresh();
      // New watches should leave the controller ready for the next input.
      focusDisplay();
      return;
    }
    watches.get(at)!.querySelector('input')!.focus();
  }

  function updateWatches() {
    find('[data-hint]').textContent = watches.size
      ? 'Pause when one watched byte changes.'
      : 'Choose a byte to inspect it, then press Watch.';
    Array.from(rows.children).forEach((row, i) => {
      const at = matches[start + i];
      const watched = watches.has(at);
      const button = row.querySelector<HTMLButtonElement>('td:last-child button')!;
      button.textContent = watched ? '✓' : '+';
      button.setAttribute('aria-label', (watched ? 'Edit watch ' : 'Watch ') + address(at));
    });
  }

  input.oninput = () => {
    const at = parseNumber(input.value, true);
    if (at !== null) inspect(at, true);
  };
  find('.ram-add').onsubmit = event => {
    event.preventDefault();
    const at = parseNumber(input.value, true);
    if (at === null) {
      find('[data-address-error]').textContent = 'Enter a hex address from $0000 to $07FF.';
      return;
    }
    watch(at);
  };

  function showPage() {
    rows.replaceChildren();
    for (const at of matches.slice(start, start + perPage)) {
      const label = address(at);
      const row = document.createElement('tr');
      row.innerHTML = `
        <td><button aria-label="Inspect match ${label}">${label}</button></td>
        <td>${before ? hex(before[at]) : '–'}</td><td>${hex(saved[at])}</td><td><code></code></td>
        <td><button></button></td>`;
      row.querySelector('button')!.onclick = () => inspect(at);
      row.querySelector<HTMLButtonElement>('td:last-child button')!.onclick = () => watch(at);
      rows.append(row);
    }
    updateWatches();
    previous.disabled = !start;
    next.disabled = start + perPage >= matches.length;
    find('table').hidden = !matches.length;
    find('[role=status]').textContent = matches.length
      ? `${count(start + 1)}–${count(start + rows.childElementCount)} of ${count(matches.length)}`
      : 'No matches';
    refresh();
  }

  function save(reset: boolean) {
    before = reset ? undefined : saved;
    saved = ram.slice();
    find('[data-before]').textContent = reset ? '' : 'Before · ' + savedPosition;
    savedPosition = position;
    find('[data-saved]').textContent = 'Saved · ' + savedPosition;
    start = 0;
    find('[data-filter-error]').textContent = '';
    showPage();
  }

  function newSearch() {
    matches = Array.from({ length: size }, (_, n) => n);
    save(true);
  }

  previous.onclick = () => { start -= perPage; showPage(); };
  next.onclick = () => { start += perPage; showPage(); };
  find('[data-new]').onclick = newSearch;
  filter.onchange = () => {
    value.hidden = filter.value !== 'Exact value';
    find('[data-filter-error]').textContent = '';
    if (!value.hidden) value.focus();
  };
  find('.ram-filter').onsubmit = event => {
    event.preventDefault();
    if (filter.value === 'Exact value') {
      const byte = parseNumber(value.value, false);
      if (byte === null) {
        find('[data-filter-error]').textContent = 'Enter 0–255 or a hex byte such as $FF.';
        return;
      }
      matches = matches.filter(n => ram[n] === byte);
    } else {
      const keep = filters[filter.value as keyof typeof filters];
      matches = matches.filter(n => keep(ram[n], saved[n]));
    }
    save(false);
  };

  const ready = find('[data-ready]');
  return {
    reset() {
      ready.hidden = true;
      find('[data-wait]').hidden = false;
      list.replaceChildren();
      watches.clear();
      updateWatches();
      filter.selectedIndex = 0;
      value.hidden = true;
      value.value = '';
      if (pausedAt !== null) pauseOnChange(null);
    },
    update({ ram: bytes, frame, cycles }: Pick<Snapshot, 'ram' | 'frame' | 'cycles'>) {
      if (bytes.length !== size) throw new RangeError('Expected 2,048 bytes of NES RAM.');
      ram.set(bytes);
      // A breakpoint can change RAM without completing the current frame.
      position = 'frame ' + count(frame) + ' at ' + count(cycles) + ' CPU cycles';
      live.textContent = 'Live · ' + position;
      if (ready.hidden) {
        ready.hidden = false;
        find('[data-wait]').hidden = true;
        newSearch();
        inspect(0);
      } else refresh();
    },
  };
}
