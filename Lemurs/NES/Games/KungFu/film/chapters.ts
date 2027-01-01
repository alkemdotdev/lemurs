import type { trials } from './experiments.ts';

export interface Chapter {
  name: string;
  title: string;
  scene: Exclude<keyof typeof trials, 'skim' | 'early'>;
  comparison: string;
  consequence: string;
  cue: number;
  poster: number;
  focus: number;
  lead: string;
  inputs: string[];
  stills: [number, string, string][];
  outcome: string;
  loss: number;
}

// The cue is the edited row. The poster shows a later, visible consequence.
// The focus rectangle is 128 × 96 native pixels, starting at y = 100 px.
export const chapters: Chapter[] = [
  {
    name: 'Staff',
    consequence: 'Holding Left lets the thrower block Thomas',
    scene: 'turn',
    title: 'Turn right for 2 frames to pass the knife thrower',
    comparison: 'Keep holding Left',
    cue: 1799,
    poster: 1990,
    focus: 0,
    lead: 'The staff fighter is already down. Watch the knife coming from the left. Thomas takes the hit with 13 health points and lands with 1. The thrower himself is still in the way.',
    inputs: [
      'Hold Left + B on frames 1,767 through 1,769 to finish the staff fight.',
      'Hold Left from the knife hit on frame 1,783 through frame 1,798. Turn Right for frames 1,799 and 1,800.',
      'Hold Left again from frame 1,801. Release after the stair sequence begins on frame 1,969.',
    ],
    stills: [
      [
        1771,
        'The staff fighter falls as the knife approaches',
        'Look left of the falling boss. The blade is moving toward Thomas.',
      ],
      [
        1784,
        'The knife leaves Thomas with 1 health point',
        'The knife has taken 12 health points. The thrower stays on the left.',
      ],
      [
        1968,
        'Thomas has 9 px of room',
        'Thomas is at x = 81 px. The thrower is at x = 72 px. That 9 px gap allows one more update.',
      ],
    ],
    outcome:
      'Keep Left held on both turn frames and Thomas gets to x = 80 px first, on frame 1,963. The 8 px gap blocks his next step. With the turn, Thomas reaches the same position by trying to move 2 px in one update. That attempt starts the stairs. Watch the other enemies disappear after the turn. Without it, the group closes in.',
    loss: 2202,
  },
  {
    name: 'Boomerang',
    consequence: 'Skipping the first kick costs a life',
    scene: 'boomerang',
    title: 'Thomas beats the boomerang thrower with 0 health',
    comparison: 'Omit B on frame 4,278',
    cue: 4278,
    poster: 4312,
    focus: 69,
    lead: 'The first two boomerang hits leave Thomas with 12 health points. A low throw takes all 12 on frame 4,258. Watch the red strip above him. It still shows one pixel, and he is still in play.',
    inputs: [
      'Hold Up on frames 4,268 through 4,272. Hold Right for the next 5 frames.',
      'Add B for frame 4,278 only. Keep Right held through frame 4,292. Release the pad for 5 frames.',
      'Jump with Up + Right on frames 4,298 through 4,301. Keep Right held and add B on frames 4,309 and 4,310.',
    ],
    stills: [
      [
        4258,
        'The third boomerang hit leaves Thomas at 0 health',
        'The low boomerang takes the last 12 points. The red bar shrinks to 1 pixel on frame 4,261.',
      ],
      [
        4289,
        'The first kick takes 25 health points',
        'The star marks the hit. Without the B press on frame 4,278, the boss still has all 48 health points.',
      ],
      [
        4312,
        'The second kick defeats the boss',
        'The 3,000-point award appears. Thomas reaches the stairs on frame 4,481 with all three lives.',
      ],
    ],
    outcome:
      'Thomas spends 224 consecutive frames at 0 health, counting the hit and the stair entry. Removing B from just the first kick leaves him in the fight. He loses a life on frame 5,298. The successful route also has less health to count during the bonus.',
    loss: 5298,
  },
  {
    name: 'Giant',
    consequence: 'Without the kick, the Giant keeps 24 health points',
    scene: 'giant',
    title: 'Kick the Giant before the knife hits',
    comparison: 'Omit B on frame 7,340',
    cue: 7340,
    poster: 7343,
    focus: 65,
    lead: 'Thomas has 46 health points before the Giant hits him twice. The first hit takes 21 points and the second takes 12. That leaves 13. A knife is approaching from behind.',
    inputs: [
      'On frame 7,320, tap Right for 1 frame. Alternate Left for 1 frame with Right for 2 frames twice, then hold Left for 2 frames.',
      'Tap Up + Left on frame 7,329. Keep Left held for 10 more frames.',
      'Press Left + B on frame 7,340, then release B and keep moving left.',
    ],
    stills: [
      [
        7315,
        'The Giant leaves Thomas with 13 health points',
        'The Giant took 21 health points on frame 7,309. This hit takes 12 more.',
      ],
      [
        7343,
        'A knife approaches from the right',
        'The 3,000-point award appears over the Giant. A knife from the right is about to catch up.',
      ],
      [
        7360,
        'The knife takes 12 health points',
        'The blade hits on frame 7,356. Four frames later the screen shows a single red pixel and Thomas can move left again.',
      ],
    ],
    outcome:
      'Remove the kick for that one frame and the Giant keeps 24 health points. Thomas falls to 1 health point on frame 7,350 and takes a lethal hit 3 frames later. With the kick, Thomas leaves with 1 health point, reaches the stairs on frame 7,529 and loads floor 4 on frame 8,444.',
    loss: 7563,
  },
  {
    name: 'Wizard',
    consequence: 'The early punch leaves the Wizard out of reach',
    scene: 'wizard',
    title: 'Punch 1 frame earlier and the Wizard vanishes',
    comparison: 'Punch on frame 9,857',
    cue: 9858,
    poster: 9871,
    focus: 67,
    lead: 'Look at the space just to the right of Thomas. Moving one punch earlier turns the Wizard into a column of smoke. The punch lands sooner, but the next two attacks miss.',
    inputs: [
      'Release Right on frame 9,838. Tap Down + A on frames 9,839 and 9,841. The first hit registers on frame 9,844.',
      'Tap A on frame 9,858. Tap Up on frame 9,869, Down + A on frame 9,871 and Down on frame 9,873.',
      'Tap Down + A on frames 9,875 and 9,887. Leave the pad neutral between taps. Hold Right from frame 9,889.',
    ],
    stills: [
      [
        9860,
        'The second punch lands 16 frames after the first',
        'Press A on frame 9,857 and the hit lands on frame 9,858. The gap shrinks to 14 frames.',
      ],
      [
        9871,
        'The early punch triggers the Wizard’s counter',
        'On the left the Wizard is still in reach. On the right only smoke remains.',
      ],
      [
        9893,
        'Thomas takes a hit after the Wizard falls',
        'Thomas lands the fourth hit on frame 9,888. A hit on Thomas 1 frame later leaves 1 health point. The 5,000-point award is visible.',
      ],
    ],
    outcome:
      'Six presses of A produce four hits. They register on frames 9,844, 9,860, 9,878 and 9,888. The gaps are 16, 18 and 10 frames. The last punch ends the fight before the Wizard can counter again. In the early version he disappears with 23 health points left.',
    loss: 10384,
  },
  {
    name: 'Mr. X',
    consequence: 'Removing the second B press costs a life',
    scene: 'final',
    title: 'Press B on frame 12,959 to beat Mr. X',
    comparison: 'Release B on frame 12,959',
    cue: 12959,
    poster: 12964,
    focus: 54,
    lead: 'Hold B for 2 frames as Thomas jumps over Mr. X. Release it after the first frame and Thomas sails past Mr. X without kicking. Keep only the second frame and he still wins.',
    inputs: [
      'After the first kick, Mr. X recovers to 24 health points. Thomas takes a hit on frame 12,932 and has 36 left.',
      'Hold Up + Left from frame 12,945 through frame 12,950. Release Up. Keep Left held.',
      'Add B on frames 12,958 and 12,959. Release B on frame 12,960.',
    ],
    stills: [
      [
        12959,
        'Jump frame 13 starts the kick',
        'The jump began on frame 12,946. At jump frame 12 the animation changes and skips the attack check. At jump frame 13 the game reads B.',
      ],
      [
        12961,
        'The kick registers before the bar empties',
        'The extended leg appears. The boss health byte changes from 24 to 255, the knockout marker. The orange bar still has 25 lit pixels.',
      ],
      [
        12964,
        '10,000 points appear over Mr. X',
        'The score changed on frame 12,963. The floating 10,000 appears one picture later. The orange bar finally empties on frame 12,966.',
      ],
    ],
    outcome:
      'Without the second B press, Mr. X has recovered to 25 health points by frame 13,125. Thomas is still fighting at x = 238 px with 12 health points. The same remaining inputs cost a life on frame 13,540. Removing only the first B press preserves the original knockout and exit.',
    loss: 13540,
  },
];

export const ending: Chapter['stills'] = [
  [
    13124,
    'Three enemies remain by the stairs',
    'Thomas has already entered the stairs. Three enemies are still visible to his right.',
  ],
  [
    13125,
    'The enemies disappear',
    'The enemies disappear. Subtract frame 487, the first picture without READY, to get 12,638 frames.',
  ],
  [
    13865,
    'The rescue confirms the clear',
    'The message appears 740 frames after the exit. Timing it would include the bonus.',
  ],
];
