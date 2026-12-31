import { visit } from 'jsonc-parser';
import { identity, lean, names, record, tetanes } from '../lib/latch';

const form = document.querySelector<HTMLFormElement>('#latch')!;
const file = form.querySelector<HTMLInputElement>('#file')!;
const comparison = form.querySelector('#comparison')!;
const message = form.querySelector('#message')!;
const field = (name: string) => form.elements.namedItem(name) as HTMLInputElement | HTMLSelectElement;
const reading = (name: string) => field(name).value.toUpperCase();

function compare() {
  const completed = names.filter(name => field(name).validity.valid);
  for (const name of names) {
    const cells = field(name).closest('tr')!.cells;
    [lean, tetanes].forEach(({ readings }, index) => {
      const differs = completed.includes(name) && reading(name) !== readings[name];
      cells[index + 2].classList.toggle('differs', differs);
    });
  }
  const differences = (run: typeof lean) => completed.filter(name => reading(name) !== run.readings[name]);
  const summary = (label: string, run: typeof lean) => {
    const different = differences(run);
    return different.length ? `Differs from ${label} at ${different.join(', ')}.` : `Matches ${label}.`;
  };
  comparison.textContent = completed.length === names.length
    ? summary('Lean', lean) + ' ' + summary('TetaNES', tetanes)
    : `${completed.length} of ${names.length} readings entered.`;
}

form.addEventListener('input', () => {
  message.textContent = '';
  compare();
});

form.addEventListener('submit', event => {
  event.preventDefault();
  const profile = Object.fromEntries(Object.keys(lean.profile).map(name => {
    const value = field(name).value;
    if (name === 'warmupSeconds') {
      // Only convert decimal digits that can fit the schema's 10-digit limit.
      if (value === '') return [name, null];
      return [name, /^[0-9]{1,10}$/.test(value) ? Number(value) : NaN];
    }
    return [name, value || 'unknown'];
  }));
  const readings = Object.fromEntries(names.map(name => [name, reading(name)]));
  const result = record.safeParse({ ...identity, profile, readings });
  if (!result.success) {
    const name = String(result.error.issues[0].path.at(-1));
    message.textContent = name === 'warmupSeconds'
      ? 'Enter whole seconds from 0 to 2147483647 or leave warm-up blank.'
      : `Check ${name}. Use up to 120 printable characters.`;
    field(name).focus();
    return;
  }

  const url = URL.createObjectURL(new Blob([JSON.stringify(result.data, null, 2) + '\n'], { type: 'application/json' }));
  const link = document.createElement('a');
  link.href = url;
  link.download = `latch-${profile.kind}-${profile.start}.json`;
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
});

// Match record.py. JSON.parse alone loses duplicate keys and rounds long decimals.
function checkTokens(raw: string) {
  const objects: Set<string>[] = [];
  visit(raw, {
    onObjectBegin() { objects.push(new Set()); },
    onObjectEnd() { objects.pop(); },
    onObjectProperty(key) {
      const keys = objects.at(-1)!;
      if (keys.has(key)) throw new Error('Repeated key');
      keys.add(key);
    },
    onLiteralValue(value, start, length) {
      if (typeof value === 'number' && !/^-?\d+$/.test(raw.slice(start, start + length))) {
        throw new Error('Expected whole seconds');
      }
    },
  });
}

form.querySelector('#open')!.addEventListener('click', () => file.click());
file.addEventListener('change', async () => {
  const selected = file.files?.[0];
  if (!selected) return;
  file.value = '';
  if (selected.size > 16 * 1024) {
    message.textContent = 'Choose a Latch JSON file no larger than 16 KiB.';
    return;
  }
  let input: unknown;
  try {
    // Keep a leading BOM so JSON.parse rejects it just like record.py.
    const raw = new TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decode(await selected.arrayBuffer());
    input = JSON.parse(raw);
    checkTokens(raw);
  } catch {
    message.textContent = 'Could not read this JSON file. Use unique keys and whole seconds.';
    return;
  }
  const result = record.safeParse(input);
  if (!result.success) {
    const path = result.error.issues[0].path.join('.') || 'record';
    message.textContent = `Invalid Latch v1 file. Check ${path}. Your entries are unchanged.`;
    return;
  }
  const { profile, readings } = result.data;
  for (const [name, value] of Object.entries({ ...profile, ...readings })) {
    field(name).value = value === null ? '' : String(value);
  }
  compare();
  message.textContent = 'Opened all eight readings and the setup.';
});

form.querySelector('fieldset')!.disabled = false;
compare();
