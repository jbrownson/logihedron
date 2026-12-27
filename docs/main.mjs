import * as T from './three.module.min.js';
import {puzzle,count,forced,levels,classicStart,levelName,progressKey as key} from './puzzle.mjs?v=2';
import {tiles,sky} from './visual.mjs';
import {Spin} from './spin.mjs';
import {enableVR} from './vr.mjs?v=3';

const $=id=>document.getElementById(id);
const icons={
 left:'M15 5l-7 7 7 7',right:'M9 5l7 7-7 7',mark:'M6 6l12 12M6 18 18 6',
 undo:'M9 5 3 11l6 6M3 11h12a6 6 0 010 12h-3',
 gem:'M12 1 21 12 12 23 3 12ZM12 1v22M3 12h18',
 hint:'M9 17c0-4-4-4-4-9a7 7 0 0114 0c0 5-4 5-4 9ZM9 20h6M11 23h2',
 vr:'M5 5h14q3 0 3 4v7q0 3-3 3h-2q-2 0-3-2l-1-2q-1-2-2 0l-1 2q-1 2-3 2H5q-3 0-3-3V9q0-4 3-4ZM7 11h1M16 11h1',
 help:'M9 8a3 3 0 1 1 5 2c-2 1-2 2-2 3M12 17v.3M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0',
 view:'M2 12Q12-2 22 12 12 26 2 12ZM16 12a4 4 0 1 1-8 0 4 4 0 1 1 8 0',
 globe:'M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0M2 12h20M12 2q-10 10 0 20 10-10 0-20'
};
const icon=k=>'<svg viewBox="0 0 24 24" aria-hidden="true"><path d="'+icons[k]+'"/></svg>';
for(const el of document.querySelectorAll('[data-i]'))el.insertAdjacentHTML('afterbegin',icon(el.dataset.i));
const canvas=$('game'),renderer=new T.WebGLRenderer({canvas,antialias:true,alpha:false});
renderer.xr.enabled=true;renderer.xr.setReferenceSpaceType('local');
const camera=new T.PerspectiveCamera(42,1,.04,80),scene=new T.Scene(),space=sky(scene);
const ray=new T.Raycaster(),pointer=new T.Vector2(),front=new T.Vector3(0,0,1);
let board,mesh,index=0,history=[],mode=1,hover=-1,pinned=-1,advice=[],inside=false,immersive=false,won=false,turnTo=null;
let timer,drag,dirty=true;
const spin=new Spin();
function save(){
 try{localStorage.setItem(key(index),JSON.stringify(board.map(c=>c.state)));localStorage.setItem('logihedron-board-v2',index)}catch{}
}
function load(i,reset=false){
 spin.stop();
 if(mesh){scene.remove(mesh);mesh.material.dispose();mesh.geometry.dispose()}
 index=(i+levels.length)%levels.length;board=puzzle(index);
 if(!reset)try{
   const s=JSON.parse(localStorage.getItem(key(index)));
   if(s?.length===board.length)for(const c of board)if(c.answer&&!c.fixed&&[-1,0,1].includes(s[c.id]))c.state=s[c.id];
 }catch{}
 mesh=tiles(board);scene.add(mesh);
 // Start with two zero clues in view on the introductory board.
 if(index===classicStart)mesh.quaternion.set(.313937,-.812744,.419597,.254617).normalize();
 else mesh.quaternion.setFromEuler(new T.Euler(-.09,-1.35,.08));
 if(inside)mesh.rotateOnWorldAxis(new T.Vector3(0,1,0),Math.PI);
 history=[];hover=pinned=-1;advice=[];turnTo=null;won=false;drag=null;
 $('level').textContent=levelName(index);
 $('cells').textContent=board.length+' faces';
 $('sheet').close();say('');setMode(1);resize();refresh();save();
}
function resize(){
 dirty=true;
 if(!mesh)return;
 mesh.setInside(inside);space.bg.inside.value=+inside;
 mesh.scale.setScalar(inside?3:1);
 if(immersive)return;
 const w=innerWidth,h=innerHeight,small=w<=750,short=h<=560&&w>=650;
 const offset=short?0:small?42:12;
 const radius=Math.max(.16,Math.min((w-(small?28:60))/h,1-(short?135:small?260:202)/h,.765));
 renderer.setPixelRatio(Math.min(devicePixelRatio,2));renderer.setSize(w,h,false);
 camera.clearViewOffset();camera.aspect=w/h;camera.fov=inside?78:42;
 camera.position.set(0,0,inside?0:Math.hypot(1,1/(radius*Math.tan(camera.fov*Math.PI/360))));
 if(!inside)camera.setViewOffset(w,h,0,offset,w,h);
 camera.updateProjectionMatrix();camera.updateMatrixWorld();
 space.bg.aspect.value=w/h;space.bg.radius.value=radius;space.bg.offset.value=2*offset/h;
 space.stars.density.value=renderer.getPixelRatio();
}
function refresh(){
 const lits=board.filter(c=>c.state===1).length,total=board.filter(c=>c.answer===1).length;
 $('lit').textContent=lits;$('outof').textContent='/ '+total+' lit';$('undo').disabled=!history.length;
 won=board.every(c=>c.answer!==1?c.state!==1:c.state===1);
 paint();
}
function paint(){
 dirty=true;
 for(const c of board){
   let done=0;
   if(c.clue!=null){
     const {free,lit}=count(board,c);
     done=(lit.length>c.clue || lit.length+free.length<c.clue)?-1:lit.length===c.clue?1:0;
   }
   const neighbor=c.near.includes(pinned)||(board[hover]?.clue!=null && c.near.includes(hover));
   const highlight=advice.includes(c.id)?2:c.id===hover||c.id===pinned?1:neighbor ? .5 : 0;
   mesh.paint(c,highlight,done);
 }
}
function setHover(id){
 if(hover!==id){hover=id;paint()}
}
function say(message,delay=4200){
 clearTimeout(timer);
 $('message').textContent=message;$('message').hidden=!message||immersive;
 if(message&&delay)timer=setTimeout(()=>say(''),delay);
}
function clear(){spin.stop();pinned=-1;advice=[];turnTo=null;say('')}
function act(c,value){
 if(immersive&&won){load(index+1);return}
 const prior=pinned;clear();
 if(!c){paint();return}
 if(c.clue!=null){
   pinned=c.id===prior?-1:c.id;
   if(pinned>=0)say(count(board,c).lit.length+' of '+c.clue+' touching faces lit');
   paint();return;
 }
 if(c.fixed){say('This face is a starting clue.');paint();return}
 history.push([c.id,c.state]);c.state=c.state===value?0:value;
 refresh();save();
 if(won&&!immersive)complete();
}
function undo(){
 if(!history.length)return;
 const [id,old]=history.pop();board[id].state=old;clear();refresh();save();
}
function lookAt(c){
 const target=front.clone().multiplyScalar(inside?-1:1);
 turnTo=new T.Quaternion().setFromUnitVectors(c.p.clone().applyQuaternion(mesh.quaternion),target).multiply(mesh.quaternion);
}
function hint(){
 clear();setHover(-1);
 if(won){complete();return}
 const depth=c=>c.p.clone().applyQuaternion(mesh.quaternion).z*(inside?-1:1);
 const wrong=board.filter(c=>c.state&&c.state!==c.answer).sort((a,b)=>depth(b)-depth(a))[0];
 if(wrong){
   advice=[wrong.id];lookAt(wrong);say('This '+(wrong.state===1?'light':'mark')+' conflicts with the solution. Try clearing it.',7000);
 }else{
   const moves=forced(board).sort((a,b)=>depth(board[b.clue])-depth(board[a.clue]));
   if(!moves.length)return;
   const m=moves[0];advice=[m.clue,...m.free];pinned=m.clue;
   lookAt(board[m.clue]);say(m.value===1?'Every highlighted blank is needed to reach this number.':'This clue has enough lights. Mark the highlighted blanks dark.',8000);
 }
 paint();
}
function setMode(v){
 mode=v;
 $('light').setAttribute('aria-pressed',v===1);$('mark').setAttribute('aria-pressed',v===-1);
 const touch=matchMedia('(pointer:coarse)').matches;
 $('guide').innerHTML=(inside?'Drag to look around':'Drag to rotate')+' <b>·</b> '+(touch?'Tap':'Click')+' to '+(v===1?'light':'mark')+' <b>·</b> '+(touch?'Drag and release to spin':'Right-click to '+(v===1?'mark':'light'));
}
function switchView(){
 clear();inside=!inside;mesh.rotateOnWorldAxis(new T.Vector3(0,1,0),Math.PI);
 $('view').innerHTML=icon(inside?'globe':'view')+'<span>'+(inside?'Go outside':'Go inside')+'</span>';
 setMode(mode);resize();paint();
}
function pick(e){
 pointer.set(e.clientX/innerWidth*2-1,1-e.clientY/innerHeight*2);
 ray.setFromCamera(pointer,camera);return hit(ray);
}
const shell=new T.Sphere(new T.Vector3(),3),pointOnShell=new T.Vector3(),inverse=new T.Quaternion();
function hit(r){
 if(inside){
   // A controller ray only needs the closest cell on the sphere.
   // Avoid scanning thousands of triangles for each hand on every frame.
   shell.center.copy(mesh.position);
   if(!r.ray.intersectSphere(shell,pointOnShell))return null;
   pointOnShell.sub(shell.center).applyQuaternion(inverse.copy(mesh.quaternion).invert());
   let best=-Infinity,cell;
   for(const c of board){
     const score=c.p.dot(pointOnShell);
     if(score>best){cell=c;best=score}
   }
   return cell;
 }
 mesh.updateMatrixWorld();
 const a=r.intersectObject(mesh,false)[0];
 if(a)return mesh.cellAt(a.faceIndex);
 // Extend the targets over the fine seams and the shared fan vertices.
 const local=r.ray.clone().applyMatrix4(new T.Matrix4().copy(mesh.matrixWorld).invert());
 const point=local.intersectSphere(new T.Sphere(new T.Vector3(),.98),new T.Vector3());
 if(!point)return null;
 return board.reduce((a,b)=>a.p.dot(point)>b.p.dot(point)?a:b);
}
canvas.oncontextmenu=e=>e.preventDefault();
canvas.onpointerdown=e=>{
 if(drag||e.button===1)return;
 canvas.setPointerCapture(e.pointerId);
 const caught=spin.stop();
 spin.sample(mesh.quaternion,e.timeStamp??performance.now());
 drag={caught,x:e.clientX,y:e.clientY,id:e.pointerId,cell:pick(e),opposite:e.button===2||e.ctrlKey,start:mesh.quaternion.clone(),vec:ray.ray.direction.clone()};
 turnTo=null;
};
canvas.onpointermove=e=>{
 if(!drag){
   const c=pick(e);setHover(c?.id??-1);canvas.style.cursor=c?'pointer':'grab';return;
 }
 if(drag.id!==e.pointerId)return;
 const dx=e.clientX-drag.x,dy=e.clientY-drag.y;
 if(Math.hypot(dx,dy)<5&&!drag.moved)return;
 dirty=true;drag.moved=true;setHover(-1);canvas.style.cursor='grabbing';
 if(inside){
   pointer.set(e.clientX/innerWidth*2-1,1-e.clientY/innerHeight*2);ray.setFromCamera(pointer,camera);
   mesh.quaternion.setFromUnitVectors(drag.vec,ray.ray.direction).multiply(drag.start);
 }else{
   const k=2.35/(space.bg.radius.value*innerHeight);
   mesh.quaternion.setFromAxisAngle(new T.Vector3(dy,dx,0).normalize(),k*Math.hypot(dx,dy)).multiply(drag.start);
 }
 spin.sample(mesh.quaternion,e.timeStamp??performance.now());
};
canvas.onpointerup=e=>{
 if(drag?.id!==e.pointerId)return;
 const d=drag;drag=null;canvas.style.cursor='grab';
 if(d.moved)spin.release(e.timeStamp??performance.now());
 else if(!d.caught)act(d.cell,d.opposite?-mode:mode);
 if(e.pointerType==='touch')setHover(-1);
};
canvas.onpointercancel=()=>{drag=null;spin.stop()};canvas.onpointerleave=()=>setHover(-1);
function modal(title,html,actions=[]){
 $('content').innerHTML='<h2>'+title+'</h2>'+html;
 for(const [label,fn,cls] of actions){
   const b=document.createElement('button');b.className='wide '+(cls||'');b.textContent=label;
   b.onclick=()=>{$('sheet').close();fn()};$('content').append(b);
 }
 $('sheet').showModal();
}
function complete(){
 modal('Puzzle complete','<p>All '+$('lit').textContent+' lights are in place.</p>',[
   [index===levels.length-1?'Back to puzzle 01':'Next puzzle',()=>load(index+1),'primary'],['Play again',()=>load(index,true)]]);
}
$('help').onclick=()=>modal('How to play',`
<p>Each number counts the <strong>lit faces</strong> that share an edge with it. Numbers never light up. Select a number to highlight its neighbors.</p>
<p>Light a hollow diamond to fill it. Use <strong>Mark</strong> to rule a face out. Select again to clear it. A crystal with an extra outline is fixed.</p>
<p>Start with a zero. Its neighbors must stay dark. A red clue means too many lights or too few spaces left.</p>
<p>In VR, pinch with your <strong>right hand to light</strong> or your <strong>left to mark</strong>. Use the corresponding trigger on Quest. Repeat to clear. With unidentified hands, select to cycle through light, mark and blank.</p>
<p>Drag and release to spin. Pinch to stop without changing a face.</p>`,[['Got it',()=>{},'primary']]);
$('choose').onclick=()=>modal('Puzzles','',[
 ...levels.map((n,i)=>[levelName(i)+'  ·  '+(10*n*n+2)+' faces',()=>load(i),i===index?'current':'']),
 ['Restart this puzzle',()=>modal('Restart puzzle?','<p>This clears your lights and marks on this board.</p>',[['Restart',()=>load(index,true),'primary'],['Cancel',()=>{}]])]
]);
$('close').onclick=()=>$('sheet').close();
$('sheet').onclick=e=>{if(e.target===$('sheet')){
 const rect=e.target.getBoundingClientRect();
 if(e.clientX<rect.left||e.clientX>rect.right||e.clientY<rect.top||e.clientY>rect.bottom)e.target.close();
}};
$('view').onclick=switchView;$('next').onclick=()=>load(index+1);$('prev').onclick=()=>load(index-1);
$('undo').onclick=undo;$('light').onclick=()=>setMode(1);$('mark').onclick=()=>setMode(-1);$('hint').onclick=hint;
window.onkeydown=e=>{
 if($('sheet').open||immersive||e.altKey)return;
 if((e.ctrlKey||e.metaKey)&&e.key!=='z')return;
 const action={z:undo,h:hint,l:()=>setMode(1),m:()=>setMode(-1),v:switchView,escape:()=>{clear();paint()}}[e.key.toLowerCase()];
 if(action){e.preventDefault();action()}
};
window.addEventListener('resize',resize);
let initial=0;try{initial=Number(localStorage.getItem('logihedron-board-v2'))||0}catch{}
load(levels[initial]?initial:0);
const vr=enableVR({renderer,scene,spin,hit,act,setHover,modal,button:$('vr'),mesh:()=>mesh,won:()=>won,
 enter(){
   const outside=!inside;
   // The XR renderer now owns the framebuffer. Don't resize it to the
   // browser window while switching from the globe to the interior.
   immersive=true;
   try{
     if(outside)switchView();
     camera.clearViewOffset();camera.position.set(0,0,0);camera.updateProjectionMatrix();
     clear();setHover(-1);return outside;
   }catch(err){
     immersive=false;
     if(outside&&inside)switchView();else resize();
     throw err;
   }
 },
 exit(outside){spin.stop();immersive=false;mesh.position.set(0,0,0);camera.quaternion.identity();if(outside)switchView();else resize();setHover(-1);if(won)complete()}
});
let last=0;
renderer.setAnimationLoop((t,frame)=>{
 const finishing=!!turnTo;
 if(spin.advance(mesh.quaternion,(t-last)/1000))dirty=true;
 if(frame)vr(frame,t);
 if(turnTo){
   mesh.quaternion.rotateTowards(turnTo,Math.min(.08,(t-last)/1000)*4.2);
   if(mesh.quaternion.angleTo(turnTo)<.001)turnTo=null;
 }
 if(frame||dirty||turnTo||finishing)renderer.render(scene,camera);
 dirty=false;last=t;
});
