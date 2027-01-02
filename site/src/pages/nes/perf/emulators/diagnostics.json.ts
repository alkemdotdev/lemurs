import { diagnostics } from '../../../../lib/nes-diagnostics';

export function GET() {
  return Response.json(diagnostics);
}
