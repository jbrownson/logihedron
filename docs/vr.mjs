import * as T from './three.module.min.js';

// Transient pointers (visionOS) give a selection ray at pinch onset.
// Keep that original cell even if the hand moves before release.
export function enableVR({renderer,scene,camera,hit,act,setHover,modal,button,mesh,won,enter,exit}){
 const ray=new T.Raycaster(),rotation=new T.Quaternion(),delta=new T.Quaternion();
 let active=null,session=null,outside=false,center=null,banner=null;
 const cursors=new Map();
 function cursor(source){
   if(!cursors.has(source)){
     const dot=new T.Mesh(new T.SphereGeometry(.018,12,8),new T.MeshBasicMaterial({color:0xcffff8,depthTest:false}));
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
 function press(e){
   if(active||!center||!aim(e.inputSource,e.frame))return;
   active={source:e.inputSource,time:performance.now(),cell:hit(ray),
     start:mesh().quaternion.clone(),dir:ray.ray.direction.clone(),drag:false};
 }
 function release(e){
   if(active?.source!==e.inputSource)return;
   const a=active;active=null;
   if(!a.drag)act(a.cell,performance.now()-a.time>550?-1:1);
 }
 function end(){
   for(const d of cursors.values()){scene.remove(d);d.material.dispose();d.geometry.dispose()}
   cursors.clear();
   if(banner){scene.remove(banner);banner.material.map.dispose();banner.material.dispose();banner.geometry.dispose();banner=null}
   active=session=center=null;exit(outside);
 }
 button.onclick=async()=>{
   if(!navigator.xr||!window.isSecureContext){
     modal('Play in VR','<p>Open this game over HTTPS in Safari on Vision Pro or in Quest Browser. On this screen, use <strong>Go inside</strong> to explore the same view.</p>');
     return;
   }
   try{
     session=await navigator.xr.requestSession('immersive-vr',{optionalFeatures:['local-floor']});
     outside=enter();
     await renderer.xr.setSession(session);
     session.addEventListener('selectstart',press);
     session.addEventListener('select',release);
     session.addEventListener('selectend',e=>{
       const held=active;
       if(held?.source===e.inputSource)setTimeout(()=>{if(active===held)active=null},80);
     });
     session.addEventListener('end',end,{once:true});
   }catch(err){
     if(session){await session.end().catch(()=>{});end()}
     modal('VR unavailable','<p>Open this page directly in your headset browser and allow immersive VR access. You can also use <strong>Go inside</strong> on desktop.</p>');
     console.warn(err);
   }
 };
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
 return frame=>{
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
     if(active?.source===source){
       if(active.dir.dot(ray.ray.direction)<.992)active.drag=true;
       if(active.drag){
         delta.setFromUnitVectors(active.dir,ray.ray.direction);
         mesh().quaternion.multiplyQuaternions(delta,active.start);
       }
     }
     if(source.targetRayMode==='tracked-pointer'){
       const dot=cursor(source);dot.visible=true;
       const point=ray.ray.intersectSphere(new T.Sphere(center,2.90),dot.position);
       if(!point)dot.visible=false;
       const c=hit(ray);if(c&&(!active||active.source===source))hover=c.id;
     }
   }
   setHover(active&&!active.drag?(active.cell?.id??-1):hover);
 };
}
