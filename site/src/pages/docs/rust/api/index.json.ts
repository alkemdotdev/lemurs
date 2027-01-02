import { index } from '../../../../lib/rust-api';
import { revision } from '../../../../../scripts/debugger-build';

export function GET() {
  return Response.json({version: 1, revision: revision(), items: index});
}
