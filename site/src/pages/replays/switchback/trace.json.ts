import recording from '../../../lib/switchback';
export function GET() {
  return new Response(JSON.stringify(recording),{headers:{'Content-Type':'application/json'}});
}
