// Dual of a frequency-n icosahedral triangulation. Each original grid
// vertex becomes a cell. Sorting its triangles gives the boundary polygon.
import {Vector3, IcosahedronGeometry} from './three.module.min.js';
export function makeShell(frequency) {
  const triangles = new IcosahedronGeometry(1,frequency-1);
  const pos=triangles.attributes.position, directory=new Map(), cells=[];
  function vertex(i){
    const p=new Vector3().fromBufferAttribute(pos,i).normalize();
    const key=p.toArray().map(x=>Math.round(x*1e5)).join(',');
    if(!directory.has(key)){
      directory.set(key,cells.length);
      cells.push({p,id:cells.length,corners:[],near:new Set()});
    }
    return cells[directory.get(key)];
  }
  for(let i=0;i<pos.count;i+=3){
    const tri=[vertex(i),vertex(i+1),vertex(i+2)];
    const center=tri.reduce((s,c)=>s.add(c.p),new Vector3()).normalize();
    for(const c of tri){
      c.corners.push(center);
      for(const d of tri) if(c!==d)c.near.add(d.id);
    }
  }
  triangles.dispose();
  for(const c of cells){
    const u=c.p.clone().cross(Math.abs(c.p.y)<.95?new Vector3(0,1,0):new Vector3(1,0,0)).normalize();
    const v=c.p.clone().cross(u);
    const angle=a=>Math.atan2(a.dot(v),a.dot(u));
    c.corners.sort((a,b)=>angle(a)-angle(b));
    c.near=[...c.near];
    c.center=c.corners.reduce((s,k)=>s.add(k),new Vector3()).multiplyScalar(1/c.corners.length);
    c.size=c.corners.reduce((s,k)=>s+k.distanceTo(c.center),0)/c.corners.length;
  }
  return cells;
}
function rng(seed){
  return ()=>{ seed=Math.imul(1664525,seed)+1013904223|0;return (seed>>>0)/4294967296 };
}
export const levels=[8,10,12,3,3,4,4,5,5];
export const classicStart=3;
export function progressKey(i){
  return i<classicStart?'logihedron-density-'+levels[i]:'logihedron-v1-'+(i-classicStart);
}
export function levelName(i){
  return (i<classicStart?'Puzzle ':'Classic ')+String(1+(i<classicStart?i:i-classicStart)).padStart(2,'0');
}
export function count(board,c){
  const free=[],lit=[];
  for(const j of c.near){
    const d=board[j];
    if(d.clue!=null)continue;
    if(d.state===1)lit.push(j);
    if(d.state===0)free.push(j);
  }
  return {free,lit};
}
export function forced(board){
  const moves=[];
  for(const c of board)if(c.clue!=null){
    const {free,lit}=count(board,c);
    if(!free.length)continue;
    if(lit.length===c.clue || lit.length+free.length===c.clue)
      moves.push({clue:c.id,free,value:lit.length===c.clue?-1:1});
  }
  return moves;
}
// Conceal every playable cell first. If deduction stalls, expose one
// useful given and try again. The same two deductions power the hint button.
export function puzzle(level){
  const board=makeShell(levels[level]);
  const random=rng([123,920,52,41,324,917,381,194,701][level]);
  const shuffle=a=>{for(let i=a.length-1;i>0;i--){
    const j=Math.floor(random()*(i+1));[a[i],a[j]]=[a[j],a[i]];
  }return a};
  const order=shuffle([...board]);
  for(const c of order){
    c.state=0;
    c.answer=random()<.46?1:-1;
    c.clue=random()<.29?0:null;
  }
  for(const c of order){
    if(c.clue==null && !c.near.some(j=>board[j].clue!=null)){
      const n=c.near.map(j=>board[j]);
      n.sort((a,b)=>b.near.filter(k=>board[k].clue==null).length-a.near.filter(k=>board[k].clue==null).length);
      n[0].clue=0;
    }
  }
  for(const c of board) if(c.clue!=null){
    c.answer=0;
    c.clue=c.near.filter(j=>board[j].clue==null && board[j].answer===1).length;
  }
  const give=c=>{c.fixed=true;c.state=c.answer};
  order.filter(c=>c.answer===1).slice(0,Math.ceil(board.length*.072)).forEach(give);
  for(;;){
    const next=forced(board);
    if(next.length){
      for(const m of next)for(const i of m.free)board[i].state=m.value;
    }else{
      const open=order.filter(c=>c.answer && !c.state);
      if(!open.length)break;
      const score=c=>c.near.reduce((s,j)=>{
        const d=board[j];if(d.clue==null)return s;
        const {free,lit}=count(board,d);
        const needed=d.clue-lit.length;
        return s+1+((c.answer===1?needed:free.length-needed)===1?5:0);
      },0);
      // Preserve the original stable tie break without scoring each cell
      // repeatedly in a sort, especially on the high-density boards.
      let best=-1, choice;
      for(const c of open){
        const points=score(c);
        if(points>best){best=points;choice=c}
      }
      give(choice);
    }
  }
  for(const c of board)if(!c.fixed)c.state=0;
  return board;
}
