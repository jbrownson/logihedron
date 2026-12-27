import {puzzle,levels,forced,count} from './docs/puzzle.mjs';
import assert from 'node:assert/strict';
for(const [i,n] of levels.entries()){
 const b=puzzle(i);
 assert.equal(b.length,10*n*n+2);
 assert.equal(b.filter(c=>c.near.length===5).length,12);
 for(const c of b){
   assert.ok([5,6].includes(c.near.length));
   assert.equal(c.near.length,c.corners.length);
   assert.ok(c.near.every(j=>b[j].near.includes(c.id)));
   assert.ok(b.some(d=>c.p.dot(d.p)<-.999999));
   if(c.clue!=null)assert.ok(c.near.some(j=>b[j].answer));
 }
 let rounds=0;
 const given=b.filter(c=>c.fixed), clues=b.filter(c=>c.clue!=null);
 while(true){
   const moves=forced(b);
   if(!moves.length)break;
   rounds++;
   for(const m of moves)for(const j of m.free){
     assert.equal(b[j].answer,m.value);b[j].state=m.value;
   }
 }
 for(const c of b)assert.equal(c.state,c.answer);
 for(const c of clues)assert.equal(count(b,c).lit.length,c.clue);
 console.log(i+1,b.length,'faces',clues.length,'clues',given.length,'given',given.filter(c=>c.answer===1).length,'lit',rounds,'rounds');
}

import {Spin} from './docs/spin.mjs';
import {Vector3,Quaternion} from './docs/three.module.min.js';
const spinDistance=hz=>{
 const q=new Quaternion(),spin=new Spin(),axis=new Vector3(0,1,0);
 spin.sample(q,0);q.setFromAxisAngle(axis,.28);spin.sample(q,70);spin.release(70);
 const start=q.clone();
 for(let i=0;i<2*hz;i++)spin.advance(q,1/hz);
 assert.equal(spin.speed,0);
 return start.angleTo(q);
};
const ref=spinDistance(90);
assert.ok(ref>.45&&ref<.52);
for(const hz of [60,72,80,120])assert.ok(Math.abs(spinDistance(hz)-ref)<.001);
console.log('Flick distance is consistent at 60–120 Hz.');
