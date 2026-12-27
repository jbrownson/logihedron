// Exercise the same scene, pointer handlers and WebXR input with simulated
// poses. Only the DOM, animation clock and GPU output are stand-ins.
import assert from 'node:assert/strict';
import * as Three from './docs/three.module.min.js';
import { readFileSync } from 'node:fs';
import { puzzle } from './docs/puzzle.mjs';
const buttons=[],elements={},memory=new Map(),listeners={};
function element(){
 return {style:{},dataset:{},innerHTML:'',textContent:'',open:false,
   getContext(){return {fillText(){},fillRect(){}}},querySelector(){return element()},
   setPointerCapture(){},setAttribute(k,v){this[k]=v},insertAdjacentHTML(){},
   showModal(){this.open=true},close(){this.open=false},append(b){buttons.push(b)}};
}
Object.assign(globalThis,{document:{
 createElement:element,querySelectorAll:()=>[],getElementById:id=>elements[id]??=element()
},window:globalThis,isSecureContext:true,matchMedia:()=>({matches:false}),
 innerWidth:1280,innerHeight:800,devicePixelRatio:1,addEventListener(){},
 localStorage:{setItem:(k,v)=>memory.set(k,String(v)),getItem:k=>memory.get(k)??null}});
let frame,scene,camera;
const renderer=class {
 xr={setReferenceSpaceType(){},setSession:async()=>{},getReferenceSpace:()=>({})};
 setPixelRatio(){} getPixelRatio(){return 1} setSize(){}
 setAnimationLoop(f){frame=f}
 render(s,c){scene=s;camera=c;c.updateMatrixWorld();s.updateMatrixWorld()}
};
globalThis.TestThree={...Three,WebGLRenderer:renderer};
const src=readFileSync(new URL('./docs/main.mjs',import.meta.url),'utf8')
 .replace("import * as T from './three.module.min.js';","const T=globalThis.TestThree;")
 .replaceAll("from './","from '"+new URL('./docs/',import.meta.url).href);
await import('data:text/javascript;base64,'+Buffer.from(src).toString('base64')).catch(e=>{console.error(e.message);process.exit(1)});
const ui=elements, game=ui.game;
let time=1;
function draw(){frame(time+=20);return scene.children.find(o=>o.cellAt)}
function clickCell(c,button=0){
 const mesh=draw();
 const p=c.center.clone().applyMatrix4(mesh.matrixWorld).project(camera);
 assert.ok(Math.abs(p.x)<1 && Math.abs(p.y)<1);
 const e={pointerId:1,button,clientX:(p.x+1)*innerWidth/2,clientY:(1-p.y)*innerHeight/2};
 game.onpointerdown(e);game.onpointerup(e);
}
let board=puzzle(0);
function centerCell(c,inside){
 const mesh=draw();
 mesh.quaternion.setFromUnitVectors(c.p,new Three.Vector3(0,0,inside?-1:1));
 mesh.updateMatrixWorld();
}
const open=board.find(c=>!c.fixed&&c.answer===1);
centerCell(open,false);
clickCell(open);assert.equal(+ui.lit.textContent,9);ui.undo.onclick();assert.equal(+ui.lit.textContent,8);
clickCell(open,2);assert.equal(JSON.parse(memory.get('logihedron-v1-0'))[open.id],-1);
ui.undo.onclick();
ui.hint.onclick();assert.ok(!ui.message.hidden);
for(let i=0;i<45;i++)draw();
ui.view.onclick();
for(let level=0;level<6;level++){
 const b=puzzle(level);
 for(const c of b.filter(c=>c.answer===1&&!c.fixed)){
   centerCell(c,true);clickCell(c);
 }
 assert.ok(ui.sheet.open);
 assert.ok(ui.content.innerHTML.includes('complete'));
 ui.sheet.close();ui.next.onclick();
}
console.log('Ray picking, undo, mark, hint, view switch and all six completions passed.');
ui.choose.onclick();buttons.at(-1).onclick();buttons.at(-2).onclick();
assert.equal(+ui.lit.textContent,8);
const source={targetRayMode:'transient-pointer',targetRaySpace:{}};
const session={inputSources:[source],addEventListener:(name,fn)=>listeners[name]=fn};
Object.defineProperty(navigator,'xr',{value:{requestSession:async()=>session}});
await ui.vr.onclick();
const transform={position:{x:0,y:1.6,z:0},orientation:new Three.Quaternion()};
const xrFrame={getViewerPose:()=>({transform}),getPose:()=>({transform})};
const tick=()=>frame(time+=16,xrFrame);
const event={inputSource:source,frame:xrFrame};
centerCell(open,true);tick();listeners.selectstart(event);listeners.select(event);
assert.equal(+ui.lit.textContent,9);
source.targetRayMode='tracked-pointer';tick();listeners.selectstart(event);listeners.select(event);
assert.equal(+ui.lit.textContent,8);
listeners.selectstart(event);transform.orientation.setFromAxisAngle(new Three.Vector3(0,1,0),.5);
tick();listeners.select(event);assert.equal(+ui.lit.textContent,8);
listeners.end();draw();
console.log('Simulated pinch, trigger, drag and session exit passed.');
