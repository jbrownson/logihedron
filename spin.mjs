import {Quaternion,Vector3} from './three.module.min.js';

// World-space angular velocity in radians per second. Keep a short history
// so a single jittery pose at the end of a pinch can't launch the board.
export class Spin {
  constructor(){
    this.axis=new Vector3();
    this.delta=new Quaternion();
    this.samples=[];
    this.speed=0;
  }
  stop(){
    const moving=this.speed>0;
    this.samples.length=0;
    this.speed=0;
    return moving;
  }
  sample(q,t){
    const s=this.samples;
    if(s.length&&s.at(-1).t>=t)return;
    s.push({q:q.clone(),t});
    while(s.length>1&&s[0].t<t-95)s.shift();
  }
  release(t){
    const first=this.samples[0],last=this.samples.at(-1);
    this.stop();
    if(!first||last.t<=first.t||t-last.t>85)return;
    const dq=this.delta.copy(first.q).invert().premultiply(last.q).normalize();
    const angle=2*Math.acos(Math.min(1,Math.abs(dq.w)));
    const dt=Math.max(16,Math.max(t,last.t)-first.t)/1000;
    const rate=angle/dt;
    if(angle<.009||rate<.18)return;
    this.axis.set(dq.x,dq.y,dq.z).normalize();
    if(dq.w<0)this.axis.negate();
    this.speed=Math.min(1.85,rate-.12);
  }
  advance(q,seconds){
    if(!this.speed||seconds<=0)return false;
    if(seconds>.2){this.stop();return false}
    // Integrate exponential damping exactly at different refresh rates.
    const tau=.28, decay=Math.exp(-seconds/tau);
    q.premultiply(this.delta.setFromAxisAngle(this.axis,this.speed*tau*(1-decay))).normalize();
    this.speed*=decay;
    if(this.speed<.025)this.stop();
    return true;
  }
}
