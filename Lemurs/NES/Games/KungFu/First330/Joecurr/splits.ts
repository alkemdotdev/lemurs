import {ReverseJump} from '../../splits.json';

// Visible events only. Do not use the RAM trigger two frames before the
// empty hall, or substitute input rows from a reconstruction of the video.
const joecurr = {
  ready: [489,3090,6103,8671,11739],
  award: [1802,4358,7383,9959,13043],
  clear: [2016,4529,7593,10153,13204],
  finish: 13204,
};
const lemurs = {
  ready: ReverseJump.ready,
  award: [1772,4301,7326,9836,12909],
  clear: [1998,4472,7517,10032,13070],
  finish: ReverseJump.finish,
};

function times(run:typeof lemurs,i:number) {
  const first=run.ready[i];
  const award=run.award[i]-first;
  const clear=run.clear[i]-first;
  const total=(run.ready[i+1]??run.finish)-first;
  if(!(0<award && award<clear && clear<=total))throw new Error('Bad floor '+(i+1)+' comparison');
  return {first,award,clear,total};
}

export const timing=lemurs.ready.map((_,i)=>{
  const left=times(joecurr,i), right=times(lemurs,i);
  const legs=[
    {label:'Start to boss points',left:left.award,right:right.award},
    {label:'Points to empty hall',left:left.clear-left.award,right:right.clear-right.award},
    ...(i===4?[]:[{label:'Hall to next floor',left:left.total-left.clear,right:right.total-right.clear}]),
  ];
  const gain=left.total-right.total;
  if (legs.reduce((lead,leg)=>lead+leg.left-leg.right,0)!==gain)
    throw new Error('The three intervals must account for the whole floor');
  return {floor:i+1, left,right,legs,gain};
});
export const totalGain=timing.reduce((total,t)=>total+t.gain,0);
if (totalGain!==132 || timing.map(t=>t.gain).join()!=='55,0,66,11,0')
  throw new Error('Recheck the READY and exit cues in the two Game A recordings');

type Cue = readonly [elapsed:number, label:string, caption:string];
type Chapter = { name:string; initial:number; youtube:number; note:string; cues:Cue[] };
export const chapters:Chapter[]=[
  {
    name:'Staff fighter',initial:1491,youtube:27,
    note:'The 2,000 points appeared 28 frames sooner. Joecurr made up 12 frames on the way to the stairs. It hit Thomas as the stairs took control. He started higher up and needed seven rises instead of nine. The transition saved another 39 frames.',
    cues:[
      [1285,'First award','The 2,000 points appear above our staff fighter. Joecurr is still fighting.'],
      [1313,'Both down','Joecurr gets the same award 28 frames later.'],
      [1491,'Jump','Thomas jumps with 1 HP in our run. Watch for the knife at the left edge.'],
      [1511,'Knife hit','Our hallway clears. Thomas flickers after the hit. Joecurr still has pursuers.'],
      [1527,'Both clear','Joecurr reaches the empty hallway 16 frames after us.'],
    ],
  },
  {
    name:'Boomerang thrower',initial:1268,youtube:69,
    note:'Both runs take the boomerang hit and reach the 3,000-point award together. The halls clear together too. The one red pixel left on screen is consistent with zero HP in our replay.',
    cues:[
      [1214,'Boomerang','The low boomerang catches Thomas at the end of his jump.'],
      [1217,'Health bar','Both red health bars shrink to a single pixel.'],
      [1244,'First kick','The first kick has landed. Watch the orange enemy bar shrink.'],
      [1268,'3,000 points','Both awards appear on the same update. The flash one picture earlier is not the award.'],
      [1439,'Both clear','Both hallways are empty. The bonus takes the same time.'],
    ],
  },
  {
    name:'Giant',initial:1465,youtube:124,
    note:'Joecurr followed a jump kick with punches. We used two jump kicks. The 3,000 points appear together. The gain comes afterward. Our right turn delayed the knife hit until Thomas was on the stairs. We saved 19 frames to the empty hallway and 47 more before floor 4.',
    cues:[
      [1280,'Giant falls','Both runs get the 3,000 points here. Neither has a lead on this floor yet.'],
      [1447,'Turn right','We face right while jumping left. The knife is still behind Thomas.'],
      [1465,'Knife misses','In our run the knife passes Thomas’s foot. In four more frames it will hit.'],
      [1471,'Our exit','The knife has disappeared on our side. Joecurr’s knife thrower is still there.'],
      [1490,'Both clear','The thrower disappears from Joecurr’s picture. The lead is now 19 frames.'],
    ],
  },
  {
    name:'Wizard',initial:1130,youtube:160,
    note:'An extra grab costs Thomas 1 HP before the fight. Both runs use four low punches and get the 5,000 points together. Joecurr clears the hall two frames sooner, but we save 13 on the transition. Joecurr collects two 100-point health payments. We collect one. Those two frames of counting push Joecurr past the next timer update.',
    cues:[
      [1122,'Approach','Joecurr jumps clear of the group. We let a fighter catch up.'],
      [1130,'Grab','On our side a fighter grabs Thomas. His health drops from 38 HP to 37 HP.'],
      [1288,'5,000 points','Both runs earn the Wizard’s points at exactly the same time.'],
      [1482,'Joecurr clears','All the pursuers are gone on the left. We still have two frames to go.'],
      [1484,'Both clear','Our hall clears too. Joecurr leads this floor by two frames.'],
    ],
  },
  {
    name:'Mr. X',initial:1445,youtube:193,
    note:'Both runs earn 10,000 points at the same moment. Joecurr walks the last steps and we jump. The exit clears after 1,465 frames in both runs. All 132 frames were already saved before this floor.',
    cues:[
      [1247,'First kick','The first kick connects. Watch Mr. X’s health bar.'],
      [1272,'Counterattack','Mr. X jumps and hits Thomas in both runs.'],
      [1304,'10,000 points','Both runs earn 10,000 points. The timer still runs.'],
      [1445,'Walk or jump','Joecurr walks to the stairs. Thomas is still in the air on the right.'],
      [1465,'Finish','The last enemies vanish together on this floor’s clock. Both run timers stop.'],
    ],
  },
];
