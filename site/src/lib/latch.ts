import { z } from 'astro/zod';
import schema from '../../../Lemurs/NES/Instruments/Latch/record.schema.json';
import leanRun from '../../../Lemurs/NES/Instruments/Latch/lean.json';
import tetanesRun from '../../../Lemurs/NES/Instruments/Latch/tetanes.json';

const { properties: fields, $defs } = schema;
const profile = fields.profile.properties;
export const identity = {
  schema: fields.schema.const,
  instrument: fields.instrument.const,
  sha256: fields.sha256.const,
};

const control = new RegExp($defs.text.not.pattern);
const text = z.string().regex(new RegExp($defs.text.pattern))
  .refine(value => !control.test(value) && [...value].length <= $defs.text.maxLength);
const d4 = z.enum($defs.d4.enum);
const byte = z.string().regex(new RegExp($defs.byte.pattern));

// Check both published examples and local files against the same cartridge revision.
export const record = z.strictObject({
  schema: z.literal(identity.schema),
  instrument: z.literal(identity.instrument),
  sha256: z.literal(identity.sha256),
  profile: z.strictObject({
    kind: z.enum(profile.kind.enum), model: text, cpu: text, ppu: text, loader: text,
    start: z.enum(profile.start.enum), phase: text,
    warmupSeconds: z.int().min(profile.warmupSeconds.minimum).max(profile.warmupSeconds.maximum).nullable(),
  }),
  readings: z.strictObject({ BOOT: d4, PRE: d4, POST: d4, LATE: d4, SAME: d4, CROSS: d4, PLP: byte, RTI: byte }),
});
export const names = record.shape.readings.keyof().options;
export const lean = record.parse(leanRun);
export const tetanes = record.parse(tetanesRun);
