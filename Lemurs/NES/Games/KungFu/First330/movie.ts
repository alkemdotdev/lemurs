import { clock as rate } from '../film/experiments';
import { clock } from '../../../../../site/src/lib/records';

const start=487, finish=13103, initial=7551;
export const fmt = (f:number)=>f.toLocaleString('en-US');
export const fps = rate[0]/rate[1];

const stops=[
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


const reverseNotes: [number,string][] = [
  [1,'The clock starts when READY disappears.'],
  [start,'Thomas takes control. The timer starts.'],
  [1769,'The staff fighter falls. Release Left on frame 1,905 to let the knife catch up.'],
  [1978,'Hold Up and Left for 2 frames. Keep moving left to the stairs.'],
  [1996,'The knife hits as the game takes control. Thomas keeps all three lives.'],
  [2874,'Floor 2 loads. The first jump saves 11 frames over the 3:30.287 run.'],
  [4298,'The boomerang thrower falls. Thomas reaches the stairs with zero health.'],
  [5887,'Floor 3 loads. The first two floors match the 3:29.738 run.'],
  [7323,'Thomas defeats the Giant 6 frames earlier, with 21 HP left.'],
  [7351,'Jump left. The first knife takes 12 HP on the next frame.'],
  [7353,'Keep moving left. The second knife is coming from behind.'],
  [7493,'Hold Up and Right for 2 frames. Thomas turns to face the incoming knife.'],
  [7495,'Hold Left again. Thomas faces right as he moves toward the stairs.'],
  [7515,'The second knife pushes Thomas left to x = 76 px. He has already started climbing.'],
  [8389,'Floor 4 loads 22 frames earlier than in the previous two-jump run.'],
  [9833,'Thomas defeats the Wizard. This run beats all five bosses.'],
  [11446,'Floor 5 loads. The last fight follows the same inputs as the previous run.'],
  [12906,'Mr. X falls. Keep going left until the stairs take control.'],
  [13068,'The final climb starts. The exit clears in 2 frames.'],
  [13070,'The last enemies disappear. The timer stops at 3:29.372.'],
  [13810,'Sylvia’s rescue confirms the clear.'],
];

const movies = {
  single: {initial, finish, last:14256, stops, notes},
  reverse: {
    initial:7515, finish:13070, last:14234, notes:reverseNotes,
    stops:[[start,'Take control'],[1996,'Floor 1'],[7323,'Giant'],
      [7493,'Turn right'],[7515,'Knife hit'],[8389,'Floor 4'],
      [12906,'Mr. X'],[13070,'Finish'],[13810,'Rescue']],
  },
} as const;

export type Recording = keyof typeof movies;
export function recording(name:Recording) {
  const movie=movies[name];
  const time=(frame:number)=>clock(Math.round((Math.max(start,Math.min(frame,movie.finish))-start)*rate[1]*1000/rate[0]));
  const caption=(frame:number)=>movie.notes.findLast(([at])=>at<=frame)![1];
  return {...movie,time,caption};
}
