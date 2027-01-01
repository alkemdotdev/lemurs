import { chapters, ending } from './chapters.ts';
import { sheets } from './experiments.ts';
import { proof } from './checks.ts';
import type { Chapter } from './chapters.ts';

const n = (v: number) => v.toLocaleString('en-US');
const icon = (path: string) =>
  `<svg aria-hidden="true" viewBox="0 0 24 24" width="19" height="19"><path d="${path}" fill="currentColor"/></svg>`;
const pad = `<svg class="pad" aria-hidden="true" viewBox="0 0 176 64">
  <rect x="1" y="1" width="174" height="62" rx="6" fill="none" stroke="currentColor" stroke-width="2"/>
  <g fill="none" stroke="currentColor" stroke-width="1.3">
    <path data-mask="16" d="M23 10h13v15H23z"/><path data-mask="32" d="M23 39h13v15H23z"/>
    <path data-mask="64" d="M8 26h14v12H8z"/><path data-mask="128" d="M37 26h14v12H37z"/>
    <rect data-mask="4" x="59" y="33" width="17" height="6" rx="3"/>
    <rect data-mask="8" x="84" y="33" width="17" height="6" rx="3"/>
    <circle data-mask="2" cx="123" cy="34" r="10"/><circle data-mask="1" cx="152" cy="34" r="10"/>
  </g>
  <g fill="currentColor" font-size="8" text-anchor="middle">
    <text x="67" y="27">Select</text><text x="92" y="27">Start</text>
    <text x="123" y="55" font-size="10">B</text><text x="152" y="55" font-size="10">A</text>
  </g>
</svg>`;

function display(which: string) {
  return `<div class="screen" data-side="${which}">
    <div class="ribbon"><span></span><output class="status"></output></div>
    <div class="tube"><canvas width="256" height="240" aria-label="${which === 'left' ? 'Skim' : 'Changed input'} gameplay"></canvas></div>
    <div class="readings">${pad}
      <div><span>Controller</span><b class="held"></b></div>
      <div><span>Thomas</span><b class="thomas"></b></div>
      <div><span>Boss</span><b class="boss"></b></div>
      <div class="world"><span>Thomas’s X</span><b class="x"></b></div>
    </div>
  </div>`;
}

const seek = (scene: string, frame: number, label: string) =>
  `<button type="button" data-scene="${scene}" data-frame="${frame}">${label}</button>`;

function stills(id: string, shots: Chapter['stills']) {
  return `<div class="plates">${shots
    .map(
      ([row, title, copy]) => `<figure>
    <button type="button" class="shot" data-scene="${id}" data-frame="${row}" aria-label="View frame ${n(row)}">
      <canvas width="256" height="240" data-still="${row}"></canvas>
    </button>
    <figcaption><span>Frame ${n(row)}</span><strong>${title}</strong>${copy}</figcaption>
  </figure>`,
    )
    .join('')}</div>`;
}
function panel(c: Chapter, i: number) {
  return `<section id="floor-${i + 1}" class="chapter">
    <div class="kicker">Floor ${i + 1} · ${c.name}</div>
    <h2>${c.title}</h2>
    <p class="standfirst">${c.lead}</p>
    ${stills(c.scene, c.stills)}
    <div class="explain"><div><h3>Buttons to press</h3>
      <ol>${c.inputs.map((t) => `<li>${t}</li>`).join('')}</ol></div>
      <div><h3>${c.consequence}</h3><p>${c.outcome}</p>
      <div class="links">${seek(c.scene, c.cue, 'Go to the edit')}${seek(c.scene, c.loss, 'See the lost life')}</div></div></div>
  </section>`;
}

export const summary =
  'Release B on frame 12,959 of this tool-assisted run and Thomas misses Mr. X and loses a life.';

export const layout = `<div id="kung-film">
  <script id="film-config" type="application/json">${JSON.stringify({ chapters, sheets, proof })}</script>
  <div class="load" id="film-load">
    <p>The five fights below show which buttons to press. The replay player needs a private <a href="https://github.com/alkemdotdev/lemurs/blob/main/Lemurs/NES/Games/KungFu/film/README.md">frame file</a>. The pictures stay in this tab.</p>
    <label>Open frames.json <input type="file" accept=".json,application/json"/></label>
  </div>
  <p id="film-error" role="alert" hidden></p>
  <section class="stage" id="watch" hidden aria-label="Kung Fu replay">
    <div class="film-nav" aria-label="Choose an exchange">
      ${chapters.map((c, i) => `<button data-scene="${c.scene}" type="button"><span>${i + 1}</span> ${c.name}</button>`).join('')}
      ${seek('full', 13125, 'Finish')}
      ${seek('full', 1, 'Full run')}
    </div>
    <div class="screens">${display('left')}${display('right')}</div>
    <div class="transport">
      <div class="time"><span class="position"></span><span class="pace"></span></div>
      <input class="scrub" type="range" aria-label="Movie frame" step="1"/>
      <div class="actions">
        <button type="button" data-act="exchange">Replay the move</button>
        <button type="button" class="play" data-act="play">${icon('M5 3v18l16-9z')}<span>Play</span></button>
        <button type="button" data-act="restart" aria-label="Replay from the start of this clip" title="Replay this clip">${icon('M12 5a8 8 0 1 1-7.8 10h3.2a5 5 0 1 0 4.6-7v4L4 6l8-6z')}</button>
        <button type="button" data-act="prev" aria-label="Previous frame" title="Previous frame (left arrow)">${icon('M4 4h3v16H4zM20 4v16L8 12z')}</button>
        <button type="button" data-act="next" aria-label="Next frame" title="Next frame (right arrow)">${icon('M17 4h3v16h-3zM4 4v16l12-8z')}</button>
        <select aria-label="Playback speed">${[0.125, 0.25, 0.5, 1, 2].map((s) => `<option value="${s}" ${s === 0.5 ? 'selected' : ''}>${s}×</option>`).join('')}</select>
        <button type="button" data-act="zoom" aria-pressed="false">Close-up</button>
        <button type="button" data-act="still">Save Skim frame</button>
        <button type="button" data-act="run">Watch from READY</button>
      </div>
    </div>
    <div class="live-copy">
      <h2 id="scene-name"></h2>
      <p id="scene-info"></p>
      <div class="links" id="bookmarks"></div>
    </div>
    <p class="legend">One frame at a time with ← and →. Space plays or pauses. The controller shows the input for this picture. Health comes from memory and can change before the bars do.</p>
  </section>
  <div class="report">
    <div class="contents"><strong>Breakdowns</strong>${chapters.map((c, i) => `<a href="#floor-${i + 1}">${i + 1}. ${c.name}</a>`).join('')}<a href="#timing">Finish</a></div>
    ${chapters.map(panel).join('')}
    <section class="chapter" id="timing">
      <div class="kicker">Floor 5 · The clock</div>
      <h2>The timer stops 164 frames after Mr. X falls</h2>
      <p class="standfirst">The last kick lands on frame 12,961. Keep holding Left, tap Up on frame 13,090 and let go. The jump carries Thomas to the far wall.</p>
      ${stills('full', ending)}
      <div class="explain">
        <div><h3>Stop when the last enemies disappear</h3>
        <p>Start when you gain control as the music begins. Stop at the far-left exit when the game takes over. We use the first picture without READY and the first picture without the remaining enemies at the stairs. Skim takes 12,638 frames on that clock.</p>
        <div class="links">${seek('full', 486, 'Before READY clears')}${seek('full', 13123, 'Stair entry')}${seek('full', 13865, 'Rescue')}</div></div>
        <div><h3>The game changes modes before the screen updates</h3>
        <p>Play mode begins on frame 486. The game takes control on frame 13,123. Those changes are 12,637 frames apart. The video start follows by 1 frame and the video stop follows by 2. The first rescue message stays on screen for at least 41 frames.</p></div>
      </div>
    </section>
    <details class="sources"><summary>Recording, timing and credit</summary>
      <p>Skim is a tool-assisted Lemurs run based on eien86 and Phil’s <a href="https://tasvideos.org/6908M">6908M</a>. The <a href="https://www.speedrun.com/api/v1/categories/5dw54ndg">Game A board</a> excludes movies. Our visible cues approximate the human timing rule.</p>
      <p>NTSC USA · 1 player · Game A · 3,579,546/59,561 frames per second. Frame 1 means the first completed movie row after two neutral Lemurs startup pictures. Both ports stay idle after row 13,091. We kept 14,256 frames including the ending. Each comparison starts from power-on. Only the listed buttons change.</p>
      <p>Images use the Lemurs batched NES renderer and TetaNES 1.0.0 Pixellate palette. Each native frame is 256 px × 240 px. Close-ups use a 128 px × 96 px crop from y = 100 px. The horizontal origin appears beside the frame number. The film is silent. The original recording, controller streams and pictures stay private.</p>
    </details>
  </div>
</div>`;
