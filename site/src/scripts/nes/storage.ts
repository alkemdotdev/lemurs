import './storage.css';

const maxSize = 8 * 1024 * 1024;
const storeName = 'cartridges';
const slot = 'last';

interface SavedRom {
  image: Blob;
  digest: string;
}

export async function sha256(bytes: Uint8Array): Promise<string> {
  const hash = await crypto.subtle.digest('SHA-256', bytes.slice());
  return Array.from(new Uint8Array(hash), b => b.toString(16).padStart(2, '0')).join('');
}

// Wait for the transaction to commit. A successful put can still be rolled
// back, for example if this origin has reached its storage quota.
async function transact<T>(
  mode: IDBTransactionMode,
  operation: (store: IDBObjectStore) => IDBRequest<T>,
): Promise<T> {
  const db = await new Promise<IDBDatabase>((resolve, reject) => {
    const request = indexedDB.open('lemurs-nes', 1);
    request.onupgradeneeded = () => request.result.createObjectStore(storeName);
    request.onerror = () => reject(request.error);
    request.onblocked = () => {
      // An upgrade can finish after we have fallen back to session-only use.
      request.onsuccess = () => request.result.close();
      reject(new Error('Close other debugger tabs and try again.'));
    };
    request.onsuccess = () => resolve(request.result);
  });
  try {
    return await new Promise<T>((resolve, reject) => {
      const tx = db.transaction(storeName, mode);
      const request = operation(tx.objectStore(storeName));
      tx.oncomplete = () => resolve(request.result);
      tx.onabort = () => reject(tx.error);
    });
  } finally {
    db.close();
  }
}

// Distinguish a damaged record (null digest) from an empty slot (undefined).
type SavedSlot = SavedRom | { digest: null } | undefined;

function parseSaved(record: unknown): SavedSlot {
  if (record === undefined) return;
  if (!record || typeof record !== 'object' ||
      !('image' in record) || !(record.image instanceof Blob) ||
      !('digest' in record) || typeof record.digest !== 'string' ||
      !/^[0-9a-f]{64}$/.test(record.digest)) {
    return { digest: null };
  }
  return { image: record.image, digest: record.digest };
}

// Compare the complete digest and delete in one transaction so a concurrent
// replacement cannot slip between the two operations. Return the slot we saw.
async function readSaved(options?: { forgetIfDigest: string | null }): Promise<SavedSlot> {
  let record: SavedSlot;
  await transact(options ? 'readwrite' : 'readonly', store => {
    const read = store.get(slot);
    read.onsuccess = () => {
      record = parseSaved(read.result);
      if (options && record?.digest === options.forgetIfDigest) store.delete(slot);
    };
    return read;
  });
  return record;
}

type Load = (bytes: Uint8Array, title: string, digest?: string) => Promise<void>;

export function mountStorage(root: HTMLElement, load: Load): void {
  root.innerHTML = `
    <fieldset class="nes-picker" aria-label="Local cartridge">
      <input type="file" accept=".nes" hidden />
      <button type="button" data-open>Open ROM</button>
      <label title="Opening a ROM replaces the saved copy when checked.">
        <input type="checkbox" checked /> Remember on this device
      </label>
      <button type="button" data-saved hidden>Open saved</button>
      <button type="button" data-forget hidden>Forget</button>
      <span role="status"></span>
    </fieldset>`;
  const controls = root.querySelector('fieldset')!;
  const file = root.querySelector<HTMLInputElement>('[type=file]')!;
  const remember = root.querySelector<HTMLInputElement>('[type=checkbox]')!;
  const open = root.querySelector<HTMLButtonElement>('[data-open]')!;
  const saved = root.querySelector<HTMLButtonElement>('[data-saved]')!;
  const forget = root.querySelector<HTMLButtonElement>('[data-forget]')!;
  const status = root.querySelector<HTMLElement>('[role=status]')!;

  // Serialize selection, validation and commit. Forget cannot race a pending
  // write, and opening a saved copy never writes it back.
  async function run(action: () => Promise<void>) {
    if (controls.disabled) return;
    controls.disabled = true;
    status.textContent = '';
    try {
      await action();
    } catch (error) {
      status.textContent = error instanceof Error && !(error instanceof DOMException)
        ? error.message : 'Could not open the ROM. Choose the original file again.';
    } finally {
      controls.disabled = false;
    }
  }

  let displayedDigest: string | null | undefined;

  function showSaved(digest?: string | null) {
    displayedDigest = digest;
    saved.hidden = !digest;
    saved.title = digest ? 'SHA-256 ' + digest : '';
    forget.hidden = digest === undefined;
    saved.textContent = digest ? 'Open saved · ' + digest.slice(0, 8) : 'Open saved';
    if (digest === null) {
      status.textContent = 'Choose the original ROM again or forget the damaged copy.';
    }
  }

  function matchesDisplay(record: SavedSlot) {
    const digest = record?.digest;
    if (digest === displayedDigest) return true;
    showSaved(digest);
    if (digest === undefined) status.textContent = 'No saved ROM. Choose the original file again.';
    else if (digest) status.textContent = 'The saved ROM changed. Check the new digest and try again.';
    return false;
  }

  async function openRom(image: Blob, expected?: string) {
    if (image.size > maxSize) throw new Error('Choose a ROM of 8 MiB or less.');
    const bytes = new Uint8Array(await image.arrayBuffer());
    if (bytes.length < 16 || bytes[0] !== 0x4e || bytes[1] !== 0x45 ||
        bytes[2] !== 0x53 || bytes[3] !== 0x1a) {
      throw new Error('Choose an iNES or NES 2.0 file with a complete header.');
    }
    const digest = await sha256(bytes).catch(() => undefined);
    if (expected && !digest) throw new Error('Use HTTPS or localhost to verify the saved ROM.');
    if (expected && expected !== digest) {
      throw new Error('The saved SHA-256 does not match. Choose the original ROM again or forget this copy.');
    }

    // Snapshot the bytes before the emulator can transfer them to its worker.
    // Keep file names and modification times out of browser storage.
    const copy = !expected && remember.checked && digest ? new Blob([bytes]) : undefined;
    await load(bytes, expected ? 'Saved ROM' : 'Local ROM', digest);
    if (expected) return;
    if (!copy) {
      status.textContent = remember.checked
        ? 'Opened once. Use HTTPS or localhost to verify and save the ROM.'
        : 'Opened once. This ROM was not saved.';
      return;
    }
    try {
      await transact('readwrite', store => store.put({ image: copy, digest }, slot));
      showSaved(digest);
    } catch {
      status.textContent = 'ROM opened. The browser could not save this copy.';
    }
  }

  open.onclick = () => file.click();
  file.onchange = () => {
    const chosen = file.files?.[0];
    file.value = '';
    if (chosen) void run(() => openRom(chosen));
  };
  saved.onclick = () => run(async () => {
    const record = await readSaved();
    if (!matchesDisplay(record) || !record?.digest) return;
    await openRom(record.image, record.digest);
  });
  forget.onclick = () => run(async () => {
    try {
      if (displayedDigest === undefined) return;
      const record = await readSaved({ forgetIfDigest: displayedDigest });
      if (!matchesDisplay(record)) return;
      remember.checked = false;
      showSaved();
      status.textContent = 'Saved copy removed. The current session stays open.';
    } catch {
      status.textContent = 'Could not remove the saved ROM. Try again or clear site data.';
    }
  });

  void run(async () => {
    try {
      const record = await readSaved();
      showSaved(record?.digest);
    } catch {
      remember.checked = false;
      remember.disabled = true;
      status.textContent = 'Could not read browser storage. You can still open a local ROM.';
    }
  });
}
