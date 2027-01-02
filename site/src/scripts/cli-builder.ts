// All selectable IDs come from the validated registry. No local path enters the page.
type Choice = { id: string; title: string };
type Game = Choice & {
  reference?: string;
  categories: (Choice & { needs: string[] })[];
  engines: (Choice & { compare: boolean; offers: string[] })[];
};

function setChoices(select: HTMLSelectElement, values: Choice[], preferred?: string, fallback?: string) {
  select.replaceChildren(...values.map(v => new Option(v.title, v.id)));
  if (preferred && values.some(v => v.id === preferred)) select.value = preferred;
  else if (fallback && values.some(v => v.id === fallback)) select.value = fallback;
  select.closest('label')!.hidden = !values.length;
}

// Keep hyphenated flags together without changing the copied bytes.
function renderCommand(code: HTMLElement, args: string[]) {
  code.replaceChildren();
  for (const token of args) {
    const span = document.createElement('span');
    span.textContent = token;
    if (code.childNodes.length) code.append(' ');
    code.append(span);
  }
}

export function mountCommandBuilder(panel: HTMLElement) {
  const games = JSON.parse(panel.dataset.games!) as Game[];
  const mode = panel.dataset.mode!;
  const game = panel.querySelector<HTMLSelectElement>('[data-game]')!;
  const runner = panel.querySelector<HTMLSelectElement>('[data-runner]')!;
  const category = panel.querySelector<HTMLSelectElement>('[data-category]');
  const engine = panel.querySelector<HTMLSelectElement>('[data-engine]');
  const compare = panel.querySelector<HTMLInputElement>('[data-compare]');
  const headless = panel.querySelector<HTMLInputElement>('[data-headless]');
  const initial = game.value;

  function update(request?: URLSearchParams) {
    const selected = games.find(g => g.id === game.value)!;
    const args = [runner.value + 'lemurs', mode, selected.id];
    let note = 'Run the model’s cases from the repository root. No game image is needed.';
    if (engine && compare && headless) {
      args.push('--rom', '"$ROM"', mode === 'grade' ? '--input' : '--movie', '"$MOVIE"');
      if (category) {
        setChoices(category, selected.categories, request?.get('category') ?? category.value);
        args.push('--category', category.value);
      }
      const needs = selected.categories.find(c => c.id === category?.value)?.needs ?? [];
      const engines = selected.engines.filter(e => needs.every(o => e.offers.includes(o)));
      setChoices(engine, engines, request?.get('engine') ?? engine.value, selected.reference);
      const chosen = engines.find(e => e.id === engine.value);
      if (chosen) args.push('--engine', chosen.id);
      const canCompare = !!chosen?.compare && !!selected.reference;
      compare.closest('label')!.hidden = !canCompare;
      panel.querySelector('[data-reference]')!.textContent = selected.reference === 'lemurs-nes-lean' ? 'Lean' : 'the reference';
      headless.closest('label')!.hidden = !chosen;
      if (!canCompare) compare.checked = false;
      if (!chosen) headless.checked = false;
      if (compare.checked) args.push('--compare-with', selected.reference!);
      if (headless.checked) args.push('--headless');
      note = 'Set ROM and MOVIE to your local cartridge and recording paths.';
    } else if (selected.id === 'toy/dash') {
      note = 'Expect “toy/dash: 2 cases passed”.';
    }
    renderCommand(panel.querySelector('code')!, args);
    panel.querySelector('[data-notice]')!.textContent = note;
  }

  function restore(params: URLSearchParams) {
    game.value = games.find(g => g.id === params.get('game'))?.id ?? initial;
    runner.value = params.has('installed') ? '' : 'cargo ';
    if (engine) engine.selectedIndex = -1;
    if (category) category.selectedIndex = -1;
    if (compare) compare.checked = params.has('compare');
    if (headless) headless.checked = params.has('headless');
    update(params);
  }

  panel.addEventListener('change', () => {
    update();
    const url = new URL(location.href);
    const state = new URLSearchParams({game:game.value});
    if (!runner.value) state.set('installed', '1');
    if (category) state.set('category', category.value);
    if (engine?.value) state.set('engine', engine.value);
    if (compare?.checked) state.set('compare', '1');
    if (headless?.checked) state.set('headless', '1');
    url.search = state.toString();
    history.replaceState(null, '', url);
  });
  panel.querySelector('[data-reset]')!.addEventListener('click', () => {
    restore(new URLSearchParams());
    history.replaceState(null, '', location.pathname);
  });
  restore(new URL(location.href).searchParams);
  panel.hidden = false;
}
