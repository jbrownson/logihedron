import * as T from './three.module.min.js';

function glyphs(){
 const canvas=document.createElement('canvas'); canvas.width=1024;canvas.height=128;
 const ctx=canvas.getContext('2d');
 ctx.fillStyle='white';ctx.font='500 98px "Avenir Next", sans-serif';
 ctx.textAlign='center';ctx.textBaseline='middle';
 for(let i=0;i<=6;i++)ctx.fillText(i,128*i+64,69);
 const tex=new T.CanvasTexture(canvas);
 tex.anisotropy=4;
 return tex;
}
const digits=glyphs();
export function tiles(board){
 const pos=[],basis=[],size=[],edge=[],state=[];
 for(const c of board){
   c.first=edge.length;
   const corners=c.corners.map(k=>k.clone().lerp(c.center,.048));
   for(let i=0;i<corners.length;i++){
     for(const p of [c.center,corners[i],corners[(i+1)%corners.length]]){
       pos.push(...p.toArray());basis.push(...c.center.toArray());size.push(c.size);
       edge.push(p===c.center?0:1);state.push(0,0,0,0);
     }
   }
   c.end=edge.length;
 }
 const geo=new T.BufferGeometry();
 for(const [k,a,n] of [['position',pos,3],['base',basis,3],['span',size,1],['edge',edge,1],['status',state,4]])
    geo.setAttribute(k,new T.Float32BufferAttribute(a,n));
 const mat=new T.ShaderMaterial({
   uniforms:{atlas:{value:digits},inside:{value:0}},
   vertexShader:`
   attribute vec3 base;
   attribute float span,edge;
   attribute vec4 status;
   varying vec4 flags;
   varying vec2 xy;
   varying float r,light,angle;
   uniform float inside;
   void main(){
    vec3 n=normalize(mat3(modelViewMatrix)*base)*(1.-2.*inside);
    vec3 d=mat3(modelViewMatrix)*(position-base)/span/length(modelViewMatrix[0].xyz);
    // Shortest rotation to the view plane keeps type upright across the poles.
    xy=d.xy-n.xy*d.z/max(.01,1.+n.z);
    r=edge;flags=status;
    vec4 p=modelViewMatrix*vec4(position,1.);
    angle=max(0.,dot(n,normalize(-p.xyz)));
    light=dot(n,normalize(vec3(-.38,.87,.32)));
    gl_Position=projectionMatrix*p;
   }`,
   fragmentShader:`
   uniform sampler2D atlas;
   varying vec4 flags;
   varying vec2 xy;
   varying float r,light,angle;
   float band(float x,float w){float aa=max(fwidth(x),.001);return 1.-smoothstep(w-aa*.5,w+aa*.5,abs(x));}
   void main(){
     float clue=flags.x, state=flags.y, focus=flags.z, done=flags.w;
     bool on=state>.5;
     float fres=pow(1.-clamp(angle,0.,1.),2.);
     float g=length(xy);
     vec3 tint=vec3(.53,.54,.99);
     vec3 col=mix(vec3(.070,.091,.20),vec3(.22,.24,.48),.40+.49*light+.15*xy.y);
     col+=vec3(.07,.035,.12)*fres;
     col+=vec3(.035,.024,.065)*(1.-r*r);
     if(clue>-.5)col*=vec3(.58,.66,.72);
     if(state<-.5)col*=.63;
     if(on){
       tint=vec3(.32,1.,.91);
       col=mix(vec3(.035,.44,.50),vec3(.18,.84,.80),.48+.26*light+.18*xy.y);
       col+=vec3(.06,.20,.18)*exp(-g*g*4.);
       col+=vec3(.1,.16,.13)*pow(r,6.);
     }
     if(done<-.5){tint=vec3(1.,.36,.51);col+=vec3(.26,.018,.046);}
     if(focus>.1){tint=focus>1.5?vec3(1.,.81,.38):vec3(.83,.82,1.);col+=tint*(focus>.9?.16:.075);}
     float w=max(.002,fwidth(r));
     float trim=focus>.9?.065:(on?.032:.020);
     float line=1.-smoothstep(trim-w*.5,trim+w*.5,1.-r);
     col+=tint*(.045+.12*fres)*pow(r,9.);
     col=mix(col,tint,line*(focus>.1||on?.98:.50+.15*light+.16*fres));
     if(clue>-.5){
       vec2 uv=xy/1.04+.5;
       float a=texture2D(atlas,vec2((clue+clamp(uv.x,.01,.99))/8.,clamp(uv.y,.01,.99))).a;
       vec3 ink=done<-.5?vec3(1.,.56,.65):done>.5?vec3(.53,.72,.79):vec3(.94,.95,1.);
       col=mix(col,ink,a);
     }else if(on){
       vec2 q=abs(xy)*vec2(1.23,1.);
       float cut=q.x+q.y;
       float shine=1.-smoothstep(.345,.36,cut);
       col+=vec3(.22,.12,.09)*exp(-cut*4.);
       vec3 gem=xy.x<0.?vec3(.98,1.,1.):vec3(.71,1.,.98);
       if(xy.y<0.)gem-=xy.x<0.?vec3(.28,.055,.03):vec3(.18,.04,.04);
       col=mix(col,gem,shine);
       col+=vec3(.3,.5,.5)*band(cut-.35,.016);
       if(state>1.5)col+=vec3(.36,.34,.34)*band(cut-.49,.012);
     }else if(state<-.5){
       col=mix(col,vec3(.65,.65,.86),band(abs(xy.x)-abs(xy.y),.041)*(1.-smoothstep(.27,.30,g)));
       if(state< -1.5)col+=vec3(.36,.34,.45)*band(g-.39,.013);
     }else{
       col=mix(col,vec3(.64,.68,.96),band(abs(xy.x)+abs(xy.y)-.105,.020)*.82);
     }
     gl_FragColor=vec4(col,1.);
   }`
 });
 const mesh=new T.Mesh(geo,mat);
 mesh.cellAt=faceIndex=>board.find(c=>faceIndex*3<c.end);
 mesh.setInside=inside=>{
   mat.side=inside?T.BackSide:T.FrontSide;mat.uniforms.inside.value=+inside;mat.needsUpdate=true;
 };
 mesh.paint=(c,focus,done)=>{
   const attr=geo.attributes.status;
   for(let j=c.first;j<c.end;j++)attr.setXYZW(j,c.clue??-1,c.state*(c.fixed?2:1),focus,done);
   attr.needsUpdate=true;
 };
 return mesh;
}
export function sky(scene){
 const bg=new T.Mesh(new T.SphereGeometry(38,48,32),new T.ShaderMaterial({
   depthWrite:false,side:T.BackSide,uniforms:{aspect:{value:1},radius:{value:.7},offset:{value:0},inside:{value:0}},
   vertexShader:`varying vec3 dir;varying vec4 clip;
   void main(){dir=position;clip=projectionMatrix*modelViewMatrix*vec4(position,1.);gl_Position=clip;}`,
   fragmentShader:`
   varying vec3 dir;varying vec4 clip;uniform float aspect,radius,offset,inside;
   float hash(vec2 p){vec3 q=fract(p.xyx*.1031);q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);}
   float noise(vec2 p){
     vec2 i=floor(p);vec2 f=fract(p);f=f*f*(3.-2.*f);
     return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
   }
   void main(){
     vec2 p=clip.xy/clip.w;p.y-=offset;p.x*=aspect;
     float len=length(p)/radius;
     vec2 q=p*vec2(1.5,2.7);q.y-=p.x*.8;
     float neb=noise(q*1.7)*.5+noise(q*3.1)*.25+noise(q*8.)*.15+noise(q*16.)*.1;
     float haze=exp(-abs(p.y-p.x*.42+neb*.75-.33)*2.8)*neb*neb;
     vec3 col=vec3(.018,.025,.069)+vec3(.09,.09,.22)*haze;
     float halo=exp(-max(0.,len-.96)*4.);
     col+=mix(vec3(.115,.15,.39),vec3(.20,.105,.40),smoothstep(-.5,.8,p.x+p.y))*halo*(.55+neb)*(1.-inside);
     col+=vec3(.25,.23,.44)*exp(-abs(len-.99)*34.)*(1.-inside);
     gl_FragColor=vec4(col,1.);
   }`
 }));
 bg.renderOrder=-5;bg.frustumCulled=false;scene.add(bg);
 const pts=[],colors=[];
 for(let i=0;i<6100;i++){
   let p=new T.Vector3().randomDirection().multiplyScalar(25);
   pts.push(...p.toArray());
   let l=.18+Math.pow(Math.random(),4)*.82;
   colors.push(l*.82,l*.86,l);
 }
 const geo=new T.BufferGeometry();
 geo.setAttribute('position',new T.Float32BufferAttribute(pts,3));
 geo.setAttribute('color',new T.Float32BufferAttribute(colors,3));
 const stars=new T.Points(geo,new T.ShaderMaterial({
   vertexColors:true,depthWrite:false,transparent:true,blending:T.AdditiveBlending,
   uniforms:{density:{value:1}},
   vertexShader:`uniform float density;varying vec3 col;
   void main(){col=color;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);gl_PointSize=density*(1.4+3.4*color.z*color.z);}`,
   fragmentShader:`varying vec3 col;void main(){float d=length(gl_PointCoord-.5);gl_FragColor=vec4(col,exp(-d*d*22.)*.91);}`
 }));
 scene.add(stars);
 return {bg:bg.material.uniforms,stars:stars.material.uniforms};
}
