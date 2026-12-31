import { readFile } from 'node:fs/promises';

// Keep the native Lean frame out of the artwork pipeline.
export async function GET() {
  const frame = await readFile('../Lemurs/NES/Instruments/Latch/screen.webp');
  return new Response(frame, { headers: { 'Content-Type': 'image/webp' } });
}
