// One-based movie rows, including lag. The two input streams for a floor
// share a clock. The second comparison isolates the gain on floor 1.
export const races = {
  third: {
    first: 7432, last: 8465, clip: 'jump', selected: 7551,
    heading: 'A knife hits Thomas as he starts the stairs on floor 3',
    original: { entry: 7529, rise: 7709, bonus: 7925, load: 8444, time: '3:30.287' },
    jump: { wait: 7454, resume: 7476, up: 7533, entry: 7551, rise: 7730, bonus: 7898, load: 8422, time: '3:29.921' },
    stops: [
      [7454,'Wait','The two attempts split. In the jump run, let go of Left for 22 frames.'],
      [7529,'First entry','Thomas reaches the stairs on the ground. In the jump run he still has 24 px to go.'],
      [7533,'Jump','Hold Up and Left for 2 frames. The high knife is coming from the right.'],
      [7551,'Knife hits','The stairs take control before the knife lands. Thomas still has 3 lives. Step forward 4 frames to see him reel back.'],
      [7631,'Hall scrolls','The normal scroll has finished. In the jump run, the stairs are still sliding to the right.'],
      [7730,'First rise','Thomas rises for the first time in the jump run. He started high enough to skip two rises.'],
      [7898,'Bonus','The jump run reaches the bonus 27 frames sooner. Thomas has already left the top of the stairs.'],
      [8422,'Floor 4','The jump run loads floor 4. Both screens can still be dark during the transition.'],
    ],
  },
  first: {
    first: 1884, last: 2907, clip: 'first', selected: 1996,
    heading: 'The same jump saves 11 more frames on floor 1',
    original: { entry: 1969, rise: 2150, bonus: 2366, load: 2885, time: '3:29.921' },
    jump: { wait: 1905, resume: 1932, up: 1978, entry: 1996, rise: 2182, bonus: 2350, load: 2874, time: '3:29.738' },
    stops: [
      [1905,'Wait','After the staff fight, release Left for 27 frames.'],
      [1969,'First entry','The run without a jump on floor 1 reaches the stairs first.'],
      [1978,'Jump','Hold Left and Up for 2 frames. Watch the knife behind Thomas.'],
      [1996,'Knife hits','The knife strikes after Thomas starts climbing. His health changes but he keeps all 3 lives.'],
      [2072,'Hall scrolls','The first scroll has finished in the earlier run. The jump run still has 105 updates left.'],
      [2182,'First rise','The jump run starts rising 32 frames later, from 19 px higher up.'],
      [2350,'Bonus','The jump run reaches the bonus 16 frames earlier after climbing seven times.'],
      [2874,'Floor 2','Floor 2 loads 11 frames earlier in the jump run. The display is still changing.'],
    ],
  },
} as const;

export type Race = keyof typeof races;
export type Lane = 'original' | 'jump';
export function pad(floor: Race, lane: Lane, row: number) {
  const race = races[floor];
  const jump = race.jump;
  if (row > race[lane].entry) return 0;
  if (lane === 'original') return 64;
  if (row >= jump.wait && row < jump.resume) return 0;
  return row === jump.up || row === jump.up + 1 ? 80 : 64;
}
export const count = (n: number) => n.toLocaleString('en-US');
export const held = (value: number) => value === 80 ? 'Left + Up' : value === 64 ? 'Left' : '';
export function phase(floor: Race, lane: Lane, row: number): string {
  const event = races[floor][lane];
  if (row >= event.load) return floor === 'third' ? 'Floor 4 loaded' : 'Floor 2 loaded';
  if (row >= event.bonus) return 'Bonus';
  if (row >= event.rise) {
    const total = lane === 'original' ? 9 : 7;
    return 'Rise ' + (1 + Math.floor((row - event.rise) / 24)) + ' of ' + total;
  }
  if (row >= event.entry) return row === event.entry && lane === 'jump' ? 'Stairs + hit' : 'On the stairs';
  if (lane === 'jump' && row >= races[floor].jump.up) return 'Airborne';
  return pad(floor,lane,row) === 0 ? 'Waiting' : 'Approaching';
}
