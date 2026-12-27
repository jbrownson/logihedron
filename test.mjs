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
