import * as T from './three.module.min.js';

// Transient pointers (visionOS) give a selection ray at pinch onset.
// Keep that original cell even if the hand moves before release.
export function enableVR({renderer,scene,spin,hit,act,setHover,modal,button,mesh,won,enter,exit}){
 const ray=new T.Raycaster(),rotation=new T.Quaternion(),delta=new T.Quaternion();
 let active=null,session=null,outside=false,center=null,banner=null;
 const cursors=new Map();
 function cursor(source){
   if(!cursors.has(source)){
     const dot=new T.Mesh(new T.SphereGeometry(.012,12,8),new T.MeshBasicMaterial({color:0xcffff8,depthTest:false}));
     dot.renderOrder=30;scene.add(dot);cursors.set(source,dot);
   }
   return cursors.get(source);
 }
 function aim(source,frame){
   const ref=renderer.xr.getReferenceSpace();
   if(!ref)return false;
   const pose=frame.getPose(source.targetRaySpace,ref);
   if(!pose)return false;
   ray.ray.origin.copy(pose.transform.position);
   ray.ray.direction.set(0,0,-1).applyQuaternion(rotation.copy(pose.transform.orientation));
   return true;
 }
 const sphere=new T.Sphere(new T.Vector3(),3),contact=new T.Vector3(),axis=new T.Vector3();
 function target(){
   // Track the point on the shell, including controller translation.
   sphere.center.copy(center);
   if(!ray.ray.intersectSphere(sphere,contact))return false;
   contact.sub(center).normalize();
   return true;
 }
 function press(e){
   if(active||!center||!aim(e.inputSource,e.frame)||!target())return;
   const caught=spin.stop();
   active={source:e.inputSource,cell:hit(ray),caught,
     start:mesh().quaternion.clone(),dir:contact.clone(),drag:false};
   spin.sample(active.start,e.timeStamp??performance.now());
 }
 function release(e){
   if(active?.source!==e.inputSource)return;
   const a=active;active=null;
   if(a.drag){spin.release(e.timeStamp??performance.now());return}
   spin.stop();
   // A pinch that catches a spinning board must never edit it.
   if(a.caught)return;
   const hand=a.source.handedness;
   // When the runtime can't distinguish hands, one pointer cycles
   // blank -> light -> cross -> blank. Repeating a cross clears it.
   const value=hand==='left'?-1:hand==='right'?1:a.cell?.state?-1:1;
   act(a.cell,value);
 }
 function track(t){
   const angle=active.dir.angleTo(contact);
   const deadZone=.042;
   if(angle<=deadZone&&!active.drag)return;
   active.drag=true;
   // Take up the dead zone gradually, with no jump as a tap becomes a drag.
   axis.crossVectors(active.dir,contact).normalize();
   delta.setFromAxisAngle(axis,Math.max(0,angle-deadZone));
   mesh().quaternion.multiplyQuaternions(delta,active.start).normalize();
   spin.sample(mesh().quaternion,t);
 }
 function end(){
   for(const d of cursors.values()){scene.remove(d);d.material.dispose();d.geometry.dispose()}
   cursors.clear();
   if(banner){scene.remove(banner);banner.material.map.dispose();banner.material.dispose();banner.geometry.dispose();banner=null}
   active=session=center=null;exit(outside);
 }
 let starting=false;
 function failure(stage,err){
   const name=err?.name||'Error';
   let advice='Try again. If it repeats, reload this tab.';
   if(stage==='Session request'){
     if(name==='InvalidStateError'){
       advice='Exit any other immersive session, bring this tab to the front, then try again.';
     }else if(name==='SecurityError'||name==='NotAllowedError'){
       advice='Open the game directly in your headset browser. Check this site’s immersive access and allow VR when prompted.';
     }else if(name==='NotSupportedError'){
       advice='The browser could not start immersive VR. Open the game directly in Safari on Vision Pro or Quest Browser.';
     }
   }
   // Treat browser-provided error strings as untrusted text.
   const detail=String(err?.message||'').slice(0,350);
   const reason=[name,detail].filter(Boolean).join(' — ')
     .replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;');
   modal('Couldn’t start VR','<p><strong>'+stage+'</strong><br>'+reason+'</p><p>'+advice+'</p>',
     [['Try again',start,'primary'],['Reload game',()=>window.location.reload()]]);
   console.warn(stage,err);
 }
 async function start(){
   // A second click during a permission prompt must not cancel the first session.
   if(starting||session)return;
   if(!navigator.xr||!window.isSecureContext){
     modal('Play in VR','<p>Open this game over HTTPS in Safari on Vision Pro or in Quest Browser. On this screen, use <strong>Go inside</strong> to explore the same view.</p>');
     return;
   }
   starting=true;
   button.disabled=true;
   let stage='Session request',candidate=null,ended=false;
   try{
     // Keep the call in the user gesture. The shell uses local space and
     // the first viewer pose, so it needs no floor or hand-tracking data.
     candidate=await navigator.xr.requestSession('immersive-vr');
     stage='Headset display';
     const ready=renderer.xr.setSession(candidate);
     candidate.addEventListener('end',()=>{
       ended=true;
       if(session===candidate)end();
     },{once:true});
     await ready;
     if(ended)throw new Error('The headset ended the session during startup.');
     stage='Puzzle setup';
     outside=enter();
     session=candidate;
     session.addEventListener('selectstart',press);
     session.addEventListener('select',release);
     session.addEventListener('selectend',e=>{
       const held=active;
       if(held?.source===e.inputSource)setTimeout(()=>{if(active===held)active=null},80);
     });
   }catch(err){
     if(candidate&&!ended){
       try{await candidate.end()}catch(cleanupError){console.warn(cleanupError)}
       if(session===candidate)end();
     }
     failure(stage,err);
   }finally{
     starting=false;
     button.disabled=false;
   }
 }
 button.onclick=start;
 function showWin(pose){
   if(!banner){
     const c=document.createElement('canvas');c.width=1024;c.height=160;
     const ctx=c.getContext('2d');ctx.fillStyle='#10142b';ctx.fillRect(0,0,c.width,c.height);
     ctx.textAlign='center';ctx.font='bold 50px sans-serif';ctx.fillStyle='#72fff0';ctx.fillText('Puzzle complete',512,65);
     ctx.font='34px sans-serif';ctx.fillStyle='white';ctx.fillText('Select anywhere for the next puzzle',512,121);
     const map=new T.CanvasTexture(c);map.colorSpace=T.SRGBColorSpace;
     banner=new T.Mesh(new T.PlaneGeometry(1.5,.234),new T.MeshBasicMaterial({map}));
     scene.add(banner);
   }
   banner.visible=true;
   banner.quaternion.copy(pose.transform.orientation);
   banner.position.set(0,.12,-2).applyQuaternion(banner.quaternion).add(pose.transform.position);
 }
 return (frame,t)=>{
   if(!session)return;
   const ref=renderer.xr.getReferenceSpace();
   if(!ref)return;
   const pose=frame.getViewerPose(ref);if(!pose)return;
   if(!center)center=new T.Vector3().copy(pose.transform.position);
   mesh().position.copy(center);
   if(won())showWin(pose);else if(banner)banner.visible=false;
   for(const dot of cursors.values())dot.visible=false;
   let hover=-1;
   for(const source of session.inputSources){
     if(!aim(source,frame))continue;
     if(active?.source===source&&target())track(t);
     if(source.targetRayMode==='tracked-pointer'){
       const dot=cursor(source);dot.visible=true;
       dot.material.color.set(source.handedness==='left'?0xccb0ff:0x78ffeb);
       sphere.center.copy(center);sphere.radius=2.96;
       const point=ray.ray.intersectSphere(sphere,dot.position);sphere.radius=3;
       if(!point)dot.visible=false;
       const c=hit(ray);if(c&&(!active||active.source===source))hover=c.id;
     }
   }
   setHover(active&&!active.drag?(active.cell?.id??-1):hover);
 };
}
