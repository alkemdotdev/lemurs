import {fmt, recording, type Recording} from './movie';

type Scene = {
  initial: number;
  alt: string;
  cues: [frame: number, label: string, note: string][];
};

// Absolute controller rows on the 3:29.372 clock. The last cue marks
// the next load, or the rescue card on floor 5.
const floors: Scene[] = [
  {
    initial: 1999,
    alt: 'Thomas recoils at the left edge of floor 1 as a knife hits him.',
    cues: [
      [487, 'Start', 'READY disappears. Hold Left on the next frame.'],
      [541, 'Grab', 'Thomas loses 1 HP. The grip releases two frames later.'],
      [1741, 'First kick', 'The staff fighter drops from 48 HP to 23 HP.'],
      [1769, 'Knockout', 'The second kick beats the staff fighter. Watch for the 2,000 points.'],
      [1905, 'Wait', 'Release Left for 27 frames to let the knife thrower catch up.'],
      [1978, 'Jump', 'Hold Up + Left for 2 frames. Thomas has 1 HP left.'],
      [1996, 'Knife hits', 'The stairs take control before the high knife hits. Thomas keeps all three lives.'],
      [1999, 'Recoil', 'The knife knocks Thomas back. He starts the climb 19 px higher than on foot.'],
      [2874, 'Floor 2', 'The floor 2 load comes 88 frames before the published TAS.'],
    ],
  },
  {
    initial: 4277,
    alt: 'Thomas kicks the boomerang thrower on floor 2.',
    cues: [
      [3033, 'Start', 'READY clears. Move right toward the boomerang thrower.'],
      [3593, 'Second hit', 'Two hits cost 18 HP each. Thomas has 12 HP left.'],
      [4216, 'Turn left', 'Hold Up + Left. Thomas faces his pursuers while moving right.'],
      [4247, 'Zero HP', 'The low boomerang takes the last 12 HP. Thomas can still fight at zero.'],
      [4274, 'First kick', 'The kick connects at a gap of 23 px, its maximum reach.'],
      [4277, 'Recovery', 'The thrower has recovered 1 HP. Thomas needs to land one more kick.'],
      [4298, 'Knockout', 'The second kick deals 25 damage against 24 HP.'],
      [4470, 'Stairs', 'Thomas tries to step beyond x = 1,712 px. The stairs take control.'],
      [5887, 'Floor 3', 'Floor 3 loads after the bonus and the intermission.'],
    ],
  },
  {
    initial: 7325,
    alt: 'Thomas lands the finishing kick against the Giant on floor 3.',
    cues: [
      [6046, 'Start', 'Head left toward the Giant. A knife thrower follows Thomas.'],
      [7271, 'First kick', 'Thomas takes 25 HP from the Giant. The Giant heals 1 HP on the next frame.'],
      [7304, 'First throw', 'The thrower releases the first knife. Thomas has 21 HP.'],
      [7325, 'Giant falls', 'The finishing kick landed on frame 7,323. Keep moving left.'],
      [7352, 'First hit', 'The first knife takes 12 HP. Thomas keeps 9 HP.'],
      [7493, 'Turn right', 'Hold Up + Right for 2 frames. Thomas faces right while moving left.'],
      [7511, 'Miss', 'The knife misses because Thomas faces right. Facing left makes it hit here.'],
      [7515, 'Stairs', 'The knife hits after the stairs take control. Thomas lands at x = 76 px.'],
      [8389, 'Floor 4', 'Floor 3 took 99 fewer frames than in the published TAS.'],
    ],
  },
  {
    initial: 9835,
    alt: 'Thomas crouches as the Wizard falls back and a fireball approaches from behind.',
    cues: [
      [8548, 'Start', 'Head right. Thomas needs four low punches to beat the Wizard.'],
      [9784, 'Crouch', 'Tap Down + A now and again on frame 9,786.'],
      [9789, 'Punch 1', 'The first low punch leaves the Wizard with 35 HP. He recovers 1 HP.'],
      [9803, 'Tap A', 'Thomas is still crouching. Tap A to land the second punch on frame 9,805.'],
      [9814, 'Jump', 'Tap Up. A fireball interrupts the jump two frames later. Thomas keeps 19 HP.'],
      [9823, 'Punch 3', 'The third low punch leaves the Wizard with 10 HP.'],
      [9833, 'Punch 4', 'The fourth punch finishes the fight 44 frames after the first hit.'],
      [9835, 'Knockout', 'The second fireball leaves Thomas with 1 HP. Keep holding Right.'],
      [11446, 'Floor 5', 'Floor 5 loads. The final fight starts after READY clears.'],
    ],
  },
  {
    initial: 12908,
    alt: 'Thomas kicks Mr. X at the end of the last fight.',
    cues: [
      [11605, 'Start', 'Head left toward Mr. X. The clock keeps running after he falls.'],
      [12749, 'Wait', 'Release Left for one frame. Taking the extra step makes Mr. X duck.'],
      [12852, 'First kick', 'The first jump kick leaves Mr. X with 23 HP. He recovers 1 HP.'],
      [12868, 'Low kick', 'Hold Down + B for 3 frames. Mr. X jumps and hits Thomas on frame 12,877.'],
      [12906, 'Knockout', 'The second jump kick takes the last 24 HP from Mr. X.'],
      [12908, 'Mr. X falls', 'Keep moving left. Thomas still has to reach the stairs.'],
      [13068, 'Stairs', 'The game takes control. Two more pictures count toward the finish.'],
      [13070, 'Finish', 'The enemies disappear. The timer stops at 3:29.372.'],
      [13810, 'Rescue', 'Sylvia’s message confirms the first clear. The clock stays stopped.'],
    ],
  },
];

export function scene(name: Recording, floor?: number) {
  const movie = recording(name);
  const alt = 'Thomas is in the air beside the stairs as the last knife reaches him on floor 3.';
  if (floor === undefined) return {...movie, first: 1, alt};
  const part = floors[floor - 1];
  if (name !== 'reverse' || !part || part.cues.length !== 9 ||
      !part.cues.some(([row]) => row === part.initial) ||
      part.cues.some(([row], i) => row < 1 || row > movie.last || (i && row <= part.cues[i - 1][0]))) {
    throw new Error('Invalid Kung Fu scene for '+name+' floor '+floor);
  }
  return {
    first: part.cues[0][0], last: part.cues.at(-1)![0],
    initial: part.initial, alt: part.alt,
    stops: part.cues.map(([row, label]) => [row, label] as const),
    caption: (frame:number) => {
      if (floor===1 && frame>=488 && frame<=496) {
        // The first held direction takes effect on row 489. These eight
        // uninterrupted walk updates were checked against the full replay.
        const steps=frame-488, subpixels=64+32*steps;
        const x=1663-steps-Math.floor(subpixels/256);
        const action=steps===0?'Left is held.':subpixels===256?'Carry! A 2 px step.':'A 1 px step.';
        return action+' Thomas is at x = '+fmt(x)+' px with '+(subpixels%256)+'/256 px saved.';
      }
      return part.cues.findLast(([row]) => row <= frame)![2];
    },
    time: movie.time, finish: movie.finish,
  };
}
