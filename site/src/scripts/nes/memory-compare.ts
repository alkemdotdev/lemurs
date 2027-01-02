import type { PairSnapshot } from './compare-data';

const hex = (n: number, length = 4) => '$' + n.toString(16).toUpperCase().padStart(length, '0');
const addresses = Array.from({ length: 2048 }, (_, i) => i);
const pageSize = 16;

// Retain focus while advancing the replay. Replace the table rows only when
// the set of displayed addresses changes, then patch individual byte values.
function table(body: HTMLTableSectionElement, labels: Record<number, string>, change: (n: number) => void) {
  let shown: number[] = [];
  return (rows: number[], pair: PairSnapshot, watched: number[], decimal: boolean) => {
    if (rows.length !== shown.length || rows.some((n, i) => shown[i] !== n)) {
      shown = rows.slice();
      body.replaceChildren();
      for (const n of rows) {
        const row = body.insertRow();
        const title = row.insertCell();
        title.textContent = hex(n);
        if (labels[n]) {
          const name = document.createElement('small');
          name.textContent = labels[n];
          title.append(name);
        }
        for (let i = 0; i < 3; i++) row.insertCell();
        const button = document.createElement('button');
        button.type = 'button';
        button.onclick = () => change(n);
        row.insertCell().append(button);
      }
    }
    const repr = (n: number) => (decimal ? String(n) : hex(n, 2));
    rows.forEach((n, i) => {
      const a = pair.a.ram[n],
        b = pair.b.ram[n];
      const row = body.rows[i];
      row.classList.toggle('changed', a !== b);
      const verb = watched.includes(n) ? 'Remove' : 'Watch';
      const button = row.cells[4].querySelector('button')!;
      if (button.textContent !== verb) {
        button.textContent = verb;
        button.setAttribute('aria-label', verb + ' ' + hex(n));
      }
      [repr(a), repr(b), (b > a ? '+' : '') + (b - a)].forEach((text, i) => {
        if (row.cells[i + 1].textContent !== text) row.cells[i + 1].textContent = text;
      });
    });
  };
}

export function mountMemory(
  root: HTMLElement,
  onWatch: (addresses: number[]) => void,
  scan: (address?: number) => void,
) {
  const field = root.querySelector<HTMLInputElement>('[data-watch] input')!;
  const preset = root.querySelector<HTMLSelectElement>('[data-preset]')!;
  const decimal = root.querySelector<HTMLInputElement>('[data-decimal]')!;
  const only = root.querySelector<HTMLInputElement>('[data-diff-only]')!;
  const detail = root.querySelector<HTMLDetailsElement>('[data-full-ram]')!;
  const tableWatch = root.querySelector<HTMLTableElement>('[data-watches]')!;
  const back = root.querySelector<HTMLButtonElement>('[data-page-back]')!;
  const next = root.querySelector<HTMLButtonElement>('[data-page-next]')!;
  const error = root.querySelector<HTMLElement>('[data-watch-error]')!;
  const picker = root.querySelector<HTMLSelectElement>('[data-scan-address]')!;
  const watchScan = root.querySelector<HTMLButtonElement>('[data-first-watch]')!;
  const result = root.querySelector<HTMLElement>('[data-ram-result]')!;
  const labels = JSON.parse(root.dataset.labels!) as Record<number, string>;
  const watches = table(tableWatch.tBodies[0], labels, change);
  const ram = table(detail.querySelector('tbody')!, labels, change);
  let watched: number[] = [],
    pair: PairSnapshot | undefined,
    page = 0;

  function show(snapshot: PairSnapshot | undefined) {
    pair = snapshot;
    root.querySelector<HTMLElement>('[data-memory]')!.hidden = !pair;
    if (!pair) return;
    const count = pair.changed.length;
    root.querySelector('[data-ram-count]')!.textContent =
      count.toLocaleString('en-US') + ' of 2,048 bytes differ';
    tableWatch.hidden = !watched.length;
    watches(watched, pair, watched, decimal.checked);
    if (!detail.open) return;
    const rows = only.checked ? pair.changed : addresses;
    page = Math.max(0, Math.min(page, Math.ceil(rows.length / pageSize) - 1));
    const start = page * pageSize;
    back.disabled = page === 0;
    next.disabled = start + pageSize >= rows.length;
    root.querySelector('[data-page]')!.textContent = rows.length
      ? start + 1 + '–' + Math.min(start + pageSize, rows.length) + ' of ' + rows.length
      : 'All bytes match';
    ram(rows.slice(start, start + pageSize), pair, watched, decimal.checked);
  }

  function set(list: number[]) {
    const old = picker.value;
    watched = list;
    picker.replaceChildren(...watched.map((n) => new Option(hex(n), String(n))));
    if (old && watched.includes(Number(old))) picker.value = old;
    picker.disabled = watchScan.disabled = !watched.length;
    error.textContent = '';
    result.textContent = '';
    show(pair);
  }

  function change(n: number) {
    if (watched.includes(n)) set(watched.filter((v) => v !== n));
    else if (watched.length >= 8) {
      error.textContent = 'Remove an address before adding a ninth watch.';
      return;
    } else {
      set([...watched, n]);
      picker.value = String(n);
    }
    onWatch(watched);
  }

  function add(n: number) {
    if (watched.includes(n)) {
      picker.value = String(n);
      error.textContent = hex(n) + ' is already on the watch list.';
      return;
    }
    change(n);
  }

  root.querySelector<HTMLFormElement>('[data-watch]')!.onsubmit = (e) => {
    e.preventDefault();
    const raw = field.value.trim().replace(/^(\$|0x)/i, '');
    const address = parseInt(raw, 16);
    if (!/^[a-f\d]{1,4}$/i.test(raw) || address > 0x7ff) {
      error.textContent = 'Enter a hexadecimal RAM address from $0000 through $07FF.';
      return;
    }
    add(address);
    field.value = '';
  };
  preset.hidden = !Object.keys(labels).length;
  preset.onchange = () => {
    if (preset.value) add(Number(preset.value));
    preset.value = '';
  };
  decimal.onchange = detail.ontoggle = () => show(pair);
  only.onchange = () => {
    page = 0;
    show(pair);
  };
  back.onclick = () => {
    page--;
    show(pair);
  };
  next.onclick = () => {
    page++;
    show(pair);
  };
  root.querySelector<HTMLButtonElement>('[data-first-ram]')!.onclick = () => scan();
  watchScan.onclick = () => scan(Number(picker.value));
  return { show, set, result };
}
