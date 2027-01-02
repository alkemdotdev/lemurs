import type { APIRoute } from 'astro';
import { scenes } from '../../../../../lib/nes-benchmarks';

const files=import.meta.glob<string>('../../../../../../../benchmarks/nesemu/example/*/raw.json',{query:'?raw',eager:true,import:'default'});
export const getStaticPaths=()=>scenes.map(([scene])=>({params:{scene}}));
export const GET:APIRoute=({params})=>{
  const content=files['../../../../../../../benchmarks/nesemu/example/'+params.scene+'/raw.json'];
  if (!content) throw Error('No NES trial data for '+params.scene);
  return new Response(content,{headers:{'Content-Type':'application/json; charset=utf-8'}});
};
