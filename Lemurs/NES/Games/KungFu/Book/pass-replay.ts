import positions from './PassReplay/positions.json';

export const clips = { setup:9789, pass:11780, stay:11780, ascent:12371 };
export type Track = 'pass' | 'stay';
export type Clip = keyof typeof clips;
export const count = (n:number) => n.toLocaleString('en-US');

export function clipFor(track:Track, frame:number) {
  const clip = frame < clips.pass ? 'setup' : frame < clips.ascent ? track : 'ascent';
  const offset = frame-clips[clip];
  const row = positions[clip][offset];
  if (row === undefined || (track === 'stay' && clip !== track))
    throw new Error(`No Kung Fu ${track} capture at frame ${frame}`);
  const start = clips[clip] + Math.floor(offset/64)*64;
  return {file:`${clip}-${start}.webp`, dx:(offset%8)*256, dy:(Math.floor(offset/8)%8)*240, row};
}

// The only difference between the two controller streams is frame 11,798.
export function direction(track:Track, frame:number) {
  if (frame <= 10023) return 'Left';
  if (frame <= 11396) return '';
  if (frame <= 11422) return 'Right';
  if (frame <= 11454) return 'Left';
  if (frame <= 11495) return 'Right';
  if (frame < (track==='pass'?11798:11799)) return 'Down';
  if (frame <= 11833) return 'Left';
  if (frame <= 12337) return 'Right';
  return '';
}

// During dismissal the two figures are still and the camera follows Thomas.
// The decision on frame 11,833 reads the screen bytes saved on frame 11,832.
export function readout(track:Track, frame:number) {
  const {row} = clipFor(track,frame);
  if (!row) return ['Thomas fell', 'No health left'];
  if (frame >= 11803 && frame <= 11832) {
    const front = (track==='pass'?1277:1278) - (row[0]-128);
    return [`Front figure · ${front} px`, `Low byte · ${front%256}`];
  }
  if (frame===11833) return track==='pass' ? ['The game keeps 1,121 px', 'Wizard behind'] :
    ['The game keeps 1,278 px', 'Wizard ahead'];
  return [frame > 12337 ? 'Automatic climb' : `Thomas · ${count(row[0])} px`, `${row[2]} HP`];
}

export function explain(frame:number, paired:boolean) {
  if (frame < 10024) return 'Walk away from the Wizard. The stairs are to the right.';
  if (frame < 11397) return 'Wait for the Wizard’s countdown to run out. Jump to Approach to skip the wait.';
  if (frame < 11423) return 'Walk toward the Wizard until he starts to cast.';
  if (frame < 11454) return 'Turn left during the spell. This puts the two figures farther apart.';
  if (frame < 11495) return 'The double forms on the left. Hold Right while the smoke clears.';
  if (frame < 11798) return 'The Wizard is behind Thomas. His double stands on the right. Hold Down through frame 11,797.';
  if (frame === 11798) return paired ? 'Only this input differs. Change from Down to Left now, or hold Down for one more frame.' :
    'Release Down and press Left now. The next frame is too late.';
  if (frame < 11803) return 'Both attempts now hold Left. Thomas starts walking one frame earlier in the successful attempt.';
  if (frame < 11832) return 'The two figures stop moving. As Thomas walks left, the camera carries the right figure toward the edge of the screen.';
  if (frame === 11832) return paired ? 'The camera puts the front figure at 256 px or 255 px. The game saves only the low byte for the comparison.' :
    'The right figure is just off the screen at 256 px. Its low byte is now 0.';
  if (frame === 11833) return 'The game compares the previous frame’s two bytes. It keeps the figure with the larger value.';
  if (frame < 11913) return 'Thomas turns right. Watch which side of him the Wizard appears on.';
  if (paired) {
    if (frame < 12231) return 'The later turn leaves the Wizard blocking Thomas. The earlier turn lets Thomas walk away.';
    return 'Thomas falls on the later attempt. The earlier turn gets him to the stairs with all four lives.';
  }
  if (frame < 12337) return 'Thomas walks right. The Wizard follows him and still has all 48 health points.';
  if (frame < 12430) return 'The game takes control on frame 12,337. Release Right. The Wizard disappears and the screen scrolls.';
  return 'Thomas climbs to floor 5. The enemy health bar is still full.';
}
