import { boot } from '../../lib/nes/engine';
import type { Command, Reply } from './protocol';
import { Timeline } from './timeline';

let timeline: Timeline | undefined;
let generation = 0;
let ready: Promise<void> | undefined;
let published = 0;
let id: number | undefined;
let timer: ReturnType<typeof setTimeout> | undefined;
let target: number | undefined;
let period = 0;
let due = 0;
let pc = -1, ram = -1;
let reason: string | undefined;

function pause() {
  clearTimeout(timer);
  period = 0;
  target = undefined;
}

function fail(error: unknown) {
  pause();
  const message = error instanceof Error ? error.message : String(error);
  postMessage({ type: 'error', id, message } satisfies Reply);
}

function publish(state: Timeline) {
  const reply: Reply = {
    type: 'snapshot', id, running: period > 0, seeking: target !== undefined,
    reason, ...state.snapshot(),
  };
  published = performance.now();
  postMessage(reply, { transfer: [reply.screen.buffer, reply.ram.buffer] });
}

// A long seek must yield to pause, a newer seek or a new image. Publish one
// coherent state per display update instead of queueing full screens per frame.
function schedule() {
  const next = Math.max(due, published + 1000 / 60);
  timer = setTimeout(tick, Math.max(0, Math.ceil(next - performance.now())));
}

function tick() {
  try {
    const state = timeline;
    if (!state || (!period && target === undefined)) return;
    const now = performance.now();
    const deadline = now + 12;
    if (target !== undefined) {
      const end = Math.min(target, state.frame + 24);
      while (state.frame < end && performance.now() < deadline) state.advance('seek');
      if (state.frame === target) target = undefined;
      else {
        timer = setTimeout(tick, 0);
        if (now - published < 100) return;
      }
    } else {
      // Bound catch-up after a suspended tab. The playback clock is a viewing
      // rate. CPU cycles and frame positions always come from the emulator.
      due = Math.max(due, now - 50);
      while (due <= now && performance.now() < deadline) {
        reason = state.advance('frame', pc, ram);
        if (reason) {
          pause();
          break;
        }
        due += period;
      }
    }
    publish(state);
    if (period) schedule();
  } catch (error) {
    fail(error);
  }
}

function breakpoint(addresses: number[], max: number) {
  if (!addresses.length) return -1;
  const [value] = addresses;
  if (addresses.length !== 1 || !Number.isInteger(value) || value < 0 || value > max) {
    throw new Error(`Choose one address from 0 to ${max}.`);
  }
  return value;
}

async function handle(command: Command) {
  id = command.id;
  if (command.type === 'load') {
    pause();
    const current = ++generation;
    timeline?.free();
    timeline = undefined;
    reason = undefined;
    pc = ram = -1;
    try {
      await (ready ??= boot());
    } catch (error) {
      if (current !== generation) return;
      ready = undefined;
      throw error;
    }
    if (current !== generation) return;
    id = command.id;
    timeline = new Timeline(command.bytes, command.pads, command.pads2);
    publish(timeline);
    return;
  }
  const state = timeline;
  if (!state) throw new Error('Load a cartridge first.');
  switch (command.type) {
    case 'pad':
      state.setPad(command.mask, command.mask2 ?? 0);
      break;
    case 'breakpoints': {
      const address = breakpoint(command.pc, 0xffff);
      ram = breakpoint(command.ram, 0x7ff);
      pc = address;
      break;
    }
    case 'reset':
      pause();
      reason = undefined;
      state.reset();
      break;
    case 'pause':
      pause();
      break;
    case 'instruction':
    case 'frame':
      pause();
      reason = state.advance(command.type, pc, ram);
      break;
    case 'seek':
      pause();
      reason = undefined;
      state.startSeek(command.frame);
      if (state.frame !== command.frame) {
        target = command.frame;
        timer = setTimeout(tick, 0);
      }
      break;
    case 'play':
      if (!Number.isFinite(command.speed) || command.speed < 0.125 || command.speed > 2) {
        throw new Error('Choose a playback speed from 0.125× to 2×.');
      }
      pause();
      reason = undefined;
      period = 1000 / (60 * command.speed);
      due = performance.now() + period;
      schedule();
      break;
  }
  publish(state);
}

self.onmessage = ({ data }: MessageEvent<Command>) => {
  handle(data).catch(fail);
};
