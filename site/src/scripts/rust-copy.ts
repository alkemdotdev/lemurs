export function enableRustCopy(button: HTMLButtonElement, value: () => string) {
  if (!navigator.clipboard) return;
  const label = button.textContent;
  let timer: number;
  button.hidden = false;
  button.addEventListener('click', async () => {
    try {
      await navigator.clipboard.writeText(value());
      button.textContent = 'Copied';
    } catch {
      button.textContent = 'Copy blocked';
    }
    clearTimeout(timer);
    timer = window.setTimeout(() => button.textContent = label, 1800);
  });
}
