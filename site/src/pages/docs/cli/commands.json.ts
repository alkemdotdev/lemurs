import { catalog } from '../../../lib/cli-reference';

export function GET() {
  return Response.json(catalog);
}
