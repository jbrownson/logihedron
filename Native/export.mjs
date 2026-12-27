// This is the only bridge to the browser build. Ship data, no JS runtime.
import {puzzle} from '../docs/puzzle.mjs';
import {Vector3} from '../docs/three.module.min.js';
import {writeFileSync,readFileSync} from 'node:fs';
const boards=[0,1,2].map(level=>{
  const cells=puzzle(level);
  return cells.map(c=>{
    const u=c.p.clone().cross(Math.abs(c.p.y)<.95?new Vector3(0,1,0):new Vector3(1,0,0)).normalize();
    const v=c.p.clone().cross(u);
    const angle=i=>Math.atan2(cells[i].p.dot(v),cells[i].p.dot(u));
    const ring=[...c.near].sort((a,b)=>angle(a)-angle(b));
    return [...c.p.toArray().map(x=>Math.round(1e6*x)),c.clue??-1,c.state,c.answer,...ring];
  });
});
const dest=new URL('App/Boards.json',import.meta.url);
const text='[\n'+boards.map(b=>'[\n'+b.map(row=>JSON.stringify(row)).join(',\n')+'\n]').join(',\n')+'\n]\n';
if(process.argv.includes('--check')){
 if(text!==readFileSync(dest,'utf8')) throw Error('Rebuild Boards.json with node Native/export.mjs');
}else writeFileSync(dest,text);
