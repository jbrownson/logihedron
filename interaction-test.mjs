// Exercise the same scene, pointer handlers and WebXR input with simulated
// poses. Only the DOM, animation clock and GPU output are stand-ins.
import assert from 'node:assert/strict';
import * as Three from './docs/three.module.min.js';
import { readFileSync } from 'node:fs';
import { puzzle,levels,progressKey } from './docs/puzzle.mjs';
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
let frame,scene,camera,fakeRenderer;
const renderer=class {
 xr={setReferenceSpaceType(){},setSession:async()=>{},getReferenceSpace:()=>({})};
 setPixelRatio(){} getPixelRatio(){return 1} setSize(){}
 setAnimationLoop(f){frame=f;fakeRenderer=this}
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
const starting=board.filter(c=>c.state===1).length;
function centerCell(c,inside){
 const mesh=draw();
 mesh.quaternion.setFromUnitVectors(c.p,new Three.Vector3(0,0,inside?-1:1));
 mesh.updateMatrixWorld();
}
const open=board.find(c=>!c.fixed&&c.answer===1);
centerCell(open,false);
clickCell(open);assert.equal(+ui.lit.textContent,starting+1);ui.undo.onclick();assert.equal(+ui.lit.textContent,starting);
clickCell(open,2);assert.equal(JSON.parse(memory.get(progressKey(0)))[open.id],-1);
ui.undo.onclick();
ui.hint.onclick();assert.ok(!ui.message.hidden);
for(let i=0;i<45;i++)draw();
ui.view.onclick();
for(let level=0;level<levels.length;level++){
 const b=puzzle(level);
 for(const c of b.filter(c=>c.answer===1&&!c.fixed)){
   centerCell(c,true);clickCell(c);
 }
 assert.ok(ui.sheet.open);
 assert.ok(ui.content.innerHTML.includes('complete'));
 ui.sheet.close();ui.next.onclick();
}
console.log('Ray picking, undo, mark, hint, view switch and all completions passed.');
ui.choose.onclick();buttons.at(-1).onclick();buttons.at(-2).onclick();
assert.equal(+ui.lit.textContent,starting);
const source={targetRayMode:'transient-pointer',targetRaySpace:{}};
const session={inputSources:[source],addEventListener:(name,fn)=>listeners[name]=fn};
Object.defineProperty(navigator,'xr',{value:{requestSession:async()=>session}});
await ui.vr.onclick();
const transform={position:{x:0,y:1.6,z:0},orientation:new Three.Quaternion()};
const xrFrame={getViewerPose:()=>({transform}),getPose:()=>({transform})};
const tick=()=>frame(time+=16,xrFrame);
const event=()=>({inputSource:source,frame:xrFrame,timeStamp:time});
const state=()=>JSON.parse(memory.get(progressKey(0)))[open.id];
const tap=(hand,duration=0)=>{
 source.handedness=hand;listeners.selectstart(event());time+=duration;listeners.select(event());
};
centerCell(open,true);tick();
tap('right',1000);assert.equal(state(),1);
tap('right');assert.equal(state(),0);
tap('left');assert.equal(state(),-1);
tap('left',1200);assert.equal(state(),0);
for(const v of [1,-1,0]){tap('none');assert.equal(state(),v)}
source.targetRayMode='tracked-pointer';tick();
tap('right');assert.equal(state(),1);
tap('left');assert.equal(state(),-1);
tap('left');assert.equal(state(),0);
const mesh=scene.children.find(o=>o.cellAt);
const initial=mesh.quaternion.clone();
const y=new Three.Vector3(0,1,0);
listeners.selectstart(event());
transform.orientation.setFromAxisAngle(y,.02);tick();
assert.ok(initial.angleTo(mesh.quaternion)<.00001);
for(let a of [.043,.09,.13,.17,.21]){transform.orientation.setFromAxisAngle(y,a);tick()}
listeners.select(event());
const atRelease=mesh.quaternion.clone();
assert.ok(initial.angleTo(atRelease)>.15);
tick();tick();assert.ok(atRelease.angleTo(mesh.quaternion)>.02);
const caught=mesh.quaternion.clone(),before=memory.get(progressKey(0));
tap('right');tick();tick();
assert.ok(caught.angleTo(mesh.quaternion)<.00001);
assert.equal(memory.get(progressKey(0)),before);
listeners.selectstart(event());
transform.orientation.setFromAxisAngle(y,.4);tick();
for(let i=0;i<10;i++)tick();
listeners.select(event());
const stopped=mesh.quaternion.clone();tick();tick();
assert.ok(stopped.angleTo(mesh.quaternion)<.00001);
listeners.end();draw();
console.log('Handed pinches, long selections, one-pointer cycle, controller, coast, catch and stationary release passed.');

// Exercise launch from the outside view too. A rejected request should
// leave the current board untouched and the next user gesture can retry.
ui.view.onclick();
const saved=memory.get(progressKey(0));
const oldWarn=console.warn, warnings=[];
console.warn=(...info)=>warnings.push(info);
navigator.xr.requestSession=async()=>{throw new DOMException('Access <blocked>','SecurityError')};
await ui.vr.onclick();
assert.match(ui.content.innerHTML,/Session request.*SecurityError.*&lt;blocked&gt;/);
assert.ok(!ui.vr.disabled);
assert.match(ui.view.innerHTML,/Go inside/);
let requests=0,resolveRequest;
navigator.xr.requestSession=(...args)=>{
 assert.deepEqual(args,['immersive-vr']);requests++;
 return new Promise(resolve=>{resolveRequest=resolve});
};
buttons.at(-2).onclick();
await ui.vr.onclick();
assert.equal(requests,1);
assert.ok(ui.vr.disabled);
resolveRequest(session);
await new Promise(resolve=>setImmediate(resolve));
assert.match(ui.view.innerHTML,/Go outside/);
await ui.vr.onclick();
assert.equal(requests,1);
listeners.end();
assert.match(ui.view.innerHTML,/Go inside/);
let closed=0;
session.end=async()=>{closed++;listeners.end()};
navigator.xr.requestSession=async()=>session;
const attach=fakeRenderer.xr.setSession;
fakeRenderer.xr.setSession=async()=>{throw new Error('layer rejected')};
await ui.vr.onclick();
assert.equal(closed,1);
assert.match(ui.content.innerHTML,/Headset display.*layer rejected/);
assert.match(ui.view.innerHTML,/Go inside/);
assert.equal(warnings.length,2);
console.warn=oldWarn;
ui.sheet.close();
fakeRenderer.xr.setSession=attach;
await ui.vr.onclick();
assert.match(ui.view.innerHTML,/Go outside/);
listeners.end();
assert.equal(memory.get(progressKey(0)),saved);
console.log('VR rejection, retry, duplicate activation, display failure and re-entry passed.');
