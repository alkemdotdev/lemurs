import { clock as rate } from '../film/experiments';
import { clock } from '../../../../../site/src/lib/records';

export const start=487, finish=13103, last=14256, initial=7551;
export const fmt = (f:number)=>f.toLocaleString('en-US');
export const time = (frame:number)=>clock(Math.round((Math.max(start,Math.min(frame,finish))-start)*rate[1]*1000/rate[0]));
export const fps = rate[0]/rate[1];

export const stops=[
  [start,'Take control'],[7454,'Release Left'],[7533,'Jump'],
  [initial,'Knife hit'],[7898,'Bonus'],[8422,'Floor 4'],
  [12939,'Mr. X'],[finish,'Finish'],[13843,'Rescue'],
] as const;

const notes:[number,string][]=[
  [1,'The run starts when READY disappears. These opening pictures do not count toward the time.'],
  [start,'READY disappears. The clock starts as Thomas takes control on floor 1.'],
  [1769,'The staff fighter falls. Thomas still needs to reach the stairs.'],
  [2885,'Floor 2 loads. This run follows the earlier 3:30.287 route through the first two floors.'],
  [4309,'The boomerang thrower falls. Thomas reaches the stairs with zero health points and keeps his life.'],
  [5898,'Floor 3 loads. Watch for the Giant at the left end of the hall.'],
  [7340,'Thomas beats the Giant with 13 health points left. Keep holding Left.'],
  [7356,'The first knife takes 12 health points. Thomas has 1 left as he walks toward the stairs.'],
  [7454,'Release Left for 22 frames. The knife thrower catches up behind Thomas.'],
  [7476,'Hold Left again. The high knife approaches from the right.'],
  [7533,'Add Up for 2 frames, then keep holding Left. The jump changes where Thomas starts climbing.'],
  [initial,'Thomas enters the stairs before the knife hits. Step forward 4 frames to see the knockback.'],
  [7555,'Thomas reels back. His health is gone, but the game already has control of the climb.'],
  [7726,'Thomas climbs from y = 116 px. He needs seven rises instead of nine.'],
  [7898,'The bonus starts 27 frames earlier than on the 3:30.287 route.'],
  [8422,'Floor 4 loads. The jump has saved 22 frames.'],
  [9866,'Thomas defeats the Wizard with four low punches.'],
  [11479,'Floor 5 loads. The lead is still 22 frames.'],
  [12939,'Mr. X falls. Keep moving left until the game takes over at the stairs.'],
  [13101,'The final climb starts. Two more pictures count toward the finish.'],
  [finish,'The enemies disappear. The timer stops at 3:29.921. The rescue confirms the clear.'],
  [13843,'Sylvia’s message confirms the first clear. The timer stays stopped.'],
];
export const caption=(frame:number)=>notes.findLast(([at])=>at<=frame)![1];
